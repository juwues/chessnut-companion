import BoardLink
import ChessDomain
import EngineKit
import Foundation
import LichessKit
import Testing
@testable import PlaySession

/// Antwortet erst mit e5, wenn der Test es sagt, auch auf eine schon abgebrochene Anfrage.
private actor PatientOpponent: MoveProvider {
    private(set) var asked = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        asked += 1
        await withCheckedContinuation { waiting.append($0) }
        return ChessMove(uci: "e7e5")!
    }

    func answer() {
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private func placement(_ moves: String) throws -> Placement {
    try ChessGame(moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! }).placement
}

/// P12: das Brett mitten in der Partie verbinden und trennen.
@MainActor @Suite struct BoardSwitchTests {
    private let board: SimulatedBoard
    private let hub: BoardHub

    init() {
        board = SimulatedBoard()
        hub = BoardHub(connection: board)
    }

    private func start(_ moves: String, computer: Bool = true, opponent: PatientOpponent = PatientOpponent(), control: TimeControl? = nil) throws -> GameSession {
        let record = GameRecord(opponent: computer ? .maia(.small, elo: 1500) : nil, playerSide: .white,
                                moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! }, timeControl: control)
        let session = try GameSession(record: record, opponent: opponent, board: hub, thinkTime: .none)
        session.start()
        return session
    }

    private func play(_ session: GameSession, _ move: String) -> Bool { session.play(ChessMove(uci: move)!) }
    private func move(_ move: String) {
        let move = ChessMove(uci: move)!
        board.move(from: move.from, to: move.to)
    }

    private func connect() async {
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
    }

    private func disconnect() async {
        hub.disconnect()
        await eventually("getrennt") { hub.state == .disconnected }
    }

    @Test(arguments: [true, false])
    func gameWaitsUntilTheBoardIsSetUp(againstComputer: Bool) async throws {
        let session = try start("e2e4 e7e5", computer: againstComputer, control: TimeControl(minutes: 5))
        #expect(session.phase == .playerToMove && session.clock.running == .white)
        await connect()
        #expect(session.phase == .settingUp && hub.isSettingUp)
        #expect(session.clock.running == nil)
        await eventually("falsche Felder leuchten") { hub.litSquares.count == 4 }
        move("e2e4")
        try await Task.sleep(for: .milliseconds(400))
        #expect(session.phase == .settingUp)
        move("e7e5")
        await eventually("es geht weiter") { session.phase == .playerToMove }
        #expect(!hub.isSettingUp && session.clock.running == .white)
        move("g1f3")
        await eventually("Zug vom Brett") { session.game.uciMoves == ["e2e4", "e7e5", "g1f3"] }
        session.pause()
    }

    @Test func matchingBoardJoinsWithoutInterruption() async throws {
        for shown in [try placement("e2e4 e7e5"), try placement("e2e4 e7e5").rotated] {
            board.set(shown)
            let session = try start("e2e4 e7e5")
            await connect()
            try await Task.sleep(for: .milliseconds(400))
            #expect(session.phase == .playerToMove && !hub.isSettingUp)
            session.pause()
            await disconnect()
        }
    }

    /// Die Engine rechnet beim Verbinden gerade. Ihr Zug darf die Stellung nicht ändern, die man aufbaut.
    @Test func computerWaitsToo() async throws {
        let opponent = PatientOpponent(), session = try start("e2e4", opponent: opponent)
        #expect(session.phase == .opponentThinking)
        while await opponent.asked < 1 { await Task.yield() }
        await connect()
        #expect(session.phase == .settingUp)
        await opponent.answer()
        try await Task.sleep(for: .milliseconds(100))
        #expect(session.phase == .settingUp && session.game.moves.count == 1)
        move("e2e4")
        await eventually("Engine rechnet wieder") { session.phase == .opponentThinking }
        while await opponent.asked < 2 { await Task.yield() }
        await opponent.answer()
        await eventually("Antwort") { session.game.uciMoves == ["e2e4", "e7e5"] }
        #expect(hub.status == .executeOpponentMove(ChessMove(uci: "e7e5")!))
        session.pause()
    }

    /// Das Brett steht zufällig einen legalen Zug weiter. Das ist kein Zug, sondern noch nicht aufgebaut.
    @Test func setupIsNeverTakenForAMove() async throws {
        let session = try start("e2e4 e7e5")
        await connect()
        board.set(try placement("e2e4 e7e5"))
        await eventually("steht") { session.phase == .playerToMove }
        await disconnect()
        move("g1f3")
        await connect()
        #expect(session.phase == .settingUp)
        await eventually("Abweichung") { hub.litSquares == [Square("g1")!, Square("f3")!] }
        #expect(session.game.moves.count == 2)
        move("f3g1")
        await eventually("steht wieder") { session.phase == .playerToMove }
        move("g1f3")
        await eventually("jetzt zählt er") { session.game.moves.count == 3 }
        session.pause()
    }

    /// Gleich leuchten alle falschen Felder und nicht erst nur der letzte Zug, auch während man eine Figur versetzt.
    @Test func allWrongSquaresLightUpSteadily() async throws {
        let session = try start("e2e4 e7e5 g1f3")
        await connect()
        await eventually("etwas leuchtet") { !board.leds.squares.isEmpty }
        move("e2e4")
        let all = Set(["e2", "e4", "e7", "e5", "g1", "f3"].map { Square($0)! }), rest = all.subtracting([Square("e2")!, Square("e4")!])
        // Auf einem ausgelasteten Rechner dauert das länger als die Ruhezeit.
        await eventually("der Rest leuchtet") { board.leds.squares == rest }
        try await Task.sleep(for: .milliseconds(500))
        #expect(board.ledPatterns.map(\.squares).filter { !$0.isEmpty } == [all, rest])
        session.pause()
    }

    @Test(arguments: [true, false])
    func disconnectingContinuesOnScreen(whileSettingUp: Bool) async throws {
        if !whileSettingUp { board.set(try placement("e2e4 e7e5")) }
        let session = try start("e2e4 e7e5", computer: false)
        await connect()
        #expect((session.phase == .settingUp) == whileSettingUp)
        await disconnect()
        #expect(session.phase == .playerToMove && !hub.isSettingUp && hub.litSquares.isEmpty)
        #expect(play(session, "g1f3") && play(session, "b8c6"))
        // Züge auf dem getrennten Brett zählen nicht.
        move("f1c4")
        await connect()
        #expect(session.phase == .settingUp && session.game.moves.count == 4)
        board.set(try placement("e2e4 e7e5 g1f3 b8c6"))
        await eventually("wieder am Brett") { session.phase == .playerToMove }
        session.pause()
    }

    // MARK: - Verbindungsabbruch

    @Test func lostBoardStaysKnownUntilDisconnected() async {
        #expect(hub.boardName == nil)
        #expect(!hub.isReconnecting)
        await connect()
        #expect(hub.boardName == "Chessnut Simulator")
        #expect(!hub.isReconnecting)
        board.loseConnection()
        await eventually("weg") { hub.isReconnecting }
        #expect(hub.boardName == "Chessnut Simulator")
        #expect(!hub.state.isConnected)
        await connect()
        #expect(!hub.isReconnecting)
        board.loseConnection()
        await eventually("wieder weg") { hub.isReconnecting }
        hub.disconnect()
        await eventually("nicht länger warten") { hub.boardName == nil }
        #expect(!hub.isReconnecting)
    }

    /// Eine Suche ist kein Abbruch: Ohne Brett, ohne Bluetooth und beim ersten Verbinden steht weiter nur der Weg zum Verbinden da.
    @Test(arguments: [BoardConnectionState.disconnected, .bluetoothOff, .unauthorized, .scanning, .connecting(name: "Go")])
    func otherStatesNameNoBoard(_ state: BoardConnectionState) async {
        await connect()
        board.report(state)
        await eventually("gemeldet") { hub.state == state }
        #expect(hub.boardName == nil)
        #expect(!hub.isReconnecting)
    }

    @Test func shortOutageKeepsTheGameGoing() async throws {
        board.set(try placement("e2e4 e7e5"))
        let session = try start("e2e4 e7e5")
        await connect()
        try await Task.sleep(for: .milliseconds(400))
        board.loseConnection()
        await eventually("weg") { !hub.state.isConnected }
        #expect(session.phase == .playerToMove)
        move("g1f3")
        await connect()
        await eventually("Zug aus der Lücke") { session.game.uciMoves.last == "g1f3" }
        #expect(!hub.isSettingUp)
        session.pause()
    }

    @Test func playingOnDuringAnOutageMeansSettingUp() async throws {
        board.set(try placement("e2e4 e7e5"))
        let session = try start("e2e4 e7e5", computer: false)
        await connect()
        board.loseConnection()
        await eventually("weg") { !hub.state.isConnected }
        for uci in ["g1f3", "b8c6", "f1c4"] { #expect(play(session, uci)) }
        await connect()
        #expect(session.phase == .settingUp)
        // Noch ein Abbruch: Es bleibt beim Aufbauen, auch wenn nur noch wenig fehlt.
        board.loseConnection()
        await eventually("wieder weg") { !hub.state.isConnected }
        #expect(session.phase == .settingUp)
        board.set(try placement("e2e4 e7e5 g1f3 b8c6"))
        await connect()
        #expect(session.phase == .settingUp)
        move("f1c4")
        await eventually("steht") { session.phase == .playerToMove }
        session.pause()
    }

    // MARK: - Nichts aufzubauen

    @Test func newAndFinishedGamesNeedNoSetup() async throws {
        board.set(.empty)
        let new = try start("")
        await connect()
        #expect(new.phase == .playerToMove && !hub.isSettingUp)
        new.pause()
        await disconnect()
        let finished = try start("e2e4 e7e5")
        finished.resign()
        await connect()
        #expect(!hub.isSettingUp && finished.phase == .over(.win(.black, .resignation)))
        finished.pause()
    }

    @Test func resigningEndsTheSetup() async throws {
        let session = try start("e2e4 e7e5")
        await connect()
        #expect(hub.isSettingUp)
        session.resign()
        #expect(!hub.isSettingUp && session.phase == .over(.win(.black, .resignation)))
        session.pause()
    }

    // MARK: - Online

    /// Lichess wartet nicht: Die Uhr läuft weiter, und auf dem Bildschirm lässt sich ziehen, bis das Brett steht.
    @Test func onlineGameGoesOnWhileSettingUp() async throws {
        let server = FakeLichess(), stream = "/api/board/game/stream/g1"
        server.greet(stream, FakeLichess.full("e2e4 e7e5"))
        let record = GameRecord(online: OnlineGame(id: "g1", opponentName: "Anna"), playerSide: .white)
        let online = OnlinePlay(game: record.online!, side: .white, client: server.client, retryDelay: .milliseconds(10))
        let session = try GameSession(record: record, opponent: PatientOpponent(), board: hub, remote: online)
        session.start()
        await eventually("dran") { session.phase == .playerToMove }
        await connect()
        #expect(hub.isSettingUp && session.phase == .playerToMove && session.clock.running == .white)
        #expect(play(session, "g1f3"))
        server.push(stream, FakeLichess.state("e2e4 e7e5 g1f3 b8c6"))
        await eventually("Antwort") { session.game.moves.count == 4 }
        #expect(hub.isSettingUp)
        board.set(try placement("e2e4 e7e5 g1f3 b8c6"))
        await eventually("steht") { !hub.isSettingUp }
        move("f1c4")
        await eventually("Zug vom Brett") { server.requests.contains("POST /api/board/game/g1/move/f1c4") }
        await disconnect()
        #expect(session.phase == .opponentThinking && !hub.isSettingUp)
        session.pause()
    }
}
