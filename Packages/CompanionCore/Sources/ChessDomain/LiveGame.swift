import Foundation

/// Stand der Partie für die Live-Aktivität. Fertig formuliert, denn die Erweiterung dafür kennt nur dieses Modul und keine Partie.
public struct LiveGame: Codable, Hashable, Sendable {
    /// Die laufende Uhr zeichnet iOS selbst weiter, auch wenn die App angehalten ist. Deshalb Zeitpunkte statt Dauern.
    public enum Time: Codable, Hashable, Sendable {
        case stopped(String)
        case down(until: Date)
        case up(since: Date)

        public var isRunning: Bool { if case .stopped = self { false } else { true } }
    }

    public struct Player: Codable, Hashable, Sendable {
        public let side: Side
        public let name: String
        public let time: Time

        public init(side: Side, name: String, time: Time) {
            self.side = side
            self.name = name
            self.time = time
        }
    }

    /// Was zu tun ist, wer dran ist oder wie es ausging.
    public let title: String
    public let detail: String?
    /// Um welche Figur es geht. `nil`, wenn mehrere falsch stehen.
    public let piece: Piece?
    /// Die eigene Seite zuerst.
    public let players: [Player]
    public let isFromCoach: Bool
    public let isOver: Bool

    public init(title: String, detail: String?, piece: Piece?, players: [Player], isFromCoach: Bool = false, isOver: Bool = false) {
        self.title = title
        self.detail = detail
        self.piece = piece
        self.players = players
        self.isFromCoach = isFromCoach
        self.isOver = isOver
    }

    public var running: Player? { players.first { $0.time.isRunning } }

    /// Ab dann stimmt die Anzeige nicht mehr: Die Bedenkzeit ist abgelaufen, auch wenn die App es noch nicht gemerkt hat.
    public var timeIsUp: Date? {
        guard case .down(let end) = running?.time else { return nil }
        return end
    }
}
