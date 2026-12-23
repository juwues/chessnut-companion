import Analysis
import ChessDomain
public enum LocalCoach {
    public static func comment(on move: ReviewedMove, in game: ChessGame, player: Side) -> CoachMessage { CoachMessage(text: "Platzhalter") }
    public static func report(for game: ChessGame, review: GameReview, player: Side) -> CoachReport {
        CoachReport(summary: "", moments: review.highlights(for: player).map { CoachMoment(ply: $0.ply, title: "", message: comment(on: review.moves[$0.ply], in: game, player: player)) }, training: "")
    }
}
