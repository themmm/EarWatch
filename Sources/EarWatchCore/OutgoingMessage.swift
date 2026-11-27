/// The two UDP channels to the ear camera.
public enum Channel: Sendable, Hashable {
    /// UDP 8032: stream start/keepalive/stop out, video chunks in.
    case video
    /// UDP 50000: status queries out, replies in.
    case control
}

/// Everything EarWatch is allowed to send to the ear camera (ADR 0001).
///
/// There is deliberately no case for any device-altering command (shutdown, reboot,
/// reset, password, WiFi, resolution, LED/PWM, calibration, firmware update), so the
/// session cannot produce one. Adding a case here requires superseding ADR 0001.
public enum OutgoingMessage: Sendable, Hashable {
    /// `0x9999 / 0x0001`: start the stream; resent as keepalive.
    case startStream
    /// `0x9999 / 0x0002`: stop the stream.
    case stopStream
    /// `0x9999 / 0x1017`: read-only battery query.
    case batteryQuery(sequence: UInt32)
    /// `SETCMD 0x90` (GetRemoteKey): read-only camera button poll.
    case cameraButtonPoll(sequence: UInt32)

    public var channel: Channel {
        switch self {
        case .startStream, .stopStream: .video
        case .batteryQuery, .cameraButtonPoll: .control
        }
    }

    public var bytes: [UInt8] {
        switch self {
        case .startStream:
            return Wire.u16(0x9999) + Wire.u16(0x0001) + Array(repeating: 0, count: 20)
        case .stopStream:
            return Wire.u16(0x9999) + Wire.u16(0x0002) + Array(repeating: 0, count: 20)
        case .batteryQuery(let sequence):
            return Wire.u16(0x9999) + Wire.u16(ControlCommand.battery) + Wire.u32(sequence)
                + Array(repeating: 0, count: 16)
        case .cameraButtonPoll(let sequence):
            return Array("SETCMD".utf8) + Wire.u32(sequence) + Wire.u16(ControlCommand.getRemoteKey)
                + Wire.u16(4) + Array(repeating: 0, count: 4)
        }
    }
}

/// A datagram the transport should send.
public struct OutgoingDatagram: Sendable, Hashable {
    public let message: OutgoingMessage
    public var channel: Channel { message.channel }
    public var bytes: [UInt8] { message.bytes }

    public init(_ message: OutgoingMessage) {
        self.message = message
    }
}

enum ControlCommand {
    static let battery: UInt16 = 0x1017
    static let getRemoteKey: UInt16 = 0x0090
}

enum Wire {
    static func u16(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8(value >> 8)]
    }

    static func u32(_ value: UInt32) -> [UInt8] {
        (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) }
    }

    static func u16(_ bytes: some RandomAccessCollection<UInt8>, at offset: Int) -> UInt16 {
        let start = bytes.index(bytes.startIndex, offsetBy: offset)
        return UInt16(bytes[start]) | UInt16(bytes[bytes.index(after: start)]) << 8
    }

    static func u32(_ bytes: some RandomAccessCollection<UInt8>, at offset: Int) -> UInt32 {
        var value: UInt32 = 0
        var index = bytes.index(bytes.startIndex, offsetBy: offset)
        for shift in stride(from: 0, to: 32, by: 8) {
            value |= UInt32(bytes[index]) << UInt32(shift)
            index = bytes.index(after: index)
        }
        return value
    }
}
