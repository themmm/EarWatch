import Foundation
import Testing
@testable import EarWatchCore

private let startBytes: [UInt8] = [0x99, 0x99, 0x01, 0x00] + Array(repeating: 0, count: 20)

@Suite struct EarCameraSessionTests {
    @Test func startEmitsTheStartBurstOnTheVideoChannel() {
        var session = EarCameraSession()
        let outputs = session.start()

        let sent = outputs.datagrams
        #expect(sent.count >= 5)
        #expect(sent.allSatisfy { $0.channel == .video && $0.bytes == startBytes })
        #expect(outputs.events == [.connectionChanged(.waiting)])
    }

    @Test func keepaliveIsResentEveryHalfSecond() {
        var session = EarCameraSession()
        _ = session.start()

        var keepaliveTimes: [Double] = []
        for step in 0...30 {
            let now = Double(step) * 0.1
            let sent = session.tick(now: now).datagrams.filter { $0.channel == .video }
            #expect(sent.allSatisfy { $0.bytes == startBytes })
            if !sent.isEmpty { keepaliveTimes.append(now) }
        }

        #expect(keepaliveTimes.map { ($0 * 10).rounded() } == [5, 10, 15, 20, 25, 30])
    }

    // Expected values below were computed from the fixture with an independent
    // Python reassembler (see Fixtures/README.md).

    @Test func replayedTrafficYieldsCompleteFramesWithJPEGAndAccelerometer() throws {
        let frames = try replayFixture().events.compactMap { event -> EarCameraFrame? in
            if case .frame(let frame) = event { frame } else { nil }
        }

        #expect(frames.count == 48)
        let first = try #require(frames.first)
        #expect(first.frameID == 92)
        #expect(first.jpeg.count == 21516)
        #expect(Array(first.jpeg.prefix(2)) == [0xFF, 0xD8])
        #expect(first.accelerometer == AccelerometerSample(raw: 0x3EBF_9CF5))
        #expect(first.accelerometer.x == 245)
        #expect(first.accelerometer.y == -25)
        #expect(first.accelerometer.z == -21)
        #expect(frames.last?.frameID == 140)
    }

    @Test func firstCompleteFrameMeansConnected() throws {
        let events = try replayFixture().events
        let firstFrame = try #require(events.firstIndex { if case .frame = $0 { true } else { false } })
        #expect(events.filter { $0 == .connectionChanged(.connected) }.count == 1)
        #expect(events[firstFrame - 1] == .connectionChanged(.connected))
    }

    @Test func frameWithMissingChunkIsDropped() throws {
        let ids = try frameIDs(replayFixture { records in
            var records = records
            records.remove(at: indexOfChunk(2, ofFrame: 93, in: records))
            return records
        })
        #expect(ids.count == 47)
        #expect(!ids.contains(93))
        #expect(ids.contains(92) && ids.contains(94))
    }

    @Test func frameWithReorderedChunksIsDropped() throws {
        let ids = try frameIDs(replayFixture { records in
            var records = records
            records.swapAt(indexOfChunk(3, ofFrame: 94, in: records), indexOfChunk(4, ofFrame: 94, in: records))
            return records
        })
        #expect(ids.count == 47)
        #expect(!ids.contains(94))
    }

    @Test func frameWhosePayloadDoesNotMatchItsDeclaredSizeIsDropped() throws {
        let ids = try frameIDs(replayFixture { records in
            var records = records
            let first = indexOfChunk(0, ofFrame: 95, in: records)
            var bytes = records[first].bytes
            bytes[4] &+= 1 // declared total length off by one
            records[first] = RecordedDatagram(channel: .video, time: records[first].time, bytes: bytes)
            return records
        })
        #expect(ids.count == 47)
        #expect(!ids.contains(95))
    }

    @Test func frameWithBadMagicChunkIsDropped() throws {
        let ids = try frameIDs(replayFixture { records in
            var records = records
            let middle = indexOfChunk(5, ofFrame: 96, in: records)
            var bytes = records[middle].bytes
            bytes[0] = 0x67
            records[middle] = RecordedDatagram(channel: .video, time: records[middle].time, bytes: bytes)
            return records
        })
        #expect(ids.count == 47)
        #expect(!ids.contains(96))
    }

    @Test func silenceMeansLostThenWaitingAndFramesReconnect() throws {
        let records = try loadFixture()
        var session = EarCameraSession()
        _ = session.start()
        for record in records {
            _ = session.tick(now: record.time)
            _ = session.received(record.bytes, on: record.channel)
        }
        let end = records.last!.time

        #expect(session.tick(now: end + 1.0).events.isEmpty)
        let silence = (1...30).flatMap { session.tick(now: end + 1.0 + Double($0) * 0.1).events }
        #expect(silence == [.connectionChanged(.lost), .connectionChanged(.waiting)])

        // The ear camera comes back: replay it again, shifted in time.
        var events: [EarCameraEvent] = []
        for record in records {
            events += session.tick(now: end + 10 + record.time).events
            events += session.received(record.bytes, on: record.channel).events
        }
        let connectionEvents = events.filter { if case .connectionChanged = $0 { true } else { false } }
        #expect(connectionEvents == [.connectionChanged(.connected)])
    }

    @Test func stopEmitsTheStopBurstAndThenStaysQuiet() throws {
        var session = EarCameraSession()
        _ = session.start()
        _ = session.tick(now: 0)

        let stopped = session.stop()
        let stopBytes: [UInt8] = [0x99, 0x99, 0x02, 0x00] + Array(repeating: 0, count: 20)
        #expect(stopped.datagrams.count >= 5)
        #expect(stopped.datagrams.allSatisfy { $0.channel == .video && $0.bytes == stopBytes })

        let record = try loadFixture().first { $0.channel == .video }!
        #expect(session.tick(now: 5).isEmpty)
        #expect(session.received(record.bytes, on: .video).isEmpty)
    }

    @Test func batteryAndCameraButtonArePolledOnTheControlChannel() {
        var session = EarCameraSession()
        _ = session.start()
        var control: [(time: Double, bytes: [UInt8])] = []
        for step in 0...60 {
            let now = Double(step) * 0.05
            control += session.tick(now: now).datagrams.filter { $0.channel == .control }.map { (now, $0.bytes) }
        }

        let battery = control.filter { $0.bytes.starts(with: [0x99, 0x99, 0x17, 0x10]) }
        let button = control.filter { $0.bytes.starts(with: Array("SETCMD".utf8)) }
        #expect(battery.count + button.count == control.count)

        // Battery about once a second, starting right away.
        #expect(battery.map(\.time) == [0, 1, 2, 3])
        #expect(battery.allSatisfy { $0.bytes.count == 24 && $0.bytes[8...].allSatisfy { $0 == 0 } })

        // Camera button several times a second: GetRemoteKey (0x90) with a 4-byte zero argument.
        #expect((18...22).contains(button.count))
        #expect(button.allSatisfy { Array($0.bytes[10...]) == [0x90, 0x00, 0x04, 0x00, 0, 0, 0, 0] })

        // One shared, incrementing sequence number at offset 4 (0x9999) / 6 (SETCMD).
        let sequences = control.map { message -> UInt32 in
            let offset = message.bytes[0] == 0x99 ? 4 : 6
            return (0..<4).reduce(0) { $0 | UInt32(message.bytes[offset + $1]) << (8 * $1) }
        }
        #expect(sequences == sequences.sorted() && Set(sequences).count == sequences.count)
    }

    @Test func idleCameraButtonRepliesNeverReportAPress() throws {
        #expect(!(try replayFixture().events.contains(.cameraButtonPressed)))
    }

    /// The press encoding is unconfirmed on the live ear camera (no press was ever seen in
    /// GetRemoteKey replies); this pins the assumed rule: non-zero data = pressed, one event per press.
    @Test func cameraButtonPressIsReportedOncePerPress() {
        func reply(_ data: [UInt8]) -> [UInt8] {
            Array("RETCMD".utf8) + [0xD3, 0x04, 0, 0] + [0x90, 0x00, 0x04, 0x00] + data + [0, 0]
        }
        var session = EarCameraSession()
        _ = session.start()
        _ = session.tick(now: 0)

        let sequence = [[0, 0, 0, 0], [1, 0, 0, 0], [1, 0, 0, 0], [0, 0, 0, 0], [0, 1, 0, 0]] as [[UInt8]]
        let presses = sequence.map { session.received(reply($0), on: .control).events }
        #expect(presses == [[], [.cameraButtonPressed], [], [], [.cameraButtonPressed]])
    }

    /// ADR 0001: only stream start/stop, battery query and camera button poll may ever go out.
    @Test func noOutgoingDatagramIsEverADeviceAlteringCommand() throws {
        let records = try loadFixture()
        var session = EarCameraSession()
        var sent = session.start().datagrams
        for record in records {
            sent += session.tick(now: record.time).datagrams
            sent += session.received(record.bytes, on: record.channel).datagrams
        }
        for step in 1...100 { sent += session.tick(now: 3 + Double(step) * 0.1).datagrams } // lost, probing
        sent += session.stop().datagrams
        sent += session.start().datagrams
        sent += session.tick(now: 20).datagrams

        #expect(sent.count > 100)
        for datagram in sent {
            let bytes = datagram.bytes
            if bytes.starts(with: [0x99, 0x99]) {
                let command = UInt16(bytes[2]) | UInt16(bytes[3]) << 8
                let allowed: [Channel: Set<UInt16>] = [.video: [0x0001, 0x0002], .control: [0x1017]]
                #expect(allowed[datagram.channel]!.contains(command), "forbidden 0x9999 command \(command)")
                #expect(bytes.count == 24)
            } else {
                #expect(bytes.starts(with: Array("SETCMD".utf8)), "unknown message \(bytes)")
                #expect(datagram.channel == .control)
                #expect(Array(bytes[10...11]) == [0x90, 0x00], "forbidden SETCMD type")
            }
        }
    }

    @Test func batteryRepliesBecomeBatteryEvents() throws {
        let events = try replayFixture().events
        #expect(events.contains(.battery(percent: 67)))
    }
}

// MARK: - Fixture replay

/// One recorded datagram from the ear camera: `u8 channel, u32 t_ms, u16 length, bytes`.
struct RecordedDatagram {
    let channel: Channel
    let time: Double
    let bytes: [UInt8]
}

func loadFixture() throws -> [RecordedDatagram] {
    let url = try #require(Bundle.module.url(
        forResource: "ear-camera-traffic", withExtension: "bin", subdirectory: "Fixtures"))
    let data = [UInt8](try Data(contentsOf: url))
    var records: [RecordedDatagram] = []
    var i = 0
    while i + 7 <= data.count {
        let channel: Channel = data[i] == 0 ? .video : .control
        let ms = UInt32(data[i + 1]) | UInt32(data[i + 2]) << 8 | UInt32(data[i + 3]) << 16 | UInt32(data[i + 4]) << 24
        let length = Int(data[i + 5]) | Int(data[i + 6]) << 8
        records.append(RecordedDatagram(channel: channel, time: Double(ms) / 1000, bytes: Array(data[i + 7 ..< i + 7 + length])))
        i += 7 + length
    }
    return records
}

func indexOfChunk(_ chunk: Int, ofFrame frameID: UInt8, in records: [RecordedDatagram]) -> Int {
    records.firstIndex {
        $0.channel == .video && $0.bytes[0] == 0x66 && $0.bytes[3] == frameID
            && Int($0.bytes[12]) | Int($0.bytes[13]) << 8 == chunk
    }!
}

func frameIDs(_ outputs: [EarCameraSession.Output]) -> [UInt8] {
    outputs.events.compactMap { if case .frame(let frame) = $0 { frame.frameID } else { nil } }
}

/// Starts a session and feeds it the recorded traffic, ticking at each datagram's time.
func replayFixture(
    _ transform: ([RecordedDatagram]) -> [RecordedDatagram] = { $0 }
) throws -> [EarCameraSession.Output] {
    var session = EarCameraSession()
    var outputs = session.start()
    for record in transform(try loadFixture()) {
        outputs += session.tick(now: record.time)
        outputs += session.received(record.bytes, on: record.channel)
    }
    return outputs
}

extension [EarCameraSession.Output] {
    var datagrams: [OutgoingDatagram] {
        compactMap { if case .send(let d) = $0 { d } else { nil } }
    }
    var events: [EarCameraEvent] {
        compactMap { if case .event(let e) = $0 { e } else { nil } }
    }
}
