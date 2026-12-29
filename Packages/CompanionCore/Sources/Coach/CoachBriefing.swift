import ChessDomain
import EngineKit

/// Alles, wonach der Spieler zu einer Lage fragen kann, auf einmal beantwortet. So wartet er nach dem Tippen nicht.
public struct CoachBriefing: Sendable, Equatable {
    /// „Was ist passiert?“ `nil` bei einem Tipp.
    public var problem: CoachMessage?
    /// Zweite Stufe eines Tipps, sonst `nil`.
    public var idea: CoachMessage?
    /// „Was wäre besser gewesen?“ oder die Lösung des Tipps. Die Zeichnung passt zur Stellung vor dem Zug.
    public var better: CoachMessage
    /// „Und wenn er zurückschlägt?“ Die Zeichnung passt zur Stellung nach dem Zurückschlagen. `nil`, wenn sich die Frage nicht stellt oder unbelegt bliebe.
    public var objection: CoachMessage?
    /// Welche Aussagen des Modells die App widerlegt hat. An ihrer Stelle steht der Text aus `LocalCoach`.
    public var rejected: [String] = []

    /// Ohne Modell.
    public init(_ mistake: MoveFacts, study: Study?) {
        self.init(study.map { LocalCoach.mistake(mistake, study: $0) } ?? LocalCoach.mistake(mistake))
    }

    init(_ talk: LocalCoach.MistakeTalk) {
        problem = talk.problem
        better = talk.better
        objection = talk.objection
    }

    /// Ohne Modell.
    public init(for game: ChessGame, evaluation: PositionEvaluation, study: Study?) {
        let found = study.map { LocalCoach.hints(for: game, evaluation: evaluation, study: $0) }
        let hints = found?.set ?? LocalCoach.hints(for: game, evaluation: evaluation).set
        idea = hints.idea
        better = hints.solution
        objection = found?.objection
    }
}

/// Eine Anfrage für das ganze Gespräch, gestellt, sobald sich der Coach meldet.
/// Bewusst neben `ChessCoach`: ein Versuch, der den Vertrag noch nicht ändert.
public protocol CoachBriefer: Sendable {
    func briefing(on mistake: MoveFacts, playerElo: Int) async throws -> CoachBriefing
    /// Für einen Tipp zur Seite am Zug.
    func briefing(for game: ChessGame, evaluation: PositionEvaluation, playerElo: Int) async throws -> CoachBriefing
}
