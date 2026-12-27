import Analysis
import ChessDomain
import EngineKit

/// Urteil über einen Zug, den der Nutzer anstelle seines Fehlers ausprobiert.
public struct Attempt: Hashable, Sendable {
    public var isSolution: Bool
    /// Bei einem Fehlversuch passt die Zeichnung zur Stellung nach dem Zug.
    public var message: CoachMessage

    public init(isSolution: Bool, message: CoachMessage) { self.isSolution = isSolution; self.message = message }
}

extension LocalCoach {
    /// Was den Nutzer beim Durchgehen erwartet: „Ich zeige dir zwei Fehler und einen starken Zug.“
    /// `errors`: alle Fehler der Seite. Sind es mehr als gezeigt werden, sagt der Satz das, sonst widerspräche er der Tabelle darunter.
    public static func outlook(_ highlights: [Highlight], errors: Int) -> String {
        let hasMore = errors > highlights.count { [.mistake, .missedChance].contains($0.kind) }
        let groups: [(kind: Highlight.Kind, one: String, many: String)] = [
            (.mistake, hasMore ? "den wichtigsten Fehler" : "einen Fehler", hasMore ? "wichtigsten Fehler" : "Fehler"),
            (.missedChance, "eine verpasste Chance", "verpasste Chancen"),
            (.strength, "einen starken Zug", "starke Züge"),
            (.refinement, "eine kleine Verbesserung", "kleine Verbesserungen"),
        ]
        // Bis zwölf schreibt man Zahlen im Fließtext aus, mehr als sechs Highlights gibt es nie.
        let words = ["null", "ein", "zwei", "drei", "vier", "fünf", "sechs"]
        let parts = groups.compactMap { group -> String? in
            let count = highlights.count { $0.kind == group.kind }
            guard count > 0 else { return nil }
            let number = words.indices.contains(count) ? words[count] : "\(count)"
            return count == 1 ? group.one : "\(hasMore && group.kind == .mistake ? "die " : "")\(number) \(group.many)"
        }
        return parts.isEmpty ? "Mir ist kein Zug aufgefallen, über den wir sprechen müssten." : "Ich zeige dir \(German.list(parts))."
    }

    /// Idee hinter dem besseren Zug, ohne ihn zu nennen (C4, Stufe 2).
    /// `position`: Stellung vor dem Zug samt Vorgeschichte, sonst bliebe ein Zurückschlagen unerkannt.
    public static func idea(for ply: Int, of review: GameReview, in game: ChessGame, position: ChessGame) -> CoachMessage? {
        guard let facts = facts(ply, review, game), !facts.best.isEmpty else { return nil }
        let line = EngineLine(score: facts.scoreBefore, pv: facts.best.map(\.uci), depth: 0)
        return hints(for: position, evaluation: PositionEvaluation(lines: [line])).set.idea
    }

    /// Prüft einen Versuch. Es gilt nicht nur der beste Zug, sondern jeder, der höchstens ein wenig dahinter liegt.
    /// `evaluation`: Stellung nach dem Zug, aus Sicht der Gegenseite. Beim besten und beim gespielten Zug steht das Urteil schon fest.
    public static func judge(_ move: ChessMove, on ply: Int, of review: GameReview, in game: ChessGame, evaluation: PositionEvaluation?) -> Attempt? {
        guard let played = facts(ply, review, game), let best = played.best.first else { return nil }
        let voice = Voice(isPlayer: true)
        if move == best {
            return Attempt(isSolution: true, message: CoachMessage(text: CoachText.join(["Genau, das war hier der beste Zug.", reason(played, voice)])))
        }
        if move == played.move { return Attempt(isSolution: false, message: CoachMessage(text: "Das hast du in der Partie gezogen. Such einen anderen Zug.")) }
        guard let answer = evaluation?.best,
              // „Die Gegenseite ist matt“ hat kein Vorzeichen.
              let facts = MoveFacts(before: played.before, move: move, scoreBefore: played.scoreBefore,
                                    scoreAfter: answer.score == .mate(0) ? .mate(1) : answer.score.negated,
                                    best: played.best, reply: answer.pv.compactMap(ChessMove.init(uci:))) else { return nil }
        if facts.judgement == .best || facts.judgement == .good {
            let strongest = MovePhrase(best, in: played.before).map { "Am stärksten wäre es gewesen, \($0.toInfinitive)." }
            return Attempt(isSolution: true, message: CoachMessage(text: CoachText.join(["Gut gesehen, auch das ist viel besser als in der Partie.", strongest ?? "", reason(played, voice)])))
        }
        if let threat = threat(facts, voice) { return Attempt(isSolution: false, message: threat) }
        let isCloser = facts.winBefore - facts.winAfter <= (played.winBefore - played.winAfter) / 2
        return Attempt(isSolution: false, message: CoachMessage(text: isCloser ? "Das ist schon besser als in der Partie, aber es geht noch mehr."
            : "Das hilft hier noch nicht weiter. Such einen anderen Zug."))
    }
}
