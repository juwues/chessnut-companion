import ChessDomain
import Coach

/// Eine Wortmeldung des Coachs während der Partie. Sie wächst um weitere Nachrichten, statt ersetzt zu werden.
public struct CoachTalk: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case hint
        /// Live-Coach nach einem schwachen Zug.
        case mistake
    }

    /// Was der Spieler als Nächstes aufklappen kann.
    public enum NextStep: Equatable, Sendable { case idea, solution, better }

    public let kind: Kind
    /// Wen der Coach mit „du“ meint. Zu zweit ist das nicht immer `playerSide`.
    public let side: Side
    /// Halbzüge der Partie, als der Coach sich gemeldet hat.
    public let ply: Int
    /// Kurzfassung, solange die Meldung zugeklappt ist.
    public let teaser: String?
    public internal(set) var isOpen: Bool
    public internal(set) var messages: [CoachMessage]
    /// Eine weitere Nachricht ist unterwegs.
    public internal(set) var isWaiting: Bool
    /// Warum hier nur der eingebaute Coach spricht. Gesetzt, wenn der Spieler es in dieser Partie noch nicht weiß.
    public internal(set) var outage: CoachError?
    /// Vorgeladen, aber noch nicht aufgeklappt.
    var upcoming: [CoachMessage]

    public var next: NextStep? {
        guard !upcoming.isEmpty, isOpen, !messages.isEmpty else { return nil }
        if kind == .mistake { return .better }
        return upcoming.count > 1 ? .idea : .solution
    }

    /// Der Zug aus der letzten Stufe eines Tipps, sobald sie zu lesen ist.
    var solution: ChessMove? {
        guard kind == .hint, isOpen, !isWaiting, upcoming.isEmpty, let arrow = messages.last?.annotation.arrows.first else { return nil }
        return ChessMove(from: arrow.from, to: arrow.to)
    }

    mutating func reveal() {
        isWaiting = false
        if !upcoming.isEmpty { messages.append(upcoming.removeFirst()) }
    }
}
