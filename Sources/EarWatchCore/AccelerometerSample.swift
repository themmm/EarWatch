import Foundation

/// The ear camera's orientation sensor reading, carried in every video chunk header.
///
/// The raw u32 packs three signed 10-bit (two's complement) fields, about 256 counts per g:
/// `x` = bits 0–9, `y` = bits 10–19, `z` = bits 20–29. `z` runs along the probe, so turning
/// the ear camera about its probe axis moves gravity within the x/y plane.
/// Confirmed live 2026-11-27 (see docs/research/airlook-protocol-re.md, "Live checks").
public struct AccelerometerSample: Sendable, Hashable {
    public let raw: UInt32

    public init(raw: UInt32) {
        self.raw = raw
    }

    public var x: Int { Self.signed10(raw) }
    public var y: Int { Self.signed10(raw >> 10) }
    public var z: Int { Self.signed10(raw >> 20) }

    /// Roll about the probe axis in degrees, (-180, 180]. When this angle grows, the picture's
    /// content turns clockwise on screen by the same amount.
    public var rollDegrees: Double {
        atan2(Double(x), Double(y)) * 180 / .pi
    }

    /// Strength of gravity across the probe axis, in counts. Small when the probe points
    /// straight up or down, where roll is meaningless.
    public var crossAxisMagnitude: Double {
        (Double(x * x + y * y)).squareRoot()
    }

    private static func signed10(_ value: UInt32) -> Int {
        let field = Int(value & 0x3FF)
        return field >= 512 ? field - 1024 : field
    }
}
