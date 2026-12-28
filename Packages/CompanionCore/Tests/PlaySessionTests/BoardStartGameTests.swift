import BoardLink
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct Computer: MoveProvider {
    var reply = "e7e5"
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { ChessMove(uci: reply)! }
}

/// P16: neue Partie mit den Figuren, die schon auf dem Brett stehen.
@MainActor @Suite struct BoardStartGameTests {
    private let maia = OpponentConfig.maia(.small, elo: 1200)
    private let position = Placement(fen: "r4rk1/pp3ppp/2p5/3pP3/3P4/2N5/PP3PPP/R4RK1")!

    private func connect(_ placement: Placement) async -> (SimulatedBoard, BoardHub) {
        let board = SimulatedBoard(placement: placement), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        return (board, hub)
    }

    private func eventually(_ what: String, _ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Zeit abgelaufen: \(what)")
    }

    @Test func asksOnlyIfTheBoardShowsSomethingOfItsOwn() throws {
        func offers(_ placement: String, _ records: [GameRecord] = []) throws -> Bool { try records.offersStart(from: #require(Placement(fen: placement))) }
        #expect([GameRecord]().offersStart(from: position))
        #expect(![GameRecord]().offersStart(from: .start))
        // Dame Vorgabe
        #expect(try offers("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNB1KBNR"))
        #expect(try offers("P3k3/8/8/8/8/8/3q4/4K3"))
        #expect(try !offers("8/8/8/8/8/8/8/8"))
        #expect(try !offers("rnbqkbnr/pppppppp/8/8/8/8/8/8"))
        #expect(try !offers("R5k1/5ppp/8/8/8/8/8/6K1"))
    }

    @Test func remainsOfTheLastGameAreNoPosition() throws {
        let moves = ["e2e4", "e7e5", "g1f3", "b8c6"].compactMap { ChessMove(uci: $0) }
        let records = [GameRecord(opponent: maia, playerSide: .white, moves: moves, outcome: .win(.black, .resignation))]
        var game = try records[0].game()
        #expect(!records.offersStart(from: game.placement))
        game.undo(2)
        #expect(!records.offersStart(from: game.placement))
        game.undo()
        #expect(records.offersStart(from: game.placement))
    }

    @Test func startsWithoutSettingUpAndTakesMovesFromTheBoard() async throws {
        let (board, hub) = await connect(position)
        let start = try #require(hub.livePlacement?.startableGames().first)
        let session = try GameSession(record: GameRecord(fromBoard: start, opponent: maia, playerSide: .white), opponent: Computer(reply: "f7f6"), board: hub)
        session.start()
        #expect(session.phase == .playerToMove && !hub.isSettingUp)
        try await Task.sleep(for: .milliseconds(400))
        board.move(from: Square("c3")!, to: Square("e2")!)
        await eventually("Zug und Antwort") { session.game.uciMoves == ["c3e2", "f7f6"] }
    }

    @Test func computerBeginsIfItIsToMove() async throws {
        let (_, hub) = await connect(position)
        let start = try #require(position.startableGames().last)
        let session = try GameSession(record: GameRecord(fromBoard: start, opponent: maia, playerSide: .white), opponent: Computer(reply: "f7f6"), board: hub)
        session.start()
        await eventually("Zug des Computers") { session.game.uciMoves == ["f7f6"] && hub.litSquares == [Square("f7")!, Square("f6")!] }
    }

    @Test func turnedBoardIsRecognizedByItsPawns() async throws {
        let (board, hub) = await connect(position.rotated)
        #expect(hub.isRotated && hub.livePlacement == position)
        let start = try #require(hub.livePlacement?.startableGames().first)
        let session = try GameSession(record: GameRecord(fromBoard: start, opponent: maia, playerSide: .white), opponent: Computer(reply: "f7f6"), board: hub)
        session.start()
        #expect(!hub.isSettingUp)
        try await Task.sleep(for: .milliseconds(400))
        board.move(from: Square("c3")!.rotated, to: Square("e2")!.rotated)
        await eventually("Zug am gedrehten Brett") { session.game.uciMoves.first == "c3e2" && hub.isRotated }
    }

    /// Was der Nutzer sagt, gilt, bis Bauern oder Grundstellung es klar widerlegen.
    @Test func turningByHandHolds() async throws {
        let endgame = try #require(Placement(fen: "4k3/8/5pp1/2p2P2/2P3P1/8/8/4K2R"))
        let (board, hub) = await connect(endgame)
        #expect(!hub.isRotated)
        hub.turn()
        #expect(hub.livePlacement == endgame.rotated)
        board.lift(Square("h1")!)
        await eventually("Figur abgehoben") { hub.placement?[Square("h1")!] == nil }
        #expect(hub.isRotated)
        board.set(.start)
        await eventually("Grundstellung") { !hub.isRotated }
        board.set(position.rotated)
        await eventually("andersherum aufgebaut") { hub.isRotated }
        #expect(hub.livePlacement == position)
    }

    @Test func recordKnowsWhereItsStartCameFrom() throws {
        let start = try #require(position.startableGames().last)
        let names = PlayerNames(white: "Anna", black: "Ben")
        var record = GameRecord(fromBoard: start, opponent: nil, playerSide: .black, names: names, timeControl: TimeControl(minutes: 5))
        #expect(record.startsFromPosition && record.isFromBoard && record.continuedFrom == nil)
        #expect(record.startFEN == start.fen)
        record.moves = [ChessMove(uci: "f7f6")!]
        let decoded = try JSONDecoder().decode(GameRecord.self, from: JSONEncoder().encode(record))
        #expect(decoded == record)

        let again = GameRecord(repeating: record)
        #expect(again.id != record.id && again.moves.isEmpty && again.startFEN == record.startFEN && again.isFromBoard)
        #expect(again.playerSide == .black && again.names == names && again.clock?.control == TimeControl(minutes: 5))
    }

    /// Wer die Figuren in der Grundstellung stehen lässt, spielt eine ganz normale Partie.
    @Test func startPositionIsAnOrdinaryGame() throws {
        let start = try #require(Placement.start.startableGames().first)
        let record = GameRecord(fromBoard: start, opponent: maia, playerSide: .white)
        #expect(!record.startsFromPosition && !record.isFromBoard)
    }

    @Test func doesNotCountForAlternatingSides() throws {
        var record = GameRecord(fromBoard: try #require(position.startableGames().first), opponent: maia, playerSide: .white)
        record.moves = [ChessMove(uci: "c3e2")!]
        #expect([record].nextSideAgainstComputer == .white)
    }
}
