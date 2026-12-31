import Foundation

/// Wo der Film in der App gerade steht. Von selbst bewegt er sich nie: Zu sehen ist das Schlussbild, bis ihn jemand startet.
/// Dann läuft er einmal und endet wieder dort.
public struct FilmPlayback: Equatable, Sendable {
    private enum State: Equatable, Sendable { case resting, running(since: Date), paused(at: Double) }
    private var state = State.resting

    public init() {}

    public var isRunning: Bool { if case .running = state { true } else { false } }

    /// Die Stelle im Film, in Sekunden.
    public func time(in reel: MoveReel, at now: Date) -> Double {
        switch state {
        case .resting: reel.still
        case .running(let start): min(max(now.timeIntervalSince(start), 0), reel.duration)
        case .paused(let time): time
        }
    }

    /// Startet, hält an oder setzt fort.
    public mutating func toggle(in reel: MoveReel, at now: Date) {
        switch state {
        case .resting: state = .running(since: now)
        case .paused(let time): state = .running(since: now - time)
        case .running:
            let time = time(in: reel, at: now)
            // Im Schlussbild bewegt sich nichts mehr, von dort geht es nur von vorn weiter.
            state = time < reel.still ? .paused(at: time) : .resting
        }
    }

    /// Zurück zum Schlussbild, am Ende des Films oder wenn sich darin etwas ändert.
    public mutating func rest() { state = .resting }
}
