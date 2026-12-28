import ChessDomain
import Foundation
import LichessKit
import Testing
@testable import PlaySession

@MainActor private final class Counter {
    static let path = "/api/games/user/Ich"
    let server = FakeLichess()
    let library: GameLibrary
    let games: AccountGames

    init(pageSize: Int = 2) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        library = GameLibrary(archive: GameArchive(directory: folder.appendingPathComponent("Games")),
                              recordings: RecordingArchive(directory: folder.appendingPathComponent("Recordings")))
        games = AccountGames(LichessHistory(client: server.client, userName: "Ich", pageSize: pageSize), library: library)
    }

    func reply(_ pages: [String]...) { for page in pages { queue.append(page.joined(separator: "\n")) } }
    private var queue: [String] = []
    func load() async {
        if !queue.isEmpty { server.reply(Self.path, queue.removeFirst()) }
        await games.load()
    }
    var ids: [String?] { games.games.map(\.online?.id) }
}

@MainActor @Suite struct LichessGamesTests {
    @Test func gameBecomesARecord() async throws {
        let counter = Counter()
        counter.reply([FakeLichess.archived("a"), FakeLichess.archived("b", white: "", black: "Ich", more: #""status":"outoftime","winner":"white""#)])
        await counter.load()
        let (won, lost) = (counter.games.games[0], counter.games.games[1])
        #expect(won.playerSide == .white && won.outcome == .win(.white, .checkmate) && won.isFinished && !won.isTwoPlayer)
        #expect(won.moves.map(\.uci).last == "h5f7" && won.lichessURL?.absoluteString == "https://lichess.org/a")
        #expect(won.online == OnlineGame(id: "a", opponentName: "Anna", opponentRating: 1520, isRated: true, isFriend: true))
        #expect(won.startedAt == Date(timeIntervalSince1970: 20_000 * 86_400) && won.lastPlayedAt == won.startedAt + 60)
        let clock = try #require(won.clock)
        #expect(clock.control == TimeControl(minutes: 10, increment: 5))
        #expect(clock.reading(.white, now: .now) == .seconds(550) && clock.reading(.black, now: .now) == .seconds(560))
        #expect(lost.playerSide == .black && lost.outcome == .win(.white, .timeout) && lost.online?.isGuest == true && lost.name(of: .white) == "Gast")
        #expect(try lost.game().moves.count == 7)
    }

    /// Angesehen ist nicht abgelegt: In die App kommt nur, was man auswählt, und das nur einmal.
    @Test func keepsOnlyWhatIsChosen() async throws {
        let counter = Counter()
        counter.reply([FakeLichess.archived("a"), FakeLichess.archived("b")])
        await counter.load()
        #expect(counter.library.records.isEmpty)
        let game = counter.games.games[1]
        counter.games.keep(game)
        counter.games.keep(game)
        #expect(counter.library.records.map(\.online?.id) == ["b"])
        counter.library.update(game.id) { $0.outcome = .draw(.agreement) }
        #expect(counter.games.games[1].outcome == .draw(.agreement), "zeigt den Stand der App")
    }

    /// Eine in der App gespielte Partie behält ihre Auswertung.
    @Test func recognizesGamesPlayedHere() async {
        let counter = Counter()
        let played = GameRecord(online: OnlineGame(id: "a", opponentName: "Anna"), playerSide: .white)
        counter.library.add(played)
        counter.reply([FakeLichess.archived("a")])
        await counter.load()
        #expect(counter.games.games.map(\.id) == [played.id])
    }

    @Test func loadsOlderPages() async {
        let counter = Counter()
        counter.reply([FakeLichess.archived("a", day: 9), FakeLichess.archived("b", day: 8)], [FakeLichess.archived("b", day: 8), FakeLichess.archived("c", day: 7)],
                      [FakeLichess.archived("d", day: 6)])
        await counter.load()
        #expect(counter.ids == ["a", "b"] && counter.games.hasOlder)
        await counter.load()
        #expect(counter.ids == ["a", "b", "c"])
        await counter.load()
        #expect(counter.ids == ["a", "b", "c", "d"] && !counter.games.hasOlder)
        await counter.load()
        #expect(counter.server.count("GET \(Counter.path)") == 3)
    }

    /// Eine Seite voller Varianten zählt nicht als Antwort.
    @Test func skipsVariants() async {
        let counter = Counter()
        counter.server.reply(Counter.path, [FakeLichess.archived("a", variant: "chess960"), FakeLichess.archived("b", variant: "atomic")].joined(separator: "\n"),
                             FakeLichess.archived("c"))
        await counter.games.load()
        #expect(counter.ids == ["c"] && counter.server.count("GET \(Counter.path)") == 2)
    }

    @Test func problemsAndRetry() async {
        let counter = Counter()
        counter.server.setOffline(true)
        await counter.games.load()
        #expect(counter.games.problem == .offline && !counter.games.isLoading && counter.games.hasOlder)
        counter.server.setOffline(false)
        counter.server.answer(Counter.path, 401)
        await counter.games.load()
        #expect(counter.games.problem == .signedOut)
        counter.reply([])
        await counter.load()
        #expect(counter.games.problem == nil && counter.games.games.isEmpty && !counter.games.hasOlder)
    }
}
