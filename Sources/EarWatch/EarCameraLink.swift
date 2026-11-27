import EarWatchCore
import Foundation
import Network

/// UDP transport for `EarCameraSession`: two connected UDP sockets (video 8032, control 50000)
/// to the ear camera and a 50 ms tick. All state lives on one serial queue.
///
/// Only ever opens UDP to the two allowed ports; never TCP 8060 (ADR 0001).
final class EarCameraLink: @unchecked Sendable {
    static let host: NWEndpoint.Host = "192.168.0.10"
    static let videoPort: NWEndpoint.Port = 8032
    static let controlPort: NWEndpoint.Port = 50000
    static let tickInterval: DispatchTimeInterval = .milliseconds(50)

    private let queue = DispatchQueue(label: "EarWatch.EarCameraLink", qos: .userInitiated)
    private let origin = ContinuousClock.now
    private let onEvent: @Sendable (EarCameraEvent) -> Void

    // Queue-confined state.
    private var session = EarCameraSession()
    private var connections: [Channel: NWConnection] = [:]
    private var timer: DispatchSourceTimer?
    private var isRunning = false

    init(onEvent: @escaping @Sendable (EarCameraEvent) -> Void) {
        self.onEvent = onEvent
    }

    func start() {
        queue.async { [self] in
            guard !isRunning else { return }
            isRunning = true
            openConnections()
            handle(session.start())
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + Self.tickInterval, repeating: Self.tickInterval)
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        }
    }

    /// Sends the stop burst, waits briefly for it to leave, then closes the sockets.
    func stop(completion: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            guard isRunning else { return completion() }
            isRunning = false
            timer?.cancel()
            timer = nil
            let group = DispatchGroup()
            for output in session.stop() {
                guard case .send(let datagram) = output, let connection = connections[datagram.channel] else { continue }
                group.enter()
                connection.send(content: Data(datagram.bytes), completion: .contentProcessed { _ in group.leave() })
            }
            let finish = Once { [self] in
                closeConnections()
                completion()
            }
            group.notify(queue: queue) { finish.run() }
            // Don't hang on quit if the network is gone.
            queue.asyncAfter(deadline: .now() + .milliseconds(500)) { finish.run() }
        }
    }

    // MARK: - Queue-confined

    private var now: Double {
        (ContinuousClock.now - origin).inSeconds
    }

    private func tick() {
        handle(session.tick(now: now))
    }

    private func handle(_ outputs: [EarCameraSession.Output]) {
        for output in outputs {
            switch output {
            case .send(let datagram):
                connections[datagram.channel]?.send(content: Data(datagram.bytes), completion: .idempotent)
            case .event(let event):
                if event == .connectionChanged(.lost) {
                    // Fresh sockets (new source ports) for the next attempt, like the vendor app.
                    closeConnections()
                    openConnections()
                }
                onEvent(event)
            }
        }
    }

    private func openConnections() {
        for (channel, port) in [(Channel.video, Self.videoPort), (.control, Self.controlPort)] {
            let connection = NWConnection(host: Self.host, port: port, using: .udp)
            connection.stateUpdateHandler = { [weak self, weak connection] state in
                guard let self, let connection else { return }
                if case .failed = state { self.reopen(connection, channel: channel) }
            }
            connections[channel] = connection
            connection.start(queue: queue)
            receive(on: connection, channel: channel)
        }
    }

    private func closeConnections() {
        for connection in connections.values {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        connections = [:]
    }

    /// A socket failed (e.g. no route while the Mac isn't on the ear camera's WiFi): retry soon.
    private func reopen(_ failed: NWConnection, channel: Channel) {
        guard connections[channel] === failed else { return }
        failed.stateUpdateHandler = nil
        failed.cancel()
        connections[channel] = nil
        queue.asyncAfter(deadline: .now() + 1) { [self] in
            guard isRunning, connections[channel] == nil else { return }
            closeConnections()
            openConnections()
        }
    }

    /// Runs its action the first time `run()` is called; only used on the link's queue.
    private final class Once: @unchecked Sendable {
        private var action: (() -> Void)?
        init(_ action: @escaping () -> Void) { self.action = action }
        func run() {
            let action = self.action
            self.action = nil
            action?()
        }
    }

    private func receive(on connection: NWConnection, channel: Channel) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, self.connections[channel] === connection else { return }
            if let data, !data.isEmpty {
                self.handle(self.session.received([UInt8](data), on: channel))
            }
            if let error {
                // ICMP "port unreachable" and friends: keep listening unless the socket is dead.
                if case .posix(let code) = error, code == .ECANCELED { return }
                self.queue.asyncAfter(deadline: .now() + .milliseconds(200)) {
                    guard self.connections[channel] === connection else { return }
                    self.receive(on: connection, channel: channel)
                }
                return
            }
            self.receive(on: connection, channel: channel)
        }
    }
}

extension Duration {
    var inSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
}
