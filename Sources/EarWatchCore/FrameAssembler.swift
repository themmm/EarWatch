import Foundation

/// Reassembles video chunks (24-byte `0x66` header + payload) into JPEG frames.
///
/// A frame is complete when its last chunk arrives, all chunk indices were consecutive from 0
/// with the same frame id, and the summed payload equals the declared total. Anything else is
/// dropped silently. There are no resends on this protocol.
struct FrameAssembler: Sendable {
    struct Frame: Sendable {
        let frameID: UInt8
        let jpeg: Data
        let accelerometer: AccelerometerSample
    }

    private static let headerLength = 24
    private static let maximumFrameLength = 0xF0000

    private struct Partial {
        var frameID: UInt8
        var nextIndex: UInt16
        var totalLength: Int
        var accelerometer: AccelerometerSample
        var payload: Data
    }

    private var partial: Partial?

    mutating func receive(_ datagram: [UInt8]) -> Frame? {
        guard datagram.count >= Self.headerLength, datagram[0] == 0x66 else {
            partial = nil
            return nil
        }
        let chunkType = datagram[1]
        let frameID = datagram[3]
        let totalLength = Int(Wire.u32(datagram, at: 4))
        let index = Wire.u16(datagram, at: 12)
        let payloadLength = Int(Wire.u16(datagram, at: 14))
        let accelerometer = AccelerometerSample(raw: Wire.u32(datagram, at: 16))
        guard Self.headerLength + payloadLength <= datagram.count else {
            partial = nil
            return nil
        }
        let payload = datagram[Self.headerLength ..< Self.headerLength + payloadLength]

        switch chunkType {
        case 1: // first
            guard index == 0, totalLength <= Self.maximumFrameLength else {
                partial = nil
                return nil
            }
            partial = Partial(frameID: frameID, nextIndex: 1, totalLength: totalLength,
                              accelerometer: accelerometer, payload: Data(payload))
            return nil
        case 3, 2: // middle, last
            guard var current = partial, current.frameID == frameID, current.nextIndex == index,
                  current.payload.count + payloadLength <= current.totalLength
            else {
                partial = nil
                return nil
            }
            current.payload.append(contentsOf: payload)
            current.nextIndex &+= 1
            if chunkType == 3 {
                partial = current
                return nil
            }
            partial = nil
            guard current.payload.count == current.totalLength,
                  current.payload.starts(with: [0xFF, 0xD8])
            else { return nil }
            return Frame(frameID: current.frameID, jpeg: current.payload, accelerometer: current.accelerometer)
        default:
            partial = nil
            return nil
        }
    }
}
