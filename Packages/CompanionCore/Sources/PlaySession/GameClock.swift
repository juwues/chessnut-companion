import ChessDomain
import Foundation

/// Bedenkzeit je Seite für die ganze Partie, wahlweise mit Aufschlag nach jedem Zug.
public struct TimeControl: Codable, Hashable, Sendable {
    public let minutes: Int
    /// Sekunden, die nach jedem eigenen Zug dazukommen.
    public let increment: Int

    public init(minutes: Int, increment: Int = 0) {
        self.minutes = minutes
        self.increment = increment
    }

    public static let presets = [
        TimeControl(minutes: 3, increment: 2), TimeControl(minutes: 5), TimeControl(minutes: 10), TimeControl(minutes: 10, increment: 5),
        TimeControl(minutes: 15, increment: 10), TimeControl(minutes: 30), TimeControl(minutes: 60),
    ]

    /// Schreibweise für PGN: „600+5“.
    var pgn: String { "\(minutes * 60)" + (increment > 0 ? "+\(increment)" : "") }
}

/// Schachuhr mit einer Anzeige je Seite. Mit Bedenkzeit zählt sie herunter, ohne zählt sie die verbrauchte Zeit hoch.
/// Den Zeitpunkt bekommt sie immer gesagt und ist deshalb ohne Warten testbar.
public struct GameClock: Hashable, Sendable {
    /// `nil`: ohne Limit.
    public let control: TimeControl?
    public private(set) var running: Side?
    private var since: ContinuousClock.Instant?
    /// Verbrauchte Zeit abzüglich der Aufschläge.
    private var white: Duration
    private var black: Duration

    /// `white` und `black`: schon verbrauchte Zeit.
    public init(control: TimeControl? = nil, white: Duration = .zero, black: Duration = .zero) {
        self.control = control
        self.white = white
        self.black = black
    }

    /// Uhr nach der Anzeige eines Servers. `white` und `black`: verbleibende Zeit.
    init(control: TimeControl, whiteLeft: Duration, blackLeft: Duration) {
        let limit = Duration.seconds(control.minutes * 60)
        self.init(control: control, white: limit - whiteLeft, black: limit - blackLeft)
    }

    /// Lässt die Uhr dieser Seite laufen und hält die andere an. `nil` hält beide an.
    public mutating func run(_ side: Side?, now: ContinuousClock.Instant) {
        if let running { set(used(running, now: now), for: running) }
        running = side
        since = side == nil ? nil : now
    }

    /// Schreibt den Aufschlag gut.
    public mutating func finishMove(_ side: Side) {
        guard let control else { return }
        set(stored(side) - .seconds(control.increment), for: side)
    }

    public func stopped(now: ContinuousClock.Instant) -> GameClock {
        var copy = self
        copy.run(nil, now: now)
        return copy
    }

    /// Was die Uhr zeigt: Restzeit mit Limit, sonst die verbrauchte Zeit.
    public func reading(_ side: Side, now: ContinuousClock.Instant) -> Duration {
        let used = used(side, now: now)
        return control == nil ? used : max(.zero, limit - used)
    }

    public func hasExpired(_ side: Side, now: ContinuousClock.Instant) -> Bool {
        control != nil && used(side, now: now) >= limit
    }

    /// Zeitpunkt, zu dem die laufende Uhr abläuft.
    public var deadline: ContinuousClock.Instant? {
        guard control != nil, let running, let since else { return nil }
        return since + (limit - stored(running))
    }

    /// Für iOS, das die laufende Uhr der Live-Aktivität selbst zeichnet.
    func liveTime(_ side: Side) -> LiveGame.Time {
        guard side == running, let since else { return .stopped(text(for: reading(side, now: .now))) }
        return deadline.map { .down(until: $0.date) } ?? .up(since: (since - stored(side)).date)
    }

    /// Die letzten 30 Sekunden.
    public func isLow(_ side: Side, now: ContinuousClock.Instant) -> Bool {
        control != nil && reading(side, now: now) <= .seconds(30)
    }

    // MARK: - Texte

    /// „9:58“, „1:02:05“, in den letzten zehn Sekunden „7,1“: kürzer, damit die Ziffern dabei nicht kleiner werden.
    public func text(for reading: Duration) -> String {
        let milliseconds = Self.milliseconds(reading)
        if control != nil, (100..<10_000).contains(milliseconds) {
            let tenths = milliseconds / 100
            return "\(tenths / 10),\(tenths % 10)"
        }
        // Aufgerundet, damit 0:00 erst dasteht, wenn die Zeit wirklich um ist.
        let whole = (control == nil ? milliseconds : milliseconds + 999) / 1000
        let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
        func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
        return hours > 0 ? "\(hours):\(two(minutes)):\(two(rest))" : "\(minutes):\(two(rest))"
    }

    /// Für VoiceOver, das „9:58“ sonst als Uhrzeit liest.
    public static func spoken(_ reading: Duration) -> String {
        let whole = milliseconds(reading) / 1000
        let parts = [(whole / 3600, "Stunde", "Stunden"), (whole / 60 % 60, "Minute", "Minuten"), (whole % 60, "Sekunde", "Sekunden")]
            .filter { $0.0 > 0 }
            .map { "\($0.0) \($0.0 == 1 ? $0.1 : $0.2)" }
        return parts.isEmpty ? "0 Sekunden" : parts.joined(separator: ", ")
    }

    // MARK: -

    /// Ganzzahlig, weil beim Teilen mit Komma aus 5 Sekunden 4,999 werden können.
    private static func milliseconds(_ duration: Duration) -> Int {
        let (seconds, attoseconds) = duration.components
        return Int(seconds) * 1000 + Int(attoseconds / 1_000_000_000_000_000)
    }

    private var limit: Duration { .seconds((control?.minutes ?? 0) * 60) }
    private func stored(_ side: Side) -> Duration { side == .white ? white : black }
    private mutating func set(_ used: Duration, for side: Side) { if side == .white { white = used } else { black = used } }

    private func used(_ side: Side, now: ContinuousClock.Instant) -> Duration {
        guard side == running, let since else { return stored(side) }
        return stored(side) + max(.zero, now - since)
    }
}

private extension ContinuousClock.Instant {
    /// Einmal bestimmt, damit derselbe Zeitpunkt immer dasselbe Datum ergibt.
    private static let anchor = (instant: ContinuousClock.now, date: Date.now)
    var date: Date { Self.anchor.date.addingTimeInterval((self - Self.anchor.instant) / .seconds(1)) }
}

/// Gespeichert wird nur die verbrauchte Zeit: Ein Zeitpunkt gilt nach einem Neustart nichts mehr.
extension GameClock: Codable {
    private enum CodingKeys: String, CodingKey { case control, white, black }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        control = try container.decodeIfPresent(TimeControl.self, forKey: .control)
        white = Self.duration(try container.decode(Double.self, forKey: .white))
        black = Self.duration(try container.decode(Double.self, forKey: .black))
    }

    /// Auf Nanosekunden gerundet wie gemessen, sonst weicht die gelesene Uhr um winzige Bruchteile von der gespeicherten ab.
    private static func duration(_ seconds: Double) -> Duration {
        let whole = seconds.rounded(.down)
        return .seconds(whole) + .nanoseconds(Int64(((seconds - whole) * 1_000_000_000).rounded()))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(control, forKey: .control)
        try container.encode(white / .seconds(1), forKey: .white)
        try container.encode(black / .seconds(1), forKey: .black)
    }
}
