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
    /// „Und wenn er zurückschlägt?“ Die Zeichnung passt zur Stellung nach dem besseren Zug. `nil`, wenn sich die Frage nicht stellt oder unbelegt bliebe.
    public var objection: CoachMessage?
    /// Welche Aussagen des Modells die App widerlegt hat. An ihrer Stelle steht der Text aus `LocalCoach`.
    public var rejected: [String] = []

    /// Ohne Modell.
    public init(_ mistake: MoveFacts) {
        let talk = LocalCoach.mistake(mistake)
        problem = talk.problem
        better = talk.better
    }

    /// Ohne Modell.
    public init(for game: ChessGame, evaluation: PositionEvaluation) {
        let hints = LocalCoach.hints(for: game, evaluation: evaluation).set
        idea = hints.idea
        better = hints.solution
    }
}

/// Eine Anfrage für das ganze Gespräch, gestellt, sobald sich der Coach meldet.
/// Bewusst neben `ChessCoach`: ein Versuch, der den Vertrag noch nicht ändert.
public protocol CoachBriefer: Sendable {
    func briefing(on mistake: MoveFacts, playerElo: Int) async throws -> CoachBriefing
    /// Für einen Tipp zur Seite am Zug.
    func briefing(for game: ChessGame, evaluation: PositionEvaluation, playerElo: Int) async throws -> CoachBriefing
}
