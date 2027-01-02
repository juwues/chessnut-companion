import BoardLink
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct SleepyOpponent: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        try await Task.sleep(for: .seconds(60))
        throw EngineError.noLegalMove
    }
}

/// P25: wann das quer liegende Gerät zur Schachuhr wird.
@MainActor @Suite struct LandscapeClockTests {
    private func session(_ moves: String = "", computer: Bool = true, control: TimeControl? = nil, board: BoardHub? = nil) throws -> GameSession {
        let moves = moves.split(separator: " ").map { ChessMove(uci: String($0))! }
        let record = GameRecord(opponent: computer ? .maia(.small, elo: 1500) : nil, playerSide: .white, moves: moves, timeControl: control)
        let session = try GameSession(record: record, opponent: SleepyOpponent(), board: board, thinkTime: .none)
        session.start()
        return session
    }

    /// Hier zieht man auf dem Brett der App, auch auf Zeit und zu zweit.
    @Test func neverOnTheScreen() throws {
        for computer in [true, false] {
            for control in [nil, TimeControl(minutes: 5)] {
                #expect(try !session(computer: computer, control: control).servesAsClock(isAtBoard: false))
            }
        }
    }

    @Test func atTheBoardOnlyWhereTimeMatters() throws {
        #expect(try !session().servesAsClock(isAtBoard: true))
        #expect(try session(control: TimeControl(minutes: 5)).showsClock(isAtBoard: true))
        #expect(try session(computer: false).showsClock(isAtBoard: true))
    }

    /// Am Ende zählt, wie es ausging und wie es weitergeht.
    @Test func notAfterTheEnd() throws {
        let session = try session(computer: false)
        session.resign(.white)
        #expect(!session.servesAsClock(isAtBoard: true))
    }

    /// Beim Aufbauen hilft nur das Brett. Der Weg zur Uhr heißt trotzdem schon so.
    @Test func makesRoomWhileSettingUp() async throws {
        let hub = BoardHub(connection: SimulatedBoard())
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
        let session = try session("e2e4 e7e5", control: TimeControl(minutes: 5), board: hub)
        #expect(session.phase == .settingUp)
        #expect(session.servesAsClock(isAtBoard: true))
        #expect(!session.showsClock(isAtBoard: true))
    }
}
