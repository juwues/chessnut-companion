import Analysis
import BoardLink
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

@MainActor private final class Shelf {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let library: GameLibrary
    var archive: GameArchive { GameArchive(directory: folder.appendingPathComponent("Games")) }
    private(set) var failures: [String] = []
    private(set) var changed: [GameRecord] = []

    init() {
        library = GameLibrary(archive: GameArchive(directory: folder.appendingPathComponent("Games")),
                              recordings: RecordingArchive(directory: folder.appendingPathComponent("Recordings")))
        library.onFailure = { [unowned self] what, _ in failures.append(what) }
        library.onChange = { [unowned self] in changed.append($0) }
    }

    /// Eine Datei anstelle des Ordners: Jedes Schreiben schlägt fehl.
    func block() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appendingPathComponent("Games"))
    }

    func unblock() throws { try FileManager.default.removeItem(at: folder.appendingPathComponent("Games")) }

    func stored() async -> [GameRecord] {
        await library.settle()
        return await archive.load().games
    }
}

private struct Silent: MoveProvider, PositionAnalyzer {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { throw EngineError.noLegalMove }
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        PositionEvaluation(lines: [EngineLine(score: .centipawns(0), pv: [], depth: 1)])
    }
}

@MainActor @Suite struct GameLibraryTests {
    private let link = URL(string: "https://lichess.org/abc")
    private let moves = ["f2f3", "e7e5", "g2g4", "d8h4"].map { ChessMove(uci: $0)! }

    /// Auswertung und Upload kennen den Stand des jeweils anderen nicht.
    @Test func reviewAndUploadKeepEachOther() async throws {
        let shelf = Shelf()
        let record = GameRecord(startedAt: Date(timeIntervalSince1970: 1000), opponent: nil, playerSide: .white, moves: moves, outcome: .win(.black, .checkmate))
        shelf.library.add(record)
        let review = try ReviewSession(record: record, reviewer: GameReviewer(analyzer: Silent(), predictor: nil), coach: nil) { shelf.library.apply($0) }
        shelf.library.update(record.id) { $0.lichessURL = link }
        review.startReview()
        await eventually("ausgewertet") { review.state == .done }
        let saved = try #require(await shelf.stored().first)
        #expect(saved.review != nil && saved.lichessURL == link && saved.moves == moves)
        #expect(saved == shelf.library[record.id])
    }

    @Test func gameIsCreatedWithItsFirstMove() async throws {
        let shelf = Shelf()
        let session = try GameSession(record: GameRecord(opponent: nil, playerSide: .white), opponent: Silent(), onChange: { shelf.library.apply($0) })
        session.start()
        #expect(shelf.library.records.isEmpty)
        session.play(ChessMove(uci: "e2e4")!)
        shelf.library.update(session.id) { $0.lichessURL = link }
        session.play(ChessMove(uci: "e7e5")!)
        session.letComputerTakeOver(.black, as: .maia(.small, elo: 1500))
        session.pause()
        let saved = try #require(await shelf.stored().first)
        #expect(saved.moves.count == 2 && saved.opponent == .maia(.small, elo: 1500) && saved.lichessURL == link)
        #expect(saved.clock == session.record.clock && saved.handovers == session.record.handovers)
    }

    @Test func deletedGamesStayDeleted() async {
        let shelf = Shelf()
        var record = GameRecord(opponent: nil, playerSide: .white, moves: moves)
        shelf.library.add(record)
        #expect(await shelf.stored().count == 1)
        shelf.library.delete(record.id)
        // Eine Auswertung, die noch lief, meldet sich zu spät.
        shelf.library.apply(.applying(to: &record) { $0.outcome = .win(.black, .checkmate) })
        #expect(shelf.library.records.isEmpty)
        #expect(await shelf.stored().isEmpty)
    }

    /// Bis zum Leeren liegt die Datei noch da. Zurückgeholt fehlt nichts, auch nicht, was währenddessen fertig wurde.
    @Test func trashedGameComesBackComplete() async {
        let shelf = Shelf()
        var games = (0..<3).map { GameRecord(startedAt: Date(timeIntervalSince1970: 3000 - Double($0)), opponent: nil, playerSide: .white, moves: moves) }
        for game in games.reversed() { shelf.library.add(game) }
        let id = games[1].id
        shelf.library.trash(id)
        #expect(shelf.library.records == [games[0], games[2]] && shelf.library.trashed == games[1])
        #expect(await shelf.stored().count == 3)
        shelf.library.apply(.applying(to: &games[1]) { $0.outcome = .win(.black, .checkmate) })
        shelf.library.update(id) { $0.lichessURL = link }
        games[1].lichessURL = link
        #expect(shelf.library.records.count == 2, "bleibt weg, solange niemand sie zurückholt")
        shelf.library.restore()
        #expect(shelf.library.records == games && shelf.library.trashed == nil)
        #expect(await shelf.stored() == games)
    }

    @Test func trashIsEmptiedByTheNextGame() async {
        let shelf = Shelf()
        var gone: [UUID] = []
        shelf.library.onDelete = { gone.append($0) }
        let games = (0..<3).map { _ in GameRecord(opponent: nil, playerSide: .white, moves: moves) }
        games.forEach(shelf.library.add)
        // Gleich nach dem Anlegen: Das Speichern steht noch aus und darf die Datei nicht schon löschen.
        shelf.library.trash(games[0].id)
        #expect(await shelf.stored().count == 3)
        shelf.library.trash(games[1].id)
        #expect(gone == [games[0].id] && shelf.library.trashed == games[1])
        #expect(await shelf.stored().count == 2)
        shelf.library.emptyTrash()
        shelf.library.restore()
        #expect(gone == games.prefix(2).map(\.id) && shelf.library.records == [games[2]])
        #expect(await shelf.stored().map(\.id) == [games[2].id])
    }

    /// Wer sie inzwischen neu importiert hat, bekommt sie nicht doppelt.
    @Test func restoringSkipsAGameImportedAgain() {
        let shelf = Shelf()
        let games = (0..<2).map { _ in GameRecord(online: OnlineGame(id: "abc", opponentName: "Anna"), playerSide: .white) }
        shelf.library.add(games[0])
        shelf.library.trash(games[0].id)
        shelf.library.add(games[1])
        shelf.library.restore()
        #expect(shelf.library.records == [games[1]] && shelf.library.trashed == nil)
    }

    /// Viele Änderungen kurz nacheinander: Auf der Platte liegt am Ende immer der letzte Stand.
    @Test func lastChangeWins() async {
        let shelf = Shelf()
        let record = GameRecord(opponent: nil, playerSide: .white)
        shelf.library.add(record)
        for count in 1...4 {
            shelf.library.update(record.id) { $0.moves = Array(moves.prefix(count)) }
            await Task.yield()
        }
        #expect(await shelf.stored().first?.moves == moves)
        #expect(shelf.changed.count == 5)
    }

    @Test func failedSavingIsReportedOnceAndCaughtUp() async throws {
        let shelf = Shelf()
        try shelf.block()
        let first = GameRecord(startedAt: Date(timeIntervalSince1970: 2000), opponent: nil, playerSide: .white, moves: moves)
        let second = GameRecord(startedAt: Date(timeIntervalSince1970: 1000), opponent: nil, playerSide: .black, moves: moves)
        shelf.library.add(first)
        await shelf.library.settle()
        #expect(shelf.library.isSavingProblemShown && shelf.failures == ["Partie speichern"])
        shelf.library.isSavingProblemShown = false
        shelf.library.add(second)
        await shelf.library.settle()
        #expect(!shelf.library.isSavingProblemShown, "nicht nach jedem Zug noch einmal")

        try shelf.unblock()
        shelf.library.retry()
        #expect(await shelf.stored().map(\.id) == [first.id, second.id])

        // Danach ist ein neuer Fehler wieder eine Meldung wert.
        try FileManager.default.removeItem(at: shelf.folder)
        try shelf.block()
        shelf.library.update(first.id) { $0.outcome = .win(.black, .checkmate) }
        await shelf.library.settle()
        #expect(shelf.library.isSavingProblemShown)
    }

    @Test func loadingAddsWhatIsStored() async throws {
        let shelf = Shelf()
        let old = GameRecord(startedAt: Date(timeIntervalSince1970: 1000), opponent: nil, playerSide: .white, moves: moves)
        try await shelf.archive.save(old)
        try Data("kaputt".utf8).write(to: shelf.folder.appendingPathComponent("Games/x.json"))
        let new = GameRecord(opponent: nil, playerSide: .white)
        shelf.library.add(new)
        await shelf.library.load()
        #expect(shelf.library.records.map(\.id) == [new.id, old.id])
        #expect(shelf.library.unreadable == 1 && shelf.failures == ["Partie x.json lesen"])
        #expect(shelf.changed.map(\.id) == [new.id], "Laden ist keine Änderung")
    }

    @Test func recordingIsAddedOnce() async throws {
        let shelf = Shelf()
        var game = ChessGame(), placements = [game.placement]
        for move in moves where (try? game.play(move)) != nil { placements.append(game.placement) }
        let recording = BoardRecording(placements)
        let games = recording.games().map { GameRecord($0, importedAt: Date(timeIntervalSince1970: 1000)) }
        #expect(try await shelf.library.add(games, from: recording))
        #expect(try await !shelf.library.add(games, from: recording))
        #expect(shelf.library.records == games && shelf.changed == games)
        #expect(await shelf.stored() == games)
    }

    @Test func unplayedAndFriends() {
        func online(_ name: String, at time: Double, isFriend: Bool = true) -> GameRecord {
            var record = GameRecord(online: OnlineGame(id: name, opponentName: name, opponentRating: 1500, isFriend: isFriend), playerSide: .white)
            record.lastMoveAt = Date(timeIntervalSince1970: time)
            return record
        }
        let empty = GameRecord(opponent: nil, playerSide: .white)
        let records = [online("Anna", at: 1), online("Fremd", at: 4, isFriend: false), online("Bert", at: 3), online("Anna", at: 5), empty]
        #expect(records.friends == ["Anna", "Bert"])
        #expect(records.unplayed == [empty])
    }
}
