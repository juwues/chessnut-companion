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

    /// Eine Frage, die der Spieler antippen kann.
    public struct Question: Hashable, Sendable {
        public let kind: TalkQuestion
        public let text: String
    }

    /// Eine Nachricht des Coachs und die Frage, auf die sie antwortet.
    public struct Turn: Equatable, Sendable {
        public var question: Question?
        public var message: CoachMessage
        /// Stellung, von der die Nachricht handelt. `nil` heißt: die auf dem Brett.
        public var placement: Placement?
    }

    public let kind: Kind
    /// Wen der Coach mit „du“ meint. Zu zweit ist das nicht immer `playerSide`.
    public let side: Side
    /// Halbzüge der Partie, als der Coach sich gemeldet hat.
    public let ply: Int
    /// Kurzfassung, solange die Meldung zugeklappt ist.
    public let teaser: String?
    public internal(set) var isOpen: Bool
    public internal(set) var turns: [Turn] = []
    public var messages: [CoachMessage] { turns.map(\.message) }
    /// Was jetzt zur Wahl steht, höchstens zwei. Nach einem Tipp nur der Zweifel an seinem Zug.
    public internal(set) var questions: [Question] = []
    /// Gestellt, aber noch nicht beantwortet.
    public internal(set) var asking: Question?
    /// Eine weitere Nachricht ist unterwegs.
    public internal(set) var isWaiting: Bool
    /// Warum hier nur der eingebaute Coach spricht. Gesetzt, wenn der Spieler es in dieser Partie noch nicht weiß.
    public internal(set) var outage: CoachError?
    /// Vorgeladen, aber noch nicht aufgeklappt.
    var upcoming: [CoachMessage] = []

    public var next: NextStep? {
        if kind == .mistake { return questions.contains { $0.kind == .better } ? .better : nil }
        guard !upcoming.isEmpty, isOpen, !turns.isEmpty else { return nil }
        return upcoming.count > 1 ? .idea : .solution
    }

    /// Der Zug aus der letzten Stufe eines Tipps, sobald sie zu lesen ist.
    var solution: ChessMove? {
        guard kind == .hint, isOpen, !isWaiting, upcoming.isEmpty, let arrow = turns.last(where: { $0.question == nil })?.message.annotation.arrows.first else { return nil }
        return ChessMove(from: arrow.from, to: arrow.to)
    }

    mutating func reveal() {
        isWaiting = false
        if !upcoming.isEmpty { turns.append(Turn(message: upcoming.removeFirst())) }
    }
}

/// Was der Coach nach dem Gespräch noch sagt: die Bestätigung des neuen Zugs und ein Satz nach dem Gegenzug.
/// Hält die Partie nicht an und verschwindet mit dem nächsten Zug des Spielers.
public struct CoachRemark: Equatable, Sendable {
    public let side: Side
    public internal(set) var messages: [CoachMessage]
}
