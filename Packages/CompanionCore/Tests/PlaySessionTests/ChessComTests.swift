import ChessComKit
import ChessDomain
import Foundation
import Testing
@testable import PlaySession

@MainActor private final class Shelf {
    let server = FakeChessCom()
    let library: GameLibrary
    let games: AccountGames

    init(pageSize: Int = 2) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        library = GameLibrary(archive: GameArchive(directory: folder.appendingPathComponent("Games")),
                              recordings: RecordingArchive(directory: folder.appendingPathComponent("Recordings")))
        games = AccountGames(ChessComHistory(client: server.client, userName: "Ich", pageSize: pageSize), library: library)
    }

    var ids: [String?] { games.games.map(\.online?.id) }
}

@MainActor @Suite struct ChessComGamesTests {
    @Test func gameBecomesARecord() async throws {
        let shelf = Shelf()
        shelf.server.fill("2026/12", FakeChessCom.game(1_796_200_000), FakeChessCom.game(1_796_100_000, white: "Anna", black: "ICH", results: ("win", "resigned")))
        await shelf.games.load()
        let (won, lost) = (shelf.games.games[0], shelf.games.games[1])
        #expect(won.playerSide == .white && won.outcome == .win(.white, .checkmate) && won.isFinished && won.mode == .online)
        #expect(won.online == OnlineGame(id: "live/1796200000", opponentName: "Anna", opponentRating: 1320, isRated: true, platform: .chessCom))
        #expect(won.startedAt == Date(timeIntervalSince1970: 1_796_149_811) && won.lastPlayedAt == Date(timeIntervalSince1970: 1_796_200_000))
        #expect(won.lichessURL == nil && won.webPage?.platform == .chessCom && won.webPage?.url.absoluteString == "https://www.chess.com/game/live/1796200000")
        let clock = try #require(won.clock)
        #expect(clock.control == TimeControl(minutes: 10, increment: 5))
        #expect(clock.reading(.white, now: .now) == .milliseconds(550_500) && clock.reading(.black, now: .now) == .seconds(560))
        #expect(lost.playerSide == .black && lost.outcome == .win(.white, .resignation) && lost.name(of: .white) == "Anna")
        #expect(try lost.game().moves.count == 7)
        #expect(shelf.library.records.isEmpty, "angesehen ist nicht abgelegt")
        shelf.games.keep(won)
        shelf.games.keep(won)
        #expect(shelf.library.records.count == 1)
        #expect(shelf.library.records.friends.isEmpty, "bei Lichess lässt sich dieser Name nicht herausfordern")
    }

    @Test func survivesSavingAndKnowsOldGames() throws {
        let game = OnlineGame(id: "live/1", opponentName: "Anna", platform: .chessCom)
        #expect(try JSONDecoder().decode(OnlineGame.self, from: JSONEncoder().encode(game)) == game)
        let old = try JSONDecoder().decode(OnlineGame.self, from: Data(#"{"id":"abc","opponentName":"Anna","isGuest":false,"isRated":false,"isFriend":true}"#.utf8))
        #expect(old.platform == .lichess && old.url?.absoluteString == "https://lichess.org/abc")
        #expect(GameRecord(online: old, playerSide: .white).webPage?.platform == .lichess)
    }

    /// Eine Seite reicht über den Monatswechsel, ein Monat über mehrere Seiten.
    @Test func pagesAcrossMonths() async {
        let shelf = Shelf()
        shelf.server.fill("2026/12", FakeChessCom.game(50))
        shelf.server.fill("2026/10", FakeChessCom.game(30), FakeChessCom.game(40), FakeChessCom.game(20))
        shelf.server.fill("2025/01", FakeChessCom.game(10))
        await shelf.games.load()
        #expect(shelf.ids == ["live/50", "live/40"] && shelf.games.hasOlder)
        await shelf.games.load()
        #expect(shelf.ids == ["live/50", "live/40", "live/30", "live/20"] && shelf.games.hasOlder)
        await shelf.games.load()
        #expect(shelf.ids.last == "live/10" && !shelf.games.hasOlder)
        await shelf.games.load()
        #expect(shelf.server.requests == ["ich/games/archives", "ich/games/2026/12", "ich/games/2026/10", "ich/games/2025/01"], "nichts doppelt gefragt")
    }

    @Test func skipsVariants() async {
        let shelf = Shelf()
        for month in 1...4 { shelf.server.fill("2026/0\(month)", FakeChessCom.game(month, rules: month == 1 ? "chess" : "crazyhouse")) }
        await shelf.games.load()
        #expect(shelf.ids == ["live/1"] && !shelf.games.hasOlder)
    }

    @Test func problemsAndRetry() async {
        let shelf = Shelf()
        shelf.server.fill("2026/12", FakeChessCom.game(50))
        shelf.server.answer(0)
        await shelf.games.load()
        #expect(shelf.games.problem == .offline && shelf.games.hasOlder)
        shelf.server.answer(429)
        await shelf.games.load()
        #expect(shelf.games.problem == .rateLimited)
        shelf.server.answer(200)
        await shelf.games.load()
        #expect(shelf.games.problem == nil && shelf.ids == ["live/50"])
    }

    @Test func emptyAccount() async {
        let shelf = Shelf()
        await shelf.games.load()
        #expect(shelf.games.games.isEmpty && shelf.games.problem == nil && !shelf.games.hasOlder)
    }
}

@MainActor @Suite struct ChessComAccountTests {
    @Test func keepsOnlyExistingNames() async {
        let server = FakeChessCom(), account = ChessComAccount(name: nil, http: server)
        var saved: [String?] = []
        account.onChange = { saved.append($0) }
        await account.connect("niemand")
        #expect(account.name == nil && account.problem == .unknownName && saved.isEmpty)
        await account.connect(" ich ")
        #expect(account.name == "Ich" && account.problem == nil && !account.isChecking && saved == ["Ich"])
        account.reject()
        #expect(account.name == nil && account.problem == .unknownName)
        account.disconnect()
        #expect(account.problem == nil && saved == ["Ich", nil, nil])
    }

    @Test func connectionProblemKeepsTheName() async {
        let server = FakeChessCom(), account = ChessComAccount(name: "Ich", http: server)
        server.answer(0)
        await account.connect("ich")
        #expect(account.name == "Ich" && account.problem == .offline)
    }
}
