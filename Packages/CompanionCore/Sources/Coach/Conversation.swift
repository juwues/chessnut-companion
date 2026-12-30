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
        case nil: [.better, .refutation]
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

/// Alles, wovon das Gespräch zu einem schwachen Zug handeln kann. Entscheidet, welche Fragen zur Lage passen, unabhängig davon, wer sie beantwortet.
public struct TalkSituation: Sendable {
    /// Mit den Varianten aus `study`.
    public let facts: MoveFacts
    /// Zu zweit liest der Gegner mit.
    public let isShared: Bool
    public let study: Study
    /// Was `LocalCoach` dazu sagt.
    public let talk: LocalCoach.MistakeTalk

    /// Ohne `study` gilt, was die Prüfung des Zugs ergeben hat. Den Einwand gibt es erst, wenn nachgerechnet ist.
    public init(_ facts: MoveFacts, isShared: Bool = false, study: Study? = nil) {
        let study = study ?? Study(facts)
        self.facts = facts.checked(by: study); self.isShared = isShared; self.study = study
        talk = LocalCoach.mistake(facts, study: study)
    }

    var best: ChessMove? { facts.best.first.flatMap { $0 == facts.move ? nil : $0 } }

    /// Das Zurückschlagen, das nach Verlust aussieht und keiner ist, und wie es danach steht.
    public var objection: (reply: ChessMove, score: Score)? {
        guard !isShared, talk.objection != nil else { return nil }
        return study.retaliation.map { ($0.move, $0.score) }
    }

    /// `knowsReply`: Was der Gegner aus dem Zug macht, weiß der Spieler schon.
    public func allows(_ question: TalkQuestion, knowsReply: Bool = false) -> Bool {
        switch question {
        case .better: best != nil
        case .refutation: !isShared && !knowsReply && talk.leavesWayOpen
        case .objection: objection != nil
        // Geht es mit dem Zurückschlagen weiter, hat die Antwort auf den Einwand das schon erzählt.
        case .continuation: !isShared && facts.best.count >= 3 && (objection == nil || facts.best[1] != objection?.reply)
        }
    }

    /// Wortlaut der Frage, passend zu dem, was davor gefragt wurde.
    public func text(of question: TalkQuestion, after last: TalkQuestion?) -> String {
        switch question {
        case .refutation: LocalCoach.namesGain(facts) ? "Wie macht er das?" : "Was kann er jetzt machen?"
        case .better: last == nil ? "Was wäre besser?" : "Und was wäre besser?"
        case .objection: best.map { TalkQuestion.objection(to: $0, in: facts.before) } ?? ""
        case .continuation:
            last == .objection ? "Und wenn er nicht \(best.map { facts.before.placement[$0.to] != nil } ?? false ? "zurückschlägt" : "schlägt")?" : "Wie ginge es dann weiter?"
        }
    }
}

extension TalkQuestion {
    /// Auch nach einem Tipp: „Und wenn er zurückschlägt?“
    public static func objection(to move: ChessMove, in game: ChessGame) -> String {
        let kind = move.promotion ?? game.placement[move.from]?.kind ?? .pawn
        return game.placement[move.to] != nil ? "Und wenn er zurückschlägt?" : "Und wenn er \(German.the(kind, .accusative)) schlägt?"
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

    public func isFoundAlone(_ move: ChessMove) -> Bool { move == situation.facts.best.first && !asked.contains(.better) }
}
