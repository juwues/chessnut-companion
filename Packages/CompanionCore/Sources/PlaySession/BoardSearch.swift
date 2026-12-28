import BoardLink
import Observation

/// Eine Suche nach dem Brett, die immer zu einem Ende kommt. CoreBluetooth selbst sucht und wartet unbegrenzt.
@MainActor @Observable
public final class BoardSearch {
    public enum Phase: Hashable, Sendable {
        case searching
        /// Geht von selbst weiter, sobald Bluetooth an ist.
        case bluetoothOff
        case unauthorized
        /// Die Zeit ist um, es wird nicht mehr gesucht.
        case notFound
        case connected(name: String)
    }

    public private(set) var phase = Phase.searching

    @ObservationIgnored var limit: Duration
    private let grace: Duration
    private let hub: BoardHub
    @ObservationIgnored private(set) var deadline = ContinuousClock.now
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var watcher: Task<Void, Never>?

    /// `grace`: So viel Zeit bleibt mindestens noch, wenn sich ein Brett meldet.
    public init(hub: BoardHub, limit: Duration = .seconds(30), grace: Duration = .seconds(10)) {
        self.hub = hub
        self.limit = limit
        self.grace = grace
    }

    /// Beginnt zu suchen, auch noch einmal nach `notFound`. Eine Suche, die im Hintergrund schon läuft, geht darin auf.
    public func start() {
        phase = .searching
        wait(until: .now + limit)
        hub.connect()
        watcher?.cancel()
        watcher = Task { [weak self, hub] in
            for await state in Observations({ hub.state }) {
                guard !Task.isCancelled, let self else { return }
                self.follow(state)
            }
        }
    }

    /// Beendet die Suche. Ein Brett, das schon verbunden ist, bleibt es.
    public func stop() {
        end()
        if !hub.state.isConnected { hub.disconnect() }
    }

    private func follow(_ state: BoardConnectionState) {
        switch state {
        case .connected(let name):
            phase = .connected(name: name)
            end()
        case .bluetoothOff:
            phase = .bluetoothOff
            timer?.cancel()
        case .unauthorized:
            phase = .unauthorized
            timer?.cancel()
        case .scanning:
            // Vorher war vielleicht Bluetooth aus oder die Frage nach der Erlaubnis offen.
            phase = .searching
            wait(until: .now + limit)
        case .connecting, .reconnecting:
            let isPaused = phase != .searching
            phase = .searching
            wait(until: isPaused ? .now + limit : max(deadline, .now + grace))
        case .disconnected: break
        }
    }

    private func wait(until deadline: ContinuousClock.Instant) {
        self.deadline = deadline
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.stop()
            self.phase = .notFound
        }
    }

    private func end() {
        timer?.cancel()
        watcher?.cancel()
    }
}
