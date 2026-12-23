import BoardLink
import ChessDomain
import Coach
import EngineKit
import Foundation
import Testing
@testable import PlaySession

/// Liefert vorgegebene Züge; hält auf Wunsch an, bis `release` kommt.
private actor ScriptedOpponent: MoveProvider {
    private var moves: [String]
    private var gate: CheckedContinuation<Void, Never>?
    private let isGated: Bool
    init(_ moves: [String], gated: Bool = false) { self.moves = moves; isGated = gated }

    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        if isGated { await withCheckedContinuation { gate = $0 } }
        guard !moves.isEmpty else { throw EngineError.notAvailable("Maia") }
        return ChessMove(uci: moves.removeFirst())!
    }

    func release() { gate?.resume(); gate = nil }
    var isWaiting: Bool { gate != nil }
}

@MainActor private func eventually(_ what: String = "", _ condition: () async -> Bool) async {
    for _ in 0..<400 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Zeit abgelaufen: \(what)")
}

@MainActor private func session(_ opponent: any MoveProvider, side: Side = .white, moves: [String] = [], board: BoardHub? = nil,
                                onChange: @escaping @MainActor (GameRecord) -> Void = { _ in }) throws -> GameSession {
    let record = GameRecord(opponent: .maia(.small, elo: 1500), playerSide: side, moves: moves.map { ChessMove(uci: $0)! })
    return try GameSession(record: record, opponent: opponent, board: board, minimumThinkTime: .zero, onChange: onChange)
}

@MainActor @Suite struct GameSessionTests {
    @Test func opponentAnswersAndRecordIsSaved() async throws {
        var saved: GameRecord?
        let session = try session(ScriptedOpponent(["e7e5"])) { saved = $0 }
        session.start()
        #expect(session.play(ChessMove(uci: "e2e4")!))
        #expect(session.phase == .opponentThinking)
        #expect(!session.play(ChessMove(uci: "d2d4")!))
        await eventually { session.phase == .playerToMove }
        #expect(session.game.uciMoves == ["e2e4", "e7e5"])
        #expect(saved?.moves.count == 2)
    }

    @Test func engineOpensWhenPlayerIsBlack() async throws {
        let session = try session(ScriptedOpponent(["d2d4"]), side: .black)
        session.start()
        await eventually { session.game.uciMoves == ["d2d4"] }
        #expect(!session.canTakeBack)
    }

    @Test func takeBackWhileThinkingDropsLateAnswer() async throws {
        let opponent = ScriptedOpponent(["e7e5"], gated: true)
        let session = try session(opponent)
        session.start()
        session.play(ChessMove(uci: "e2e4")!)
        await eventually { await opponent.isWaiting }
        session.takeBack()
        #expect(session.phase == .playerToMove)
        await opponent.release()
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.game.moves.isEmpty)
    }

    @Test func takeBackRemovesBothPlies() throws {
        let session = try session(ScriptedOpponent([]), moves: ["e2e4", "e7e5", "g1f3", "b8c6"])
        session.start()
        session.takeBack()
        #expect(session.game.uciMoves == ["e2e4", "e7e5"])
        #expect(session.phase == .playerToMove)
    }

    @Test func failureCanBeRetried() async throws {
        let session = try session(ScriptedOpponent([]))
        session.start()
        session.play(ChessMove(uci: "e2e4")!)
        await eventually { session.phase == .opponentFailed("Maia ist nicht geladen.") }
        session.retryOpponent()
        #expect(session.phase == .opponentThinking)
    }

    @Test func resignEndsGame() throws {
        let session = try session(ScriptedOpponent([]))
        session.start()
        session.resign()
        #expect(session.phase == .over(.win(.black, .resignation)))
        #expect(session.record.isFinished)
    }

    @Test func fullRoundOnTheBoard() async throws {
        let board = SimulatedBoard()
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        let session = try session(ScriptedOpponent(["e7e5"]), board: hub)
        session.start()
        try await Task.sleep(for: .milliseconds(400))

        board.move(from: Square("e2")!, to: Square("e4")!)
        await eventually("Gegnerzug") { session.game.uciMoves == ["e2e4", "e7e5"] }
        #expect(hub.status == .executeOpponentMove(ChessMove(uci: "e7e5")!))
        #expect(hub.litSquares == [Square("e7")!, Square("e5")!])
        await eventually("LEDs an") { board.leds.squares == [Square("e7")!, Square("e5")!] }

        board.move(from: Square("e7")!, to: Square("e5")!)
        await eventually("LEDs aus") { board.leds.squares.isEmpty && hub.status == .inSync }
        #expect(session.phase == .playerToMove)
        session.pause()
    }
}

@Suite struct GameArchiveTests {
    @Test func storesAndRestores() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = GameArchive(directory: folder)
        let old = GameRecord(startedAt: Date(timeIntervalSince1970: 1000), opponent: .stockfish(elo: nil), playerSide: .black, outcome: .win(.white, .resignation))
        let new = GameRecord(startedAt: Date(timeIntervalSince1970: 2000), opponent: .maia(.large, elo: 1100), playerSide: .white, moves: [ChessMove(uci: "e2e4")!])
        try await archive.save(old)
        try await archive.save(new)
        try Data("kaputt".utf8).write(to: folder.appendingPathComponent("x.json"))
        #expect(await archive.all() == [new, old])
        #expect(try old.game().outcome == .win(.white, .resignation))
        try await archive.delete(new.id)
        #expect(await archive.all() == [old])
    }

    @Test func pgnNamesPlayers() throws {
        let record = GameRecord(startedAt: Date(timeIntervalSince1970: 0), opponent: .maia(.small, elo: 1500), playerSide: .black, moves: [ChessMove(uci: "e2e4")!])
        let pgn = try record.pgn(playerName: "Ich")
        #expect(pgn.contains("[White \"Maia 1500\"]"))
        #expect(pgn.contains("[Black \"Ich\"]"))
        #expect(pgn.contains("[Date \"1970.01.01\"]"))
    }
}

@MainActor @Suite struct BoardHubTests {
    /// König und Turm gleichzeitig in der Luft, auch länger als die Ruhezeit.
    @Test(arguments: [true, false], [true, false])
    func castlingWithBothPiecesLifted(isAllowed: Bool, kingFirst: Bool) async throws {
        let fen = isAllowed ? "4k3/8/8/8/8/8/8/4K2R w K - 0 1" : "4k3/8/8/8/1b6/8/8/4K2R w K - 0 1"
        let game = try #require(ChessGame(fen: fen))
        let board = SimulatedBoard(placement: game.placement)
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        var played: [ChessMove] = []
        hub.attach(game, playerSide: .white) { played.append($0) }
        try await Task.sleep(for: .milliseconds(300))
        let king = try #require(board.lift(Square("e1")!)), rook = try #require(board.lift(Square("h1")!))
        try await Task.sleep(for: .seconds(2))
        if kingFirst { board.place(king, on: Square("g1")!) } else { board.place(rook, on: Square("f1")!) }
        try await Task.sleep(for: .seconds(2))
        if kingFirst { board.place(rook, on: Square("f1")!) } else { board.place(king, on: Square("g1")!) }
        if isAllowed {
            await eventually("Rochade") { played == [ChessMove(uci: "e1g1")!] }
        } else {
            await eventually("Hinweis") { BoardGuide.text(for: hub.status, game: game)?.hasPrefix("Im Schach") == true }
            #expect(played.isEmpty)
        }
    }

    @Test func pieceSetUpTheOtherWayRoundIsShownUpright() async throws {
        let board = SimulatedBoard(placement: Placement.start.rotated)
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        #expect(hub.livePlacement == .start)

        var played: [ChessMove] = []
        hub.attach(ChessGame(), playerSide: .white) { played.append($0) }
        // e2 der Partie liegt auf dem Feld, das am Brett d7 heißt.
        board.move(from: Square("d7")!, to: Square("d5")!)
        await eventually("Zug") { played == [ChessMove(uci: "e2e4")!] }
        hub.update(try ChessGame(moves: [ChessMove(uci: "e2e4")!, ChessMove(uci: "e7e5")!]), playerSide: .white)
        await eventually("LEDs") { board.leds.squares == [Square("d2")!, Square("d4")!] }
        #expect(hub.litSquares == [Square("e7")!, Square("e5")!])
        hub.detach()
        #expect(hub.livePlacement == (try ChessGame(moves: [ChessMove(uci: "e2e4")!]).placement))
    }

    @Test func wrongSetupIsNoticedWhenGameStarts() async throws {
        let board = SimulatedBoard(placement: .empty)
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.placement != nil }
        hub.attach(ChessGame(), playerSide: .white) { _ in }
        await eventually("Abweichung") { if case .mismatch(let squares) = hub.status { squares.count == 32 } else { false } }
        hub.detach()
        #expect(hub.status == .inSync)
    }
}
