import Foundation

public enum LiveViewAction: Sendable, Hashable {
    /// A new orientation sensor sample from the ear camera.
    case accelerometer(AccelerometerSample)
    /// Declare the ear camera's current orientation as upright.
    case setUpright
    case toggleRotationLock
    /// Add `degrees` (counter-clockwise positive) of manual rotation.
    case rotateManually(by: Double)
    /// Set manual rotation to `degrees` (counter-clockwise positive).
    case setManualRotation(Double)
    /// Set manual rotation back to zero.
    case resetRotation
    case zoomIn
    case zoomOut
    case setZoom(Double)
    case toggleMirror
    case toggleAutoEnhance
}

/// The part of the live view that is remembered across launches. Zoom is deliberately
/// not part of it: every launch starts with the full field of view.
public struct LiveViewPreferences: Sendable, Hashable, Codable {
    public var uprightReference: Double
    public var isRotationLocked: Bool
    public var isMirrored: Bool
    public var isAutoEnhanced: Bool

    public init(
        uprightReference: Double = 0, isRotationLocked: Bool = false, isMirrored: Bool = false,
        isAutoEnhanced: Bool = false
    ) {
        self.uprightReference = uprightReference
        self.isRotationLocked = isRotationLocked
        self.isMirrored = isMirrored
        self.isAutoEnhanced = isAutoEnhanced
    }

    /// Missing keys fall back to their defaults, so preferences saved by an earlier version
    /// (with brightness and contrast, before auto enhance) still restore.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            uprightReference: try container.decodeIfPresent(Double.self, forKey: .uprightReference) ?? 0,
            isRotationLocked: try container.decodeIfPresent(Bool.self, forKey: .isRotationLocked) ?? false,
            isMirrored: try container.decodeIfPresent(Bool.self, forKey: .isMirrored) ?? false,
            isAutoEnhanced: try container.decodeIfPresent(Bool.self, forKey: .isAutoEnhanced) ?? false)
    }
}

/// How the live view is shown: rotation and adjustments. A pure reducer: actions in, state out.
public struct LiveViewState: Sendable, Hashable {
    /// Low-pass factor per sensor sample (~16 per second): about 0.4 s to settle.
    static let smoothing = 0.15
    /// Below this cross-axis gravity (counts, 1 g ≈ 256) the probe points nearly straight up or
    /// down and roll is noise, so the sample is ignored.
    static let minimumCrossAxis = 96.0

    public static let zoomRange = 1.0...4.0
    public static let zoomStep = 0.5

    /// Auto-rotation as shown: smoothed sensor roll relative to the upright reference, held
    /// while the rotation lock is on; `nil` until the first usable sample.
    private var autoAngle: Double?
    /// Smoothed sensor roll relative to the upright reference that keeps following the ear
    /// camera even while the rotation lock is on, so "set upright" uses its current orientation.
    private var sensorAngle: Double?

    /// The sensor roll (degrees) the user declared as upright.
    public private(set) var uprightReference: Double
    public private(set) var isRotationLocked: Bool
    /// Extra rotation added by hand, degrees, counter-clockwise positive.
    public private(set) var manualRotation: Double = 0
    public private(set) var zoom: Double = 1
    public private(set) var isMirrored: Bool
    /// Automatic tone and colour correction of the live view.
    public private(set) var isAutoEnhanced: Bool

    public init(restoring preferences: LiveViewPreferences = LiveViewPreferences()) {
        uprightReference = Self.normalized(preferences.uprightReference)
        isRotationLocked = preferences.isRotationLocked
        isMirrored = preferences.isMirrored
        isAutoEnhanced = preferences.isAutoEnhanced
    }

    /// The angle to turn the picture by, in degrees, counter-clockwise positive, (-180, 180].
    public var displayAngle: Double {
        Self.normalized((autoAngle ?? 0) + manualRotation)
    }

    public var persisted: LiveViewPreferences {
        LiveViewPreferences(
            uprightReference: uprightReference, isRotationLocked: isRotationLocked,
            isMirrored: isMirrored, isAutoEnhanced: isAutoEnhanced)
    }

    public mutating func apply(_ action: LiveViewAction) {
        switch action {
        case .accelerometer(let sample):
            guard sample.crossAxisMagnitude >= Self.minimumCrossAxis else { return }
            let target = Self.normalized(sample.rollDegrees - uprightReference)
            sensorAngle = Self.smoothed(sensorAngle, toward: target)
            if autoAngle == nil || !isRotationLocked {
                // The first sample is shown right away (and held there when launched locked).
                autoAngle = Self.smoothed(autoAngle, toward: target)
            }
        case .setUpright:
            guard let current = sensorAngle else { return }
            uprightReference = Self.normalized(uprightReference + current)
            sensorAngle = 0
            autoAngle = 0
        case .toggleRotationLock:
            isRotationLocked.toggle()
        case .rotateManually(let degrees):
            manualRotation = Self.normalized(manualRotation + degrees)
        case .setManualRotation(let degrees):
            manualRotation = Self.normalized(degrees)
        case .resetRotation:
            manualRotation = 0
        case .zoomIn:
            zoom = (zoom + Self.zoomStep).clamped(to: Self.zoomRange)
        case .zoomOut:
            zoom = (zoom - Self.zoomStep).clamped(to: Self.zoomRange)
        case .setZoom(let value):
            zoom = value.clamped(to: Self.zoomRange)
        case .toggleMirror:
            isMirrored.toggle()
        case .toggleAutoEnhance:
            isAutoEnhanced.toggle()
        }
    }

    /// One low-pass step from `current` toward `target` the short way round; jumps when there
    /// is no `current` yet.
    private static func smoothed(_ current: Double?, toward target: Double) -> Double {
        guard let current else { return target }
        return normalized(current + smoothing * normalized(target - current))
    }

    /// Wraps an angle into (-180, 180], so differences take the short way round.
    static func normalized(_ degrees: Double) -> Double {
        var angle = degrees.truncatingRemainder(dividingBy: 360)
        if angle <= -180 { angle += 360 }
        if angle > 180 { angle -= 360 }
        return angle
    }
}

extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
