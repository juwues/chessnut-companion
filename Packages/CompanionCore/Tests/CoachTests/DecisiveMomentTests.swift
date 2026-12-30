import Analysis
import ChessDomain
import EngineKit
import Testing
@testable import Coach

@Suite struct ResolutionTests {
    @Test func mostFrequentPatternWins() {
        #expect(Resolution.mostNeeded(for: [.losesPiece(.queen), .allowsFork, .missesMate]) == .guardPieces)
        #expect(Resolution.mostNeeded(for: [.missesPiece(.rook), .allowsMate]) == .guardKing)
        #expect(Resolution.mostNeeded(for: [.unclear, .allowsPromotion]) == nil)
        #expect(Resolution.mostNeeded(for: [.missesMate, .missesMate], atLeast: 3) == nil)
    }

    @Test func tallyReadsNaturally() {
        #expect(Resolution.guardPieces.tally(0) == "In dieser Partie hast du keine Figur in Gefahr gebracht.")
        #expect(Resolution.guardKing.tally(1) == "In dieser Partie hast du einmal ein Matt zugelassen.")
        #expect(Resolution.seeChances.tally(12) == "In dieser Partie hast du 12-mal eine große Chance ausgelassen.")
    }

    @Test(arguments: [
        (1, [1, 1, 0, 0], "In dieser Partie hast du einmal eine große Chance ausgelassen. In den vier Partien davor war es zusammen zweimal."),
        (0, [0, 0, 1], "In dieser Partie hast du keine große Chance ausgelassen. In den drei Partien davor war es einmal."),
        (2, [0, 0, 0, 0], "In dieser Partie hast du zweimal eine große Chance ausgelassen. In den vier Partien davor kein einziges Mal."),
        (0, [0, 0, 0], "In dieser Partie hast du keine große Chance ausgelassen. In den drei Partien davor auch nicht."),
    ])
    func tallyComparesWithTheGamesBefore(count: Int, before: [Int], text: String) {
        #expect(Resolution.seeChances.tally(count, before: before) == text)
    }
}

@Suite struct DecisiveMomentTests {
    /// Baut eine Auswertung aus Bewertungen aus Sicht von Weiß, eine mehr als Züge.
    private func played(_ moves: String, _ scores: [Score], best: [Int: String] = [:], outcome: GameOutcome?) throws -> (ChessGame, GameReview) {
        var game = try ChessGame(moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! })
        game.restore(outcome: outcome)
        let reviewed = game.moves.enumerated().map { ply, move in
            func own(_ score: Score) -> Score { move.side == .white ? score : score.negated }
            let before = own(scores[ply]), after = own(scores[ply + 1])
            let line = best[ply]?.split(separator: " ").map(String.init) ?? []
            return ReviewedMove(ply: ply, side: move.side, san: move.san, move: move.move, scoreBefore: scores[ply], scoreAfter: scores[ply + 1],
                                winBefore: WinProbability.percent(for: before), winAfter: WinProbability.percent(for: after),
                                judgement: MoveClassifier.judgement(before: before, after: after, isBest: false), bestMove: nil, bestLine: line)
        }
        return (game, GameReview(moves: reviewed, accuracyWhite: 50, accuracyBlack: 50))
    }

    private let even = Score.centipawns(0)

    /// 1. e4 e5 2. Dh5 Sc6 3. Dxe5+ Sxe5: Weiß stellt die Dame ein.
    private func lostQueen(_ outcome: GameOutcome?) throws -> (ChessGame, GameReview) {
        try played("e2e4 e7e5 d1h5 b8c6 h5e5 c6e5 d2d4", [even, even, even, even, even, .centipawns(-800), .centipawns(-800), .centipawns(-800)],
                   best: [5: "Nxe5"], outcome: outcome)
    }

    @Test func lostPieceFromBothSides() throws {
        let (game, review) = try lostQueen(.win(.black, .resignation))
        let moment = try #require(LocalCoach.decisiveMoment(of: game, review: review))
        #expect(moment == DecisiveMoment(side: .white, event: .losesPiece(.queen), ply: 5, number: 3))
        #expect(moment.text(for: .white) == "Dame verloren in Zug 3")
        #expect(moment.text(for: .black) == "Dame gewonnen in Zug 3")
        #expect(moment.text(naming: "Weiß") == "Weiß verliert in Zug 3 die Dame")
    }

    /// Ohne Ergebnis, etwa aus dem Brettspeicher, zählt, wer am Ende verloren steht.
    @Test func openResult() throws {
        let (game, review) = try lostQueen(nil)
        #expect(LocalCoach.decisiveMoment(of: game, review: review)?.event == .losesPiece(.queen))
    }

    /// Der Gegner hat die Dame stehen lassen: „verloren“ wäre falsch.
    @Test func pieceThatSurvivedIsNotLost() throws {
        let (game, review) = try played("e2e4 e7e5 d1h5 b8c6 h5e5 f8e7", [even, even, even, even, even, .centipawns(-800), .centipawns(-300)],
                                        best: [5: "Nxe5"], outcome: .win(.black, .resignation))
        #expect(LocalCoach.decisiveMoment(of: game, review: review) == DecisiveMoment(side: .white, event: .turningPoint, ply: 4, number: 3))
    }

    /// Dame gegen Dame, dabei fällt ein Läufer: Von der Dame darf keine Rede sein.
    @Test func tradedQueenIsNotLost() throws {
        let (game, review) = try played("e2e4 e7e5 d1g4 d8g5 g4g5 f8e7 g5e7 g8e7 d2d4 b8c6", Array(repeating: even, count: 4) + Array(repeating: Score.centipawns(500), count: 7),
                                        outcome: .win(.white, .resignation))
        #expect(LocalCoach.decisiveMoment(of: game, review: review)?.text(for: .black) == "Läufer verloren in Zug 4")
    }

    /// Der entscheidende Fehler blieb unscheinbar, der nächste kostete die Dame.
    @Test func laterVisibleLossNamesTheMoment() throws {
        let (game, review) = try played("e2e4 e7e5 a2a3 b8c6 d1h5 a7a6 h5e5 c6e5 d2d4",
                                        [even, even, even, .centipawns(-200), .centipawns(-200), .centipawns(-200), .centipawns(-200)] + Array(repeating: Score.centipawns(-900), count: 3),
                                        outcome: .win(.black, .resignation))
        #expect(LocalCoach.decisiveMoment(of: game, review: review)?.text(for: .white) == "Dame verloren in Zug 4")
    }

    @Test func allowedMate() throws {
        let (game, review) = try played("f2f3 e7e5 g2g4 d8h4", [even, even, even, .mate(-1), .mate(-1)], best: [3: "Qh4#"], outcome: .win(.black, .checkmate))
        let moment = try #require(LocalCoach.decisiveMoment(of: game, review: review))
        #expect(moment.text(for: .white) == "Matt zugelassen in Zug 2" && moment.text(for: .black) == "Mattangriff ab Zug 2")
        #expect(moment.text(naming: "Weiß") == "Weiß lässt in Zug 2 ein Matt zu")
    }

    /// Das Fazit sagt „Es lag nicht an einem einzelnen Zug“ oder „Keiner von euch kam entscheidend in Vorteil“. Ein Wendepunkt widerspräche dem.
    @Test(arguments: [
        ([0, 0, 0, -130, -130, -260, -400], GameOutcome.win(.black, .resignation), Verdict.Story.outplayed),
        ([0, 0, 0, -200, 0, 0, 0], .draw(.agreement), .evenDraw),
    ])
    func turningPointNeverContradictsTheVerdict(scores: [Int], outcome: GameOutcome, story: Verdict.Story) throws {
        let (game, review) = try played("e2e4 e7e5 a2a3 a7a6 b2b3 b7b6", scores.map(Score.centipawns), outcome: outcome)
        #expect(!review.errors(of: .white).isEmpty)
        #expect(review.verdict(for: .white, in: game).story == story)
        #expect(LocalCoach.decisiveMoment(of: game, review: review) == nil)
    }

    @Test func noSingleMoveDecided() throws {
        // Zug um Zug schlechter, ohne einen Fehler.
        let slow = try played("e2e4 e7e5 a2a3 a7a6 b2b3 b7b6", [even, even, even, .centipawns(-60), .centipawns(-60), .centipawns(-120), .centipawns(-200)], outcome: .win(.black, .resignation))
        #expect(LocalCoach.decisiveMoment(of: slow.0, review: slow.1) == nil)
        // Auf Zeit verloren, obwohl die Stellung gut war.
        let onTime = try played("e2e4 e7e5 a2a3", [even, even, even, even], outcome: .win(.black, .timeout))
        #expect(LocalCoach.decisiveMoment(of: onTime.0, review: onTime.1) == nil)
    }
}
