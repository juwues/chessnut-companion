import Analysis
import ChessDomain
import EngineKit

/// Was der Spieler den Live-Coach zu seinem Zug fragen kann.
public enum TalkQuestion: String, Codable, Hashable, Sendable, CaseIterable {
    /// Wie der Gegner den Zug bestraft.
    case refutation
    case better
    /// Der naheliegende Zweifel am besseren Zug: Er sieht nach Figurenverlust aus.
    case objection
    /// Wie es nach dem besseren Zug weiterginge.
    case continuation

    /// Was sich nach der letzten Frage anbietet, das Naheliegende zuerst. Zurück zu früheren Fragen führt kein Weg.
    public static func following(_ last: TalkQuestion?) -> [TalkQuestion] {
        switch last {
        case nil: [.refutation, .better]
        case .refutation: [.better]
        case .better: [.objection, .continuation]
        case .objection: [.continuation]
        case .continuation: []
        }
    }
}

public struct CoachAnswer: Hashable, Sendable {
    public var message: CoachMessage
    /// Stellung, von der die Antwort handelt. Dazu passt die Zeichnung.
    public var placement: Placement

    public init(_ message: CoachMessage, on placement: Placement) {
        self.message = message
        self.placement = placement
    }

    /// Ohne Sätze, die schon im Gespräch stehen. `nil`, wenn dann nichts übrig bleibt.
    public func adding(to said: [String]) -> CoachAnswer? {
        let known = Set(said.flatMap(CoachText.paragraphs).flatMap(CoachText.sentences))
        let kept = CoachText.paragraphs(message.text).map { CoachText.sentences($0).filter { !known.contains($0) }.joined(separator: " ") }
        let text = CoachText.join(kept)
        return text.isEmpty ? nil : CoachAnswer(CoachMessage(text: text, annotation: message.annotation), on: placement)
    }
}

/// Der bessere Zug wird geschlagen, und was dann passiert.
public struct Objection: Sendable {
    public let reply: ChessMove
    /// Stellung nach dem Schlagen, der Spieler ist am Zug.
    public let after: ChessGame
    /// Aus Sicht des Spielers.
    public let score: Score
    public let line: [ChessMove]

    public init(reply: ChessMove, after: ChessGame, score: Score, line: [ChessMove]) {
        self.reply = reply; self.after = after; self.score = score; self.line = line
    }
}

/// Alles, wovon das Gespräch zu einem schwachen Zug handeln kann. Entscheidet, welche Fragen zur Lage passen, unabhängig davon, wer sie beantwortet.
public struct TalkSituation: Sendable {
    public let facts: MoveFacts
    /// Zu zweit liest der Gegner mit.
    public let isShared: Bool
    /// Fehlt, bis die Engine gerechnet hat, und immer, wenn der bessere Zug nicht nach Verlust aussieht.
    public var objection: Objection?

    public init(_ facts: MoveFacts, isShared: Bool = false, objection: Objection? = nil) {
        self.facts = facts; self.isShared = isShared; self.objection = objection
    }

    var best: ChessMove? { facts.best.first.flatMap { $0 == facts.move ? nil : $0 } }

    /// Der Schlagzug, den ein Mensch nach dem besseren Zug zuerst sieht, weil er dabei eine Figur zu gewinnen scheint.
    public var naiveReply: (move: ChessMove, after: ChessGame)? {
        var game = facts.before
        guard !isShared, let best, let played = try? game.play(best), !game.isOver, let mover = game.placement[best.to]?.kind else { return nil }
        let board = game.placement
        let takers = game.legalMoves.filter { $0.to == best.to }.compactMap { move in board[move.from].map { (move, $0.kind) } }
        // Der König schlägt zuletzt, sonst nimmt man mit der billigsten Figur.
        guard let taker = takers.min(by: { Self.cost($0.1) < Self.cost($1.1) }) else { return nil }
        let gained = played.isCapture ? Motif.value(facts.before.placement[best.to]?.kind ?? .pawn) : 0
        let isGuarded = !Attacks.attackers(of: best.to, by: facts.side, in: board).isEmpty
        let looksLost = gained > 0 ? gained < Motif.value(mover) : !isGuarded || Self.cost(taker.1) < Motif.value(mover)
        guard mover != .pawn, looksLost, (try? game.play(taker.0)) != nil, !game.isOver, let after = ChessGame(fen: game.fen) else { return nil }
        return (taker.0, after)
    }

    private static func cost(_ kind: PieceKind) -> Int { kind == .king ? 100 : Motif.value(kind) }

    /// `knowsReply`: Was der Gegner aus dem Zug macht, weiß der Spieler schon.
    public func allows(_ question: TalkQuestion, knowsReply: Bool = false) -> Bool {
        switch question {
        case .better: best != nil
        case .refutation: !isShared && !knowsReply && LocalCoach.leavesWayOpen(facts)
        case .objection: !isShared && objection != nil
        // Geht es mit dem Zurückschlagen weiter, hat die Antwort auf den Einwand das schon erzählt.
        case .continuation: !isShared && facts.best.count >= 3 && (objection == nil || facts.best[1] != objection?.reply)
        }
    }

    /// Wortlaut der Frage, passend zu dem, was davor gefragt wurde.
    public func text(of question: TalkQuestion, after last: TalkQuestion?) -> String {
        let isCapture = best.map { facts.before.placement[$0.to] != nil } ?? false
        switch question {
        case .refutation: return LocalCoach.namesGain(facts) ? "Wie macht er das?" : "Was kann er jetzt machen?"
        case .better: return last == nil ? "Was wäre besser?" : "Und was wäre besser?"
        case .objection:
            let kind = best.flatMap { $0.promotion ?? facts.before.placement[$0.from]?.kind } ?? .pawn
            return isCapture ? "Und wenn er zurückschlägt?" : "Und wenn er \(German.the(kind, .accusative)) schlägt?"
        case .continuation:
            return last == .objection ? "Und wenn er nicht \(isCapture ? "zurückschlägt" : "schlägt")?" : "Wie ginge es dann weiter?"
        }
    }
}

/// Alle Texte zu einer Meldung. Was fehlt, wird nicht zur Frage angeboten.
public struct ConversationScript: Sendable {
    /// Was am Zug schwach war.
    public var problem: CoachAnswer
    public var answers: [TalkQuestion: CoachAnswer]

    public init(problem: CoachAnswer, answers: [TalkQuestion: CoachAnswer]) {
        self.problem = problem; self.answers = answers
    }
}

/// Schreibt das Gespräch anstelle von `LocalCoach`. Welche Fragen es gibt und wann, entscheidet `TalkSituation`.
public protocol ConversationWriter: Sendable {
    /// Alle Antworten auf einmal, damit später niemand wartet. Fehlende ergänzt `LocalCoach`.
    func script(for situation: TalkSituation) async throws -> ConversationScript
}

/// Worauf sich der Coach bezieht, wenn er nach dem Gespräch noch einmal etwas sagt.
public struct TalkMemory: Sendable {
    public var situation: TalkSituation
    public var asked: [TalkQuestion]
    public var said: [String]
    /// Der Zug nach dem Zurücknehmen. `nil`, wenn der Spieler bei seinem geblieben ist.
    public var retry: MoveFacts?

    public init(_ situation: TalkSituation, asked: [TalkQuestion] = [], said: [String] = [], retry: MoveFacts? = nil) {
        self.situation = situation; self.asked = asked; self.said = said; self.retry = retry
    }
}
