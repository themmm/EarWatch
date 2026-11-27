import Foundation

public enum ConnectionState: Sendable, Hashable {
    case waiting
    case connected
    case lost
}

/// A complete picture from the ear camera.
public struct EarCameraFrame: Sendable, Hashable {
    /// The frame counter from the chunk header (wraps at 255).
    public let frameID: UInt8
    /// Baseline JPEG bytes exactly as sent by the ear camera (may carry trailing padding).
    public let jpeg: Data
    public let accelerometer: AccelerometerSample

    public init(frameID: UInt8, jpeg: Data, accelerometer: AccelerometerSample) {
        self.frameID = frameID
        self.jpeg = jpeg
        self.accelerometer = accelerometer
    }
}

public enum EarCameraEvent: Sendable, Hashable {
    case connectionChanged(ConnectionState)
    case frame(EarCameraFrame)
    case battery(percent: Int)
    case cameraButtonPressed
}

/// Sans-IO protocol session with the ear camera: bytes and ticks in, datagrams and events out.
public struct EarCameraSession: Sendable {
    public enum Output: Sendable, Hashable {
        case send(OutgoingDatagram)
        case event(EarCameraEvent)
    }

    static let burstCount = 11
    static let keepaliveInterval = 0.5
    /// No complete frame for this long means the ear camera is gone.
    static let connectionTimeout = 2.0
    /// Battery polling; also keeps the control channel busy so the ear camera stays awake.
    static let batteryInterval = 1.0
    /// Camera button polling (the vendor app polls about every 100–130 ms).
    static let cameraButtonInterval = 0.15

    private var isRunning = false
    /// When the last start/keepalive went out; `nil` until the first tick after `start()`.
    private var lastKeepaliveAt: Double?
    private var connection: ConnectionState = .waiting
    private var assembler = FrameAssembler()
    /// The session clock as of the latest tick; datagrams are stamped with it.
    private var lastTickAt: Double?
    private var lastFrameAt: Double?
    private var lastBatteryQueryAt: Double?
    private var lastCameraButtonPollAt: Double?
    /// Shared message counter of all control messages, like the vendor app's `cmdSendIndex`.
    private var sequence: UInt32 = 1234
    private var isCameraButtonDown = false

    public init() {}

    public mutating func start() -> [Output] {
        isRunning = true
        isCameraButtonDown = false
        lastKeepaliveAt = nil
        lastBatteryQueryAt = nil
        lastCameraButtonPollAt = nil
        var outputs = Array(repeating: Output.send(OutgoingDatagram(.startStream)), count: Self.burstCount)
        outputs.append(.event(.connectionChanged(.waiting)))
        return outputs
    }

    /// Stop the stream so the ear camera is free for another client. The session stays
    /// silent until the next `start()`.
    public mutating func stop() -> [Output] {
        guard isRunning else { return [] }
        isRunning = false
        connection = .waiting
        assembler = FrameAssembler()
        lastFrameAt = nil
        return Array(repeating: .send(OutgoingDatagram(.stopStream)), count: Self.burstCount)
    }

    /// Advance the session clock. `now` is a monotonic time in seconds.
    public mutating func tick(now: Double) -> [Output] {
        guard isRunning else { return [] }
        lastTickAt = now
        var outputs: [Output] = []
        if connection == .connected, let lastFrameAt, now - lastFrameAt > Self.connectionTimeout {
            connection = .waiting
            assembler = FrameAssembler()
            outputs.append(.event(.connectionChanged(.lost)))
            outputs.append(.event(.connectionChanged(.waiting)))
        }
        if lastKeepaliveAt == nil {
            // The start burst went out just before the first tick.
            lastKeepaliveAt = now
        } else if Self.isDue(&lastKeepaliveAt, now: now, interval: Self.keepaliveInterval) {
            outputs.append(.send(OutgoingDatagram(.startStream)))
        }
        if Self.isDue(&lastBatteryQueryAt, now: now, interval: Self.batteryInterval) {
            outputs.append(.send(OutgoingDatagram(.batteryQuery(sequence: nextSequence()))))
        }
        if Self.isDue(&lastCameraButtonPollAt, now: now, interval: Self.cameraButtonInterval) {
            outputs.append(.send(OutgoingDatagram(.cameraButtonPoll(sequence: nextSequence()))))
        }
        return outputs
    }

    /// True (and `last` set to `now`) when `interval` has passed since `last`, or it never ran.
    private static func isDue(_ last: inout Double?, now: Double, interval: Double) -> Bool {
        if let previous = last, now - previous < interval - 1e-9 { return false }
        last = now
        return true
    }

    private mutating func nextSequence() -> UInt32 {
        sequence &+= 1
        return sequence
    }

    /// Feed one datagram received from the ear camera on `channel`.
    public mutating func received(_ datagram: [UInt8], on channel: Channel) -> [Output] {
        guard isRunning else { return [] }
        switch channel {
        case .video:
            return receivedVideo(datagram)
        case .control:
            return receivedControl(datagram)
        }
    }

    private mutating func receivedVideo(_ datagram: [UInt8]) -> [Output] {
        guard let frame = assembler.receive(datagram) else { return [] }
        lastFrameAt = lastTickAt
        var outputs: [Output] = []
        if connection != .connected {
            connection = .connected
            outputs.append(.event(.connectionChanged(.connected)))
        }
        outputs.append(.event(.frame(EarCameraFrame(
            frameID: frame.frameID, jpeg: frame.jpeg, accelerometer: frame.accelerometer))))
        return outputs
    }

    private static let retcmd = Array("RETCMD".utf8)

    private mutating func receivedControl(_ datagram: [UInt8]) -> [Output] {
        // Battery reply: u16 0x9999, u16 0x1017, ..., percentage as u16 at offset 16
        // (offset 8 holds the battery voltage in mV; confirmed live 2026-11-27).
        if datagram.count >= 20, Wire.u16(datagram, at: 0) == 0x9999,
           Wire.u16(datagram, at: 2) == ControlCommand.battery
        {
            let percent = Int(Wire.u16(datagram, at: 16))
            guard (0...100).contains(percent) else { return [] }
            return [.event(.battery(percent: percent))]
        }
        // GetRemoteKey reply: "RETCMD", u32 sequence, u16 type 0x90, u16 length, data.
        // Assumed (unconfirmed live): any non-zero data byte means the camera button is down.
        // A reply that does not fit this shape is ignored, so the feature fails silently.
        if datagram.count >= 14, datagram.starts(with: Self.retcmd),
           Wire.u16(datagram, at: 10) == ControlCommand.getRemoteKey
        {
            let length = Int(Wire.u16(datagram, at: 12))
            guard datagram.count >= 14 + length else { return [] }
            let isDown = datagram[14 ..< 14 + length].contains { $0 != 0 }
            defer { isCameraButtonDown = isDown }
            return isDown && !isCameraButtonDown ? [.event(.cameraButtonPressed)] : []
        }
        return []
    }
}
