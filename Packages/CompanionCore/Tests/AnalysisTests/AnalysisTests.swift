import ChessDomain
import EngineKit
import Testing
@testable import Analysis

/// Antwortet je Anzahl gespielter Züge mit einer festen Bewertung.
actor FakeAnalyzer: PositionAnalyzer {
    let lines: [Int: EngineLine]
    private(set) var requests: [Int] = []
    init(_ lines: [Int: EngineLine] = [:]) { self.lines = lines }
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        requests.append(position.moves.count)
        return PositionEvaluation(lines: [lines[position.moves.count] ?? EngineLine(score: .centipawns(0), pv: [], depth: 1)])
    }
}

struct FailingPredictor: HumanMovePredictor {
    func probabilities(for position: EnginePosition, elo: Int) async throws -> [ChessMove: Double] {
        throw EngineError.failed("aus")
    }
}

struct FixedPredictor: HumanMovePredictor {
    func probabilities(for position: EnginePosition, elo: Int) async throws -> [ChessMove: Double] {
        [ChessMove(uci: "f2f3")!: 0.25]
    }
}

private func line(_ score: Score, _ pv: String = "") -> EngineLine {
    EngineLine(score: score, pv: pv.split(separator: " ").map(String.init), depth: 10)
}

private func game(_ uci: String) throws -> ChessGame {
    try ChessGame(moves: uci.split(separator: " ").map { ChessMove(uci: String($0))! })
}

@Suite struct WinProbabilityTests {
    @Test func formula() {
        #expect(WinProbability.percent(for: .centipawns(0)) == 50)
        #expect(abs(WinProbability.percent(for: .centipawns(100)) - 59.10) < 0.05)
        #expect(WinProbability.percent(for: .centipawns(5000)) == WinProbability.percent(for: .centipawns(1000)))
        #expect(WinProbability.percent(for: .mate(3)) == 100)
        #expect(WinProbability.percent(for: .mate(-2)) == 0)
        #expect(WinProbability.percent(for: .mate(0)) == 0)
        #expect(WinProbability.winningChances(for: .mate(1)) == 1)
    }
}

@Suite struct MoveClassifierTests {
    func judge(_ before: Score, _ after: Score, best: Bool = false) -> MoveJudgement {
        MoveClassifier.judgement(before: before, after: after, isBest: best)
    }

    @Test func thresholds() {
        #expect(judge(.centipawns(0), .centipawns(-40)) == .good)
        #expect(judge(.centipawns(0), .centipawns(-60)) == .inaccuracy)
        #expect(judge(.centipawns(0), .centipawns(-120)) == .mistake)
        #expect(judge(.centipawns(0), .centipawns(-200)) == .blunder)
        #expect(judge(.centipawns(0), .centipawns(-500), best: true) == .best)
    }

    @Test func mateCreated() {
        #expect(judge(.centipawns(0), .mate(-3)) == .blunder)
        #expect(judge(.centipawns(-800), .mate(-3)) == .mistake)
        #expect(judge(.centipawns(-1200), .mate(-3)) == .inaccuracy)
    }

    @Test func mateLost() {
        #expect(judge(.mate(3), .centipawns(0)) == .blunder)
        #expect(judge(.mate(3), .centipawns(800)) == .mistake)
        #expect(judge(.mate(3), .centipawns(1500)) == .inaccuracy)
        #expect(judge(.mate(3), .mate(-1)) == .blunder)
    }

    @Test func mateDelayedOrAlreadyLostIsFine() {
        #expect(judge(.mate(2), .mate(5)) == .good)
        #expect(judge(.mate(-5), .mate(-2)) == .good)
        #expect(judge(.centipawns(300), .mate(4)) == .good)
    }
}

@Suite struct AccuracyTests {
    @Test func perMove() {
        #expect(Accuracy.move(winBefore: 50, winAfter: 60) == 100)
        #expect(abs(Accuracy.move(winBefore: 60, winAfter: 50) - 64.58) < 0.05)
        #expect(Accuracy.move(winBefore: 100, winAfter: 0) == 0)
    }

    @Test func wholeGame() {
        let perfect = Accuracy.game(whiteWinPercents: [50, 50, 50, 50, 50], startSide: .white)
        #expect(abs(perfect.white - 100) < 0.001 && abs(perfect.black - 100) < 0.001)
        let blunder = Accuracy.game(whiteWinPercents: [50, 20, 20, 20, 20], startSide: .white)
        #expect(blunder.white < 70)
        #expect(blunder.black > 99)
        let blackStarts = Accuracy.game(whiteWinPercents: [50, 80], startSide: .black)
        #expect(blackStarts.black < 40)
        #expect(blackStarts.white == 100)
    }
}

@Suite struct GameReviewerTests {
    @Test func foolsMate() async throws {
        let analyzer = FakeAnalyzer([
            0: line(.centipawns(30), "e2e4 e7e5"),
            1: line(.centipawns(50), "e7e5"),
            2: line(.centipawns(-60), "e2e4"),
            3: line(.mate(1), "d8h4"),
        ])
        let reviewer = GameReviewer(analyzer: analyzer, predictor: FixedPredictor())
        let review = try await reviewer.review(try game("f2f3 e7e5 g2g4 d8h4"), playerElo: 1200) { _ in }
        #expect(await analyzer.requests == [0, 1, 2, 3])
        #expect(review.moves.count == 4)
        #expect(review.moves[0].bestLine == ["e4", "e5"])
        #expect(review.moves[0].humanLikelihood == 0.25)
        #expect(review.moves[1].judgement == .best)
        #expect(review.moves[2].judgement == .blunder)
        #expect(review.moves[2].scoreAfter == .mate(-1))
        #expect(review.moves[3].judgement == .best)
        #expect(review.moves[3].winAfter == 100)
        #expect(review.moves[3].scoreAfter == .mate(-1))
        #expect(review.accuracyBlack > review.accuracyWhite)
    }

    @Test func failingPredictorAndProgress() async throws {
        let collected = Collector()
        let reviewer = GameReviewer(analyzer: FakeAnalyzer(), predictor: FailingPredictor())
        let review = try await reviewer.review(try game("e2e4 e7e5"), playerElo: 1200) { collected.add($0) }
        #expect(review.moves.count == 2)
        #expect(review.moves[0].humanLikelihood == nil)
        #expect(collected.values.last == 1)
        #expect(collected.values == collected.values.sorted())
    }

    @Test func onlyLegalMoveIsBest() async throws {
        let start = ChessGame(fen: "7k/8/8/8/8/8/6q1/7K w - - 0 1")!
        var played = start
        try played.play(ChessMove(uci: "h1g2")!)
        let analyzer = FakeAnalyzer([1: line(.centipawns(900))])
        let review = try await GameReviewer(analyzer: analyzer, predictor: nil).review(played, playerElo: 1000) { _ in }
        #expect(review.moves[0].judgement == .best)
    }

    @Test func cancellation() async throws {
        let analyzer = FakeAnalyzer()
        let played = try game("e2e4 e7e5")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await GameReviewer(analyzer: analyzer, predictor: nil).review(played, playerElo: 1000) { _ in }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await analyzer.requests.isEmpty)
    }
}

final class Collector: @unchecked Sendable {
    // Sicher: Zugriffe nur nacheinander aus dem einen Review-Task.
    var values: [Double] = []
    func add(_ value: Double) { values.append(value) }
}

@Suite struct CriticalMomentTests {
    func reviewed(_ ply: Int, _ before: Double, _ after: Double, _ judgement: MoveJudgement) -> ReviewedMove {
        ReviewedMove(ply: ply, side: ply % 2 == 0 ? .white : .black, san: "a3", move: ChessMove(uci: "a2a3")!,
                     scoreBefore: .centipawns(0), scoreAfter: .centipawns(0), winBefore: before, winAfter: after,
                     judgement: judgement, bestMove: nil, bestLine: [])
    }

    @Test func largestLossesInGameOrder() {
        let review = GameReview(moves: [
            reviewed(0, 50, 44, .inaccuracy), reviewed(1, 56, 30, .blunder), reviewed(2, 70, 40, .blunder),
            reviewed(4, 40, 39, .good), reviewed(6, 39, 10, .blunder), reviewed(8, 4, 0, .inaccuracy),
        ], accuracyWhite: 0, accuracyBlack: 0)
        #expect(review.criticalMoments(for: .white, limit: 2).map(\.ply) == [2, 6])
        #expect(review.criticalMoments(for: .white).map(\.ply) == [0, 2, 6])
        #expect(review.criticalMoments(for: .black).map(\.ply) == [1])
    }

    @Test func missedChanceAfterOpponentBlunder() {
        let review = GameReview(moves: [reviewed(1, 60, 30, .blunder), reviewed(2, 70, 50, .blunder)],
                                accuracyWhite: 0, accuracyBlack: 0)
        #expect(review.criticalMoments(for: .white).map(\.ply) == [2])
    }
}
