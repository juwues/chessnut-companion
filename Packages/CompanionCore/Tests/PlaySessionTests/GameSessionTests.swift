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
    return try GameSession(record: record, opponent: opponent, board: board, thinkTime: .none, onChange: { onChange($0.record) })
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
        #expect(!session.canTakeBack)
        session.takeBack()
        #expect(session.record.outcome == .win(.black, .resignation))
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

    /// Turm zuerst, und der König kommt erst, als der Computer schon geantwortet hat.
    @Test func lateCastlingReplacesTheRookMoveAndTheReply() async throws {
        let opening = ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "f8c5"]
        let board = SimulatedBoard(placement: try ChessGame(moves: opening.map { ChessMove(uci: $0)! }).placement)
        let hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        var saved: GameRecord?
        let session = try session(ScriptedOpponent(["g8f6", "d7d6"]), moves: opening, board: hub) { saved = $0 }
        session.start()
        try await Task.sleep(for: .milliseconds(400))

        board.move(from: Square("h1")!, to: Square("f1")!)
        await eventually("Turmzug und Antwort") { session.game.uciMoves == opening + ["h1f1", "g8f6"] }
        board.move(from: Square("e1")!, to: Square("g1")!)
        await eventually("Rochade und neue Antwort") { session.game.uciMoves == opening + ["e1g1", "d7d6"] }
        #expect(saved?.moves.count == 8)
        #expect(hub.status == .executeOpponentMove(ChessMove(uci: "d7d6")!))
        session.pause()
    }
}

@MainActor @Suite struct ResumeTests {
    private static let moves = ["e2e4", "e7e5", "g1f3"]

    private func connected(_ placement: Placement) async -> (board: SimulatedBoard, hub: BoardHub) {
        let board = SimulatedBoard(placement: placement), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        return (board, hub)
    }

    /// Schwarz ist am Zug, aber der Gegner wartet, bis die Figuren wieder stehen.
    @Test func waitsForThePositionOnTheBoard() async throws {
        let (board, hub) = await connected(.start)
        let session = try session(ScriptedOpponent(["b8c6"]), moves: Self.moves, board: hub)
        session.start()
        #expect(session.phase == .settingUp)
        #expect(!session.canTakeBack)
        await eventually("falsche Felder leuchten") { hub.litSquares.count == 6 }
        #expect(session.game.moves.count == 3)
        board.move(from: Square("e2")!, to: Square("e4")!)
        board.move(from: Square("e7")!, to: Square("e5")!)
        try await Task.sleep(for: .milliseconds(500))
        #expect(session.phase == .settingUp)
        board.move(from: Square("g1")!, to: Square("f3")!)
        await eventually("Gegner antwortet") { session.game.uciMoves.count == 4 }
        #expect(session.phase == .playerToMove)
        session.pause()
    }

    @Test func startsAtOnceWhenTheBoardIsRight() async throws {
        let placement = try ChessGame(moves: Self.moves.map { ChessMove(uci: $0)! }).placement
        for shown in [placement, placement.rotated] {
            let (_, hub) = await connected(shown)
            let session = try session(ScriptedOpponent(["b8c6"]), moves: Self.moves, board: hub)
            session.start()
            #expect(session.phase == .opponentThinking)
            session.pause()
        }
    }

    /// Wer nicht aufbauen will, trennt das Brett. Danach leuchtet dort nichts mehr.
    @Test func setupCanBeSkipped() async throws {
        let (board, hub) = await connected(.empty)
        let session = try session(ScriptedOpponent([]), moves: Self.moves + ["b8c6"], board: hub)
        session.start()
        #expect(!session.play(ChessMove(uci: "f1c4")!))
        await eventually("leuchtet") { !board.leds.squares.isEmpty }
        hub.disconnect()
        await eventually("weiter") { session.phase == .playerToMove }
        await eventually("dunkel") { board.leds == .off }
        #expect(hub.litSquares.isEmpty && !hub.isSettingUp)
        #expect(session.play(ChessMove(uci: "f1c4")!))
        session.pause()
    }

    @Test func withoutBoardOrMovesThereIsNothingToSetUp() async throws {
        let resumed = try session(ScriptedOpponent([]), moves: Self.moves + ["b8c6"])
        resumed.start()
        #expect(resumed.phase == .playerToMove)
        let (_, hub) = await connected(.empty)
        let new = try session(ScriptedOpponent([]), board: hub)
        new.start()
        #expect(new.phase == .playerToMove)
        new.pause()
    }

    @Test func instructions() throws {
        let game = try ChessGame(moves: Self.moves.map { ChessMove(uci: $0)! })
        #expect(BoardGuide.setupText(for: .inSync, on: .empty, game: game) == "Stell das Brett auf, noch 32 Felder")
        #expect(BoardGuide.setupText(for: .inSync, on: .start, game: game) == "Stell das Brett auf, noch 6 Felder")
        #expect(BoardGuide.setupText(for: .inSync, on: nil, game: game) == "Stell die gezeigte Stellung auf")
        var almost = game.placement
        almost[Square("e4")!] = nil
        almost[Square("e2")!] = Piece(.white, .pawn)
        #expect(BoardGuide.setupText(for: .mismatch([Square("e4")!, Square("e2")!]), on: almost, game: game)
            == "Auf e4 gehört der weiße Bauer, dazu 1 weiteres Feld")
    }
}

@Suite struct GameListTests {
    private func record(_ day: Double, moves: Int = 1, finished: Bool = false, lastMove: Double? = nil) -> GameRecord {
        var record = GameRecord(startedAt: Date(timeIntervalSince1970: day * 86_400), opponent: .stockfish(elo: nil), playerSide: .white,
                                moves: Array(repeating: ChessMove(uci: "e2e4")!, count: moves), outcome: finished ? .draw(.agreement) : nil)
        record.lastMoveAt = lastMove.map { Date(timeIntervalSince1970: $0 * 86_400) }
        return record
    }

    @Test func interruptedGamesStayInTheList() {
        let old = record(1), finished = record(2, finished: true), latest = record(3), untouched = record(4, moves: 0)
        #expect([old, untouched, latest, finished].played == [latest, finished, old])
        #expect([old, untouched, latest, finished].current == latest)
    }

    /// Nach einer beendeten Partie drängt sich eine ältere unterbrochene nicht mehr auf.
    @Test func onlyTheLatestGameIsCurrent() {
        #expect([record(1), record(2, finished: true)].current == nil)
        #expect([GameRecord]().current == nil)
    }

    @Test func resumedGameMovesToTheTop() {
        let resumed = record(1, lastMove: 5), other = record(3)
        #expect([other, resumed].played == [resumed, other])
        #expect([other, resumed].current == resumed)
    }

    @Test func readsGamesFromOlderVersions() throws {
        let json = try JSONEncoder().encode(record(1))
        #expect(!String(decoding: json, as: UTF8.self).contains("lastMoveAt"))
        #expect(try JSONDecoder().decode(GameRecord.self, from: json).lastPlayedAt == record(1).startedAt)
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
        #expect(await archive.load().games == [new, old])
        #expect(await archive.load().unreadable.map(\.file.lastPathComponent) == ["x.json"])
        #expect(try old.game().outcome == .win(.white, .resignation))
        try await archive.delete(new.id)
        #expect(await archive.load().games == [old])
        // Schon weg ist kein Fehler.
        try await archive.delete(new.id)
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
            await eventually("Hinweis") { BoardGuide.text(for: hub.status, game: game)?.contains("Im Schach darfst du nicht rochieren") == true }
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
