import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import Testing
@testable import PlaySession

@MainActor @Suite struct PlayerProgressTests {
    private let library: GameLibrary
    private let progress: PlayerProgress

    init() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        library = GameLibrary(archive: GameArchive(directory: folder), recordings: RecordingArchive(directory: folder.appendingPathComponent("Recordings")))
        progress = PlayerProgress(library: library)
    }

    // 1. e4 e5 2. Dh5 Sc6 3. Dxe5+ Sxe5, danach Springerzüge, bis zehn eigene Züge zusammenkommen.
    private static let opening = "e2e4 e7e5 d1h5 b8c6 h5e5 c6e5"
    private static let shuffle = " b1c3 g8f6 c3b1 f6g8 g1f3 e5c6 f3g1 c6e5 b1a3 g8h6 a3b1 h6g8 g1h3 g8f6"

    /// Weiß spielt mit. `losesQueen`: Die Auswertung wertet den Damenverlust als Patzer, sonst gilt jeder Zug als bester.
    @discardableResult
    private func play(day: Int, opponent: OpponentConfig? = .maia(.small, elo: 1200), won: Bool = false, losesQueen: Bool = false,
                      accuracy: Double = 80, moves: Int = 20, reason: GameOutcome.WinReason = .resignation, isReviewed: Bool = true) throws -> GameRecord {
        let line = (Self.opening + Self.shuffle).split(separator: " ").prefix(moves).map { ChessMove(uci: String($0))! }
        var record = GameRecord(startedAt: Date(timeIntervalSince1970: Double(day) * 86400), opponent: opponent, playerSide: .white,
                                moves: line, outcome: .win(won ? .white : .black, reason))
        if isReviewed {
            let game = try record.game()
            let reviewed = game.moves.enumerated().map { ply, move in
                let isError = losesQueen && ply == 4
                func chance(_ ply: Int) -> Double { losesQueen && ply > 4 ? (move.side == .white ? 5 : 95) : 50 }
                func score(_ ply: Int) -> Score { .centipawns(losesQueen && ply > 4 ? -800 : 0) }
                return ReviewedMove(ply: ply, side: move.side, san: move.san, move: move.move, scoreBefore: score(ply), scoreAfter: score(ply + 1),
                                    winBefore: chance(ply), winAfter: chance(ply + 1), judgement: isError ? .blunder : .best, bestMove: nil,
                                    bestLine: ply == 5 ? ["Nxe5"] : [])
            }
            record.review = GameReview(moves: reviewed, accuracyWhite: accuracy, accuracyBlack: 95)
        }
        library.add(record)
        return record
    }

    // MARK: - Eigener Schnitt

    @Test func usualPlayAveragesEarlierGames() throws {
        for (day, accuracy) in [60.0, 70, 80].enumerated() { try play(day: day, losesQueen: true, accuracy: accuracy) }
        let shown = try play(day: 3, accuracy: 99)
        try play(day: 4, accuracy: 10)
        let usual = try #require(progress.usualPlay(before: shown))
        #expect(usual == UsualPlay(games: 3, accuracy: 70, bestMoveShare: 90, errors: 1))
    }

    @Test func usualPlayNeedsThreeGamesThatCount() throws {
        try play(day: 0)
        try play(day: 1)
        try play(day: 2, isReviewed: false)
        // Zu zweit und nach wenigen Zügen aufgegeben: sagt nichts über den Spieler.
        try play(day: 3, opponent: nil)
        try play(day: 4, moves: 6)
        let shown = try play(day: 5)
        #expect(progress.usualPlay(before: shown) == nil)
        try play(day: 2, moves: 6, reason: .checkmate)
        #expect(progress.usualPlay(before: shown)?.games == 3)
    }

    // MARK: - Auswertung im Hintergrund

    @Test func onlyRecentGamesThatCountAwaitReview() throws {
        try play(day: 0, isReviewed: false)
        #expect(progress.awaitingReview != nil)
        for day in 1..<6 { try play(day: day) }
        #expect(progress.awaitingReview == nil)
        let earlier = try play(day: 6, isReviewed: false)
        let latest = try play(day: 7, isReviewed: false)
        try play(day: 8, moves: 6, isReviewed: false)
        #expect(progress.awaitingReview?.id == latest.id)
        library.update(latest.id) { $0.review = GameReview(moves: [], accuracyWhite: 80, accuracyBlack: 80) }
        #expect(progress.awaitingReview?.id == earlier.id)
    }

    // MARK: - Vorsatz

    @Test func resolutionFollowsTheMostFrequentPattern() async throws {
        for day in 0..<2 { try play(day: day, losesQueen: true) }
        await progress.update()
        #expect(progress.resolution() == nil)
        try play(day: 2, losesQueen: true)
        await progress.update()
        #expect(progress.resolution() == .guardPieces)
    }

    @Test func balanceShowsTheLastFiveGames() async throws {
        for day in 0..<5 { try play(day: day, losesQueen: day != 1) }
        let shown = try play(day: 5)
        await progress.update()
        let balance = try #require(progress.balance(of: shown))
        #expect(balance.resolution == .guardPieces && balance.counts == [0, 1, 1, 1, 0])
        #expect(balance.isKept)
        #expect(balance.text == "In dieser Partie hast du keine Figur in Gefahr gebracht. In den vier Partien davor war es zusammen dreimal.")
        // Spätere Partien ändern nicht mehr, was zu dieser gesagt wurde.
        for day in 6..<12 { try play(day: day) }
        await progress.update()
        #expect(progress.balance(of: shown) == balance)
        #expect(progress.resolution() == nil)
    }

    @Test func reviewArrivingLaterIsRead() async throws {
        let record = try play(day: 0, isReviewed: false)
        await progress.update()
        #expect(progress[record.id]?.slips == [] && progress[record.id]?.moment == nil)
        let review = try play(day: 1, losesQueen: true).review
        library.update(record.id) { $0.review = review }
        #expect(progress[record.id] == nil)
        await progress.update()
        #expect(progress[record.id]?.slips == [Slip(ply: 4, lapse: .losesPiece(.queen))])
        #expect(progress[record.id]?.moment?.text(for: .white) == "Dame verloren in Zug 3")
        #expect(progress[record.id]?.opening?.name == "Königsbauernspiel, früher Damenausfall")
    }

    // MARK: - Passende Stärke

    @Test func threeWinsSuggestOneStepUp() throws {
        for day in 0..<2 { #expect(progress.strengthAdvice(after: try play(day: day, won: true)) == nil) }
        let advice = try #require(progress.strengthAdvice(after: try play(day: 2, won: true)))
        #expect(advice.isStronger && advice.choice.config == .maia(.small, elo: 1300))
        #expect(advice.text == "Das war dein dritter Sieg in Folge. Magst du es beim nächsten Mal etwas schwerer?")
        // Wer „So lassen“ wählt, wird nicht nach jeder Partie wieder gefragt.
        #expect(progress.strengthAdvice(after: try play(day: 3, won: true)) == nil)
        #expect(progress.strengthAdvice(after: try play(day: 4, won: true)) == nil)
        #expect(progress.strengthAdvice(after: try play(day: 5, won: true))?.streak == 6)
    }

    @Test func threeLossesSuggestOneStepDown() throws {
        for day in 0..<2 { try play(day: day) }
        let advice = try #require(progress.strengthAdvice(after: try play(day: 2)))
        #expect(!advice.isStronger && advice.choice.elo == 1100)
        #expect(advice.text == "Das war deine dritte Niederlage in Folge. Magst du es beim nächsten Mal etwas leichter?")
    }

    @Test func otherStrengthOrResultStartsOver() throws {
        try play(day: 0, won: true)
        try play(day: 1, opponent: .maia(.small, elo: 1100), won: true)
        try play(day: 2, won: true)
        #expect(progress.strengthAdvice(after: try play(day: 3, won: true)) == nil)
        try play(day: 4)
        try play(day: 5, won: true)
        #expect(progress.strengthAdvice(after: try play(day: 6, won: true)) == nil)
    }

    @Test func nothingBeyondTheScale() throws {
        for day in 0..<2 { try play(day: day, opponent: .stockfish(elo: 1320)) }
        #expect(progress.strengthAdvice(after: try play(day: 2, opponent: .stockfish(elo: 1320))) == nil)
        for day in 3..<5 { try play(day: day, opponent: .stockfish(elo: nil), won: true) }
        #expect(progress.strengthAdvice(after: try play(day: 5, opponent: .stockfish(elo: nil), won: true)) == nil)
    }

    // MARK: - Eigene Spielstärke

    @Test func strengthNeedsThreeGamesThatCount() throws {
        #expect(progress.strength() == nil)
        try play(day: 0, isReviewed: false)
        try play(day: 1, isReviewed: false)
        // Zu zweit und kurz abgebrochen: sagt nichts über den Spieler.
        try play(day: 2, opponent: nil)
        try play(day: 3, moves: 6)
        #expect(progress.strength() == nil)
        try play(day: 4, won: true, isReviewed: false)
        #expect(progress.strength()?.games == 3)
    }

    /// Gleich viele Siege und Niederlagen gegen dieselbe Stärke heißt: genau diese Stärke.
    @Test func strengthFollowsTheResults() throws {
        for day in 0..<4 { try play(day: day, won: day % 2 == 0) }
        let even = try #require(progress.strength())
        #expect(even == PlayerStrength(elo: 1200, games: 4, isStated: false))
        try play(day: 4, won: true)
        let better = try #require(progress.strength())
        #expect(better.elo > even.elo)
        // Gegen einen stärkeren Gegner zählt derselbe Sieg mehr, eine Niederlage kostet wenig.
        try play(day: 5, opponent: .maia(.small, elo: 1800), won: true)
        #expect(try #require(progress.strength()).elo > better.elo)
    }

    /// Lauter Siege belegen nur, dass man stärker ist, nicht wie viel.
    @Test func strengthStaysPlausibleAfterOnlyWinsOrLosses() throws {
        for day in 0..<3 { try play(day: day, won: true) }
        let winner = try #require(progress.strength())
        #expect((1300...1500).contains(winner.elo))
        for day in 3..<40 { try play(day: day, opponent: .maia(.small, elo: 600)) }
        #expect(try #require(progress.strength()).elo == 600)
    }

    @Test func onlyRecentGamesCountForStrength() throws {
        for day in 0..<20 { try play(day: day) }
        for day in 20..<40 { try play(day: day, won: day % 2 == 0) }
        #expect(progress.strength() == PlayerStrength(elo: 1200, games: 20, isStated: false))
    }

    /// Was der Nutzer angibt, gilt sofort. Danach verschieben es nur spätere Partien.
    @Test func statedStrengthIsTheStartingPoint() throws {
        for day in 0..<5 { try play(day: day) }
        let stated = StatedStrength(elo: 1500, since: Date(timeIntervalSince1970: 5 * 86400))
        #expect(progress.strength(stated: stated) == PlayerStrength(elo: 1500, games: 0, isStated: true))
        try play(day: 6)
        let after = try #require(progress.strength(stated: stated))
        #expect(after.games == 1 && after.isStated)
        #expect((1400..<1500).contains(after.elo))
        for day in 7..<27 { try play(day: day) }
        #expect(try #require(progress.strength(stated: stated)).elo < 1000)
    }

    @Test func strengthOnlyCountsOpponentsOfKnownStrength() throws {
        for day in 0..<3 { try play(day: day) }
        var online = GameRecord(online: OnlineGame(id: "gast", opponentName: "gast"), playerSide: .white)
        online.moves = library.records[0].moves
        online.outcome = .win(.white, .resignation)
        library.add(online)
        #expect(progress.strength()?.games == 3)
        #expect(progress.strength()?.elo == 950)
    }

    // MARK: - Woher der Vorsatz kommt

    @Test func resolutionWaitsForReviewedGames() async throws {
        for day in 0..<2 { try play(day: day) }
        try play(day: 2, isReviewed: false)
        #expect(progress.awaitsResolutionGames)
        try play(day: 3)
        #expect(!progress.awaitsResolutionGames)
        await progress.update()
        #expect(progress.resolution() == nil)
    }
}
