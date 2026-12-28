import Analysis
import BoardLink
import ChessDomain
import Foundation
import Testing
@testable import PlaySession

@MainActor @Suite struct BoardImportTests {
    private func recording(_ moves: String, from start: ChessGame = ChessGame()) throws -> BoardRecording {
        var game = start, placements = [start.placement]
        for move in moves.split(separator: " ") { try game.play(ChessMove(uci: String(move))!); placements.append(game.placement) }
        return BoardRecording(placements)
    }

    private func connected(_ recordings: [BoardRecording]) async -> (SimulatedBoard, BoardHub) {
        let board = SimulatedBoard(recordings: recordings), hub = BoardHub(connection: board)
        hub.connect()
        for _ in 0..<200 where hub.storedGames != recordings.count { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(hub.storedGames == recordings.count)
        return (board, hub)
    }

    @Test func movesEveryGameToThePhone() async throws {
        let mate = "f2f3 e7e5 g2g4 d8h4"
        let (board, hub) = await connected([try recording("e2e4 e7e5 g1f3 b8c6"), try recording("d2d4"), try recording(mate), BoardRecording([.empty])])
        var saved: [GameRecord] = []
        let run = BoardImport(hub: hub) { _, records in
            #expect(board.recordings.count + saved.count >= 3, "Gelöscht wird erst nach dem Speichern")
            saved += records
            return true
        }
        await run.run(includingOlder: true)
        #expect(run.state == .done)
        #expect(run.unreadable == 1)
        #expect(run.games == saved && saved.map(\.moves.count) == [4, 1, 4])
        #expect(board.recordings.count == 1, "Für die älteste muss nichts weichen")
        #expect(saved[0].outcome == .win(.black, .checkmate) && saved[1].outcome == nil)
        #expect(saved[1].resultTitle == "Ergebnis offen" && saved[1].standText == nil, "Zu Ende gespielt, nur ohne Ergebnis")
        #expect(saved.allSatisfy { $0.isFinished && !$0.isInterrupted && $0.isTwoPlayer && $0.isImported })
        // Auch in der Liste steht die neueste oben.
        #expect(saved.reversed().played == saved)
        #expect(saved.current == nil)
        for _ in 0..<100 where hub.storedGames != 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(hub.storedGames == 1 && hub.newGames == 0)
    }

    @Test func failedSaveKeepsTheGameOnTheBoard() async throws {
        let (board, hub) = await connected([try recording("e2e4 e7e5")])
        let run = BoardImport(hub: hub) { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        await run.run(includingOlder: true)
        #expect(run.state == .failed(.saving))
        #expect(board.recordings.count == 1 && run.games.isEmpty)
    }

    @Test func stopsWhenTheBoardKeepsTheGame() async throws {
        let (board, hub) = await connected([try recording("e2e4 e7e5"), try recording("d2d4 d7d5")])
        board.keepRecordings()
        let archive = RecordingArchive(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let run = BoardImport(hub: hub) { recording, records in
            if await archive.contains(recording) { return false }
            try await archive.save(recording, games: records.map(\.id), importedAt: .now)
            return true
        }
        await run.run(includingOlder: true)
        #expect(run.state == .failed(.board(.notDeleted)))
        #expect(run.games.count == 1, "Was schon geholt ist, bleibt")
        // Beim nächsten Versuch entsteht keine doppelte Partie.
        board.keepRecordings(false)
        await run.run(includingOlder: true)
        #expect(run.state == .done && board.recordings.count == 1)
        #expect(run.games.map { $0.moves.first?.uci } == ["d2d4", "e2e4"])
        #expect(run.games.reversed().played == run.games)
    }

    @Test func leavesTheBoardAlone() async throws {
        let (board, hub) = await connected([try recording("e2e4 e7e5"), try recording("d2d4 d7d5")])
        let archive = RecordingArchive(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let run = BoardImport(hub: hub) { recording, records in
            if await archive.contains(recording) { return false }
            try await archive.save(recording, games: records.map(\.id), importedAt: .now)
            return true
        }
        #expect(hub.newGames == 2)
        await run.run(includingOlder: false)
        #expect(run.state == .done && run.older == 1)
        #expect(run.games.map { $0.moves.first?.uci } == ["d2d4"])
        #expect(board.recordings.count == 2)
        #expect(hub.newGames == 0, "Was liegen bleibt, wird nicht wieder angeboten")
        // Noch einmal laden legt nichts doppelt an.
        await run.run(includingOlder: false)
        #expect(run.state == .done && run.games.count == 1 && run.unreadable == 0 && board.recordings.count == 2)
        // Für die ältere muss die jüngere weichen, die ältere selbst bleibt liegen.
        await run.run(includingOlder: true)
        #expect(run.state == .done && run.older == 0 && board.recordings.count == 1)
        #expect(run.games.map { $0.moves.first?.uci } == ["d2d4", "e2e4"])
    }

    @Test func failedSaveIsOfferedAgain() async throws {
        let (_, hub) = await connected([try recording("e2e4 e7e5")])
        await BoardImport(hub: hub) { _, _ in throw CocoaError(.fileWriteOutOfSpace) }.run(includingOlder: false)
        #expect(hub.newGames == 1)
    }

    @Test func gamesAreNewAgainOnceTheBoardWasCleared() async throws {
        let (board, hub) = await connected([try recording("e2e4 e7e5"), try recording("d2d4 d7d5")])
        var stored: [Int] = []
        hub.onKeptGames = { stored.append($0) }
        hub.keptGames = 2
        try await board.deleteNewestGame()
        for _ in 0..<200 where hub.keptGames != 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(stored == [2, 1])
        // Die Verbindung zu verlieren ist kein Löschen.
        hub.disconnect()
        for _ in 0..<200 where hub.state.isConnected { try await Task.sleep(for: .milliseconds(10)) }
        #expect(hub.keptGames == 1 && hub.newGames == 0)
    }

    @Test func withoutBoard() async {
        let run = BoardImport(hub: BoardHub(connection: SimulatedBoard())) { _, _ in true }
        await run.run(includingOlder: true)
        #expect(run.state == .failed(.board(.notConnected)))
    }

    @Test func recordingsLiveAsLongAsTheirGames() async throws {
        let archive = RecordingArchive(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let recording = try recording("e2e4 e7e5"), ids = [UUID(), UUID()]
        try await archive.save(recording, games: ids, importedAt: .now)
        await archive.forget(game: ids[0])
        #expect(await archive.contains(recording))
        await archive.forget(game: ids[1])
        #expect(await !archive.contains(recording))
    }

    @Test func importedGameSurvivesSavingAndExport() throws {
        let game = GameRecord(try #require(recording("e2e4 e7e5 g1f3 b8c6").games().first), importedAt: Date(timeIntervalSince1970: 1_797_600_000))
        #expect(try JSONDecoder().decode(GameRecord.self, from: JSONEncoder().encode(game)) == game)
        let pgn = try game.pgn(playerName: "Ich")
        #expect(pgn.contains("[Date \"????.??.??\"]") && pgn.contains("[White \"Weiß\"]") && pgn.contains("[Result \"*\"]"))
        #expect(pgn.contains("1. e4 e5 2. Nf3 Nc6 *"))
    }
}
