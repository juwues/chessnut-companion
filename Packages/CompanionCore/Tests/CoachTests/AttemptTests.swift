import Analysis
import ChessDomain
import EngineKit
import Testing
@testable import Coach

/// C15. 1. e4 d5: Statt auf d5 zu schlagen, zieht Weiß den a-Bauern.
@Suite struct AttemptTests {
    private let game: ChessGame
    private let review: GameReview

    init() throws {
        let game = try ChessGame(moves: ["e2e4", "d7d5", "a2a3"].map { ChessMove(uci: $0)! })
        self.game = game
        func reviewed(_ ply: Int, _ best: String, _ line: [String], _ before: Int, _ after: Int, _ judgement: MoveJudgement) -> ReviewedMove {
            let played = game.moves[ply]
            let white = (WinProbability.percent(for: .centipawns(before)), WinProbability.percent(for: .centipawns(after)))
            let own = played.side == .white ? white : (100 - white.0, 100 - white.1)
            return ReviewedMove(ply: ply, side: played.side, san: played.san, move: played.move, scoreBefore: .centipawns(before), scoreAfter: .centipawns(after),
                                winBefore: own.0, winAfter: own.1, judgement: judgement, bestMove: ChessMove(uci: best), bestLine: line)
        }
        review = GameReview(moves: [
            reviewed(0, "e2e4", ["e4"], 30, 30, .best),
            reviewed(1, "e7e5", ["e5"], 30, 200, .blunder),
            reviewed(2, "e4d5", ["exd5", "Qxd5", "Nc3"], 200, 0, .blunder),
        ], accuracyWhite: 50, accuracyBlack: 50)
    }

    private func judge(_ move: String, _ score: Score? = nil, _ pv: String = "") -> Attempt? {
        LocalCoach.judge(ChessMove(uci: move)!, on: 2, of: review, in: game,
                         evaluation: score.map { PositionEvaluation(lines: [EngineLine(score: $0, pv: pv.split(separator: " ").map(String.init), depth: 1)]) })
    }

    @Test func bestMoveNeedsNoEngine() throws {
        let attempt = try #require(judge("e4d5"))
        #expect(attempt.isSolution)
        #expect(attempt.message.text.hasPrefix("Genau, das war hier der beste Zug.\n\n"), "\(attempt.message.text)")
    }

    @Test func playedMoveIsNoSolution() {
        #expect(judge("a2a3")?.isSolution == false)
        #expect(judge("a2a3")?.message.text == "Das hast du in der Partie gezogen. Such einen anderen Zug.")
    }

    /// Wer etwas fast Gleichwertiges findet, hat die Aufgabe gelöst und erfährt trotzdem, was am stärksten war.
    @Test func nearlyAsGoodCounts() throws {
        let attempt = try #require(judge("b1c3", .centipawns(-180), "d5e4"))
        #expect(attempt.isSolution)
        #expect(attempt.message.text.contains("Am stärksten wäre es gewesen, mit dem Bauern den Bauern auf d5 zu schlagen.") || attempt.message.text.contains("mit deinem Bauern den Bauern auf d5 zu schlagen."),
                "\(attempt.message.text)")
    }

    /// Fehlversuche verraten den besseren Zug nicht, höchstens die Antwort des Gegners.
    @Test func wrongMovesExplainOnlyThePunishment() throws {
        let queen = try #require(judge("d1g4", .centipawns(700), "c8g4"))
        #expect(!queen.isSolution)
        #expect(queen.message.text.contains("Dame") && !queen.message.annotation.arrows.isEmpty, "\(queen.message.text)")
        #expect(judge("h2h3", .centipawns(100))?.message.text == "Das hilft hier noch nicht weiter. Such einen anderen Zug.")
        #expect(judge("d2d3", .centipawns(-120))?.message.text == "Das ist schon besser als in der Partie, aber es geht noch mehr.")
    }

    @Test func withoutEvaluationThereIsNoVerdict() { #expect(judge("b1c3") == nil) }

    /// „Die Gegenseite ist matt“ kommt ohne Vorzeichen, ist hier aber das beste Ergebnis.
    @Test func anotherMateCounts() throws {
        let game = try ChessGame(startFEN: "6k1/5ppp/8/8/8/8/8/RR4K1 w - - 0 1", moves: [ChessMove(uci: "g1f1")!])
        let move = ReviewedMove(ply: 0, side: .white, san: "Kf1", move: ChessMove(uci: "g1f1")!, scoreBefore: .mate(1), scoreAfter: .centipawns(500), winBefore: 100, winAfter: 86,
                                judgement: .blunder, bestMove: ChessMove(uci: "a1a8"), bestLine: ["Ra8#"])
        let review = GameReview(moves: [move], accuracyWhite: 50, accuracyBlack: 100)
        let mate = PositionEvaluation(lines: [EngineLine(score: .mate(0), pv: [], depth: 0)])
        #expect(LocalCoach.judge(ChessMove(uci: "b1b8")!, on: 0, of: review, in: game, evaluation: mate)?.isSolution == true)
    }

    @Test func ideaDoesNotNameTheMove() throws {
        var position = game
        position.undo()
        let idea = try #require(LocalCoach.idea(for: 2, of: review, in: game, position: position))
        #expect(!idea.text.isEmpty && !idea.text.contains("d5"))
        #expect(idea.annotation.arrows.isEmpty)
    }

    @Test func outlookCountsInWords() {
        func outlook(_ kinds: Highlight.Kind..., errors: Int = 0) -> String {
            LocalCoach.outlook(kinds.enumerated().map { Highlight(ply: $0, kind: $1) }, errors: errors)
        }
        #expect(outlook(.mistake, .strength, .mistake) == "Ich zeige dir zwei Fehler und einen starken Zug.")
        #expect(outlook(.missedChance, .refinement, .mistake) == "Ich zeige dir einen Fehler, eine verpasste Chance und eine kleine Verbesserung.")
        // Die Tabelle darunter zählt alle Fehler, auch die ohne eigenes Highlight.
        #expect(outlook(.mistake, .strength, .mistake, errors: 3) == "Ich zeige dir die zwei wichtigsten Fehler und einen starken Zug.")
        #expect(outlook(.mistake, errors: 2) == "Ich zeige dir den wichtigsten Fehler.")
        #expect(outlook(.mistake, .missedChance, errors: 2) == "Ich zeige dir einen Fehler und eine verpasste Chance.")
        #expect(outlook() == "Mir ist kein Zug aufgefallen, über den wir sprechen müssten.")
    }
}
