import ChessDomain
import EngineKit
import Testing
@testable import PlaySession

@Suite struct ThinkTimeTests {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64 = 42
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 32)
        }
    }

    private func samples(_ pace: OpponentPace, _ game: ChessGame) -> [Duration] {
        var dice = Dice()
        return (0..<400).map { _ in ThinkTime(pace: pace).duration(for: game, using: &dice) }
    }

    private func mean(_ values: [Duration]) -> Duration { values.reduce(.zero, +) / values.count }

    /// Mittelspiel ohne Zugzwang und ohne offenen Abtausch.
    private let quiet = ChessGame(fen: "r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 8")!

    @Test func naturalPaceVariesWithinBounds() {
        let times = samples(.natural, quiet)
        #expect(Set(times).count > 300)
        #expect(times.allSatisfy { $0 >= .seconds(1) && $0 <= .seconds(6) })
    }

    @Test func obviousMovesComeFaster() throws {
        let recapture = try ChessGame(moves: ["e2e4", "d7d5", "e4d5"].map { ChessMove(uci: $0)! })
        let onlyMove = try #require(ChessGame(fen: "7k/8/8/8/8/8/6q1/7K w - - 0 1"))
        #expect(onlyMove.legalMoves.count == 1)
        #expect(mean(samples(.natural, recapture)) < mean(samples(.natural, quiet)) * 0.7)
        #expect(mean(samples(.natural, onlyMove)) < mean(samples(.natural, quiet)) * 0.7)
        #expect(mean(samples(.natural, ChessGame())) < mean(samples(.natural, quiet)))
    }

    @Test func paces() {
        #expect(mean(samples(.relaxed, quiet)) > mean(samples(.natural, quiet)) * 1.5)
        #expect(Set(samples(.instant, quiet)).count == 1)
        #expect(ThinkTime.none.duration(for: quiet) == .zero)
    }

    @Test func paceBelongsToPlayStyle() {
        #expect(OpponentChoice.Engine.maia.usualPace == .natural)
        #expect(OpponentChoice.Engine.stockfish.usualPace == .instant)
    }

    /// Auch eine eigene Mischung wie Stockfish in natürlichem Tempo gilt genau so, wie sie eingestellt ist.
    @Test(arguments: OpponentPace.allCases) func preferredEngineKeepsChosenPace(_ pace: OpponentPace) {
        #expect(ThinkTime(pace: pace, for: .stockfish).pace(of: .stockfish(elo: 1500)) == pace)
        #expect(ThinkTime(pace: pace, for: .maia).pace(of: .maia(.small, elo: 1500)) == pace)
    }

    @Test func otherEngineForOneGameBringsItsOwnPace() {
        let maiaPlayer = ThinkTime(pace: .relaxed, for: .maia), stockfishPlayer = ThinkTime(pace: .instant, for: .stockfish)
        #expect(maiaPlayer.pace(of: .stockfish(elo: nil)) == .instant)
        #expect(maiaPlayer.duration(for: quiet, of: .stockfish(elo: nil)) == .milliseconds(700))
        #expect(stockfishPlayer.pace(of: .maia(.small, elo: 1200)) == .natural)
        #expect(ThinkTime.none.pace(of: .stockfish(elo: 1500)) == nil)
    }
}
