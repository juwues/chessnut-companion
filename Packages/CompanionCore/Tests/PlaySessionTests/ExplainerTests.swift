import BoardLink
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct QuickOpponent: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { ChessMove(uci: "e2e4")! }
}

/// P22: was beim ersten Mal eine Karte erklärt.
@MainActor @Suite struct ExplainerTests {
    private let board = SimulatedBoard()
    private let hub: BoardHub

    init() { hub = BoardHub(connection: board) }

    private func session(_ moves: String = "", side: Side = .white, computer: Bool = true, control: TimeControl? = nil, remote: (any RemotePlay)? = nil) throws -> GameSession {
        let moves = moves.split(separator: " ").map { ChessMove(uci: String($0))! }
        let record = GameRecord(opponent: computer ? .maia(.small, elo: 1500) : nil, playerSide: side, moves: moves, timeControl: control)
        let session = try GameSession(record: record, opponent: QuickOpponent(), board: hub, remote: remote, thinkTime: .none)
        session.start()
        return session
    }

    private func connect() async {
        hub.connect()
        await eventually("verbunden") { hub.state.isConnected && hub.placement != nil }
    }

    @Test func nothingToExplainOnTheScreen() throws {
        #expect(try session().explainer(seen: []) == nil)
    }

    @Test func firstGameOnTheBoard() async throws {
        await connect()
        let session = try session()
        #expect(session.explainer(seen: []) == .board)
        #expect(session.explainer(seen: [.board]) == nil)
    }

    /// Zu zweit zieht jeder selbst. Die Uhr ist dort genauso neu.
    @Test func twoPeopleKnowHowToMove() async throws {
        await connect()
        #expect(try session(computer: false).explainer(seen: []) == nil)
        #expect(try session(computer: false, control: TimeControl(minutes: 5)).explainer(seen: []) == .clock)
    }

    @Test func firstGameWithATimeLimit() async throws {
        // Auf dem Bildschirm wird das Gerät nicht zur Schachuhr.
        #expect(try session(control: TimeControl(minutes: 5)).explainer(seen: []) == nil)
        await connect()
        let session = try session(control: TimeControl(minutes: 5))
        #expect(session.explainer(seen: [.board]) == .clock)
        #expect(session.explainer(seen: [.board, .clock]) == nil)
    }

    /// Zwei Karten hintereinander wären eine zweite Einführung. Die andere kommt mit der nächsten Partie.
    @Test func onlyOneCardPerGame() async throws {
        await connect()
        let first = try session(control: TimeControl(minutes: 5))
        #expect(first.explainer(seen: []) == .board)
        first.isExplaining = true
        first.isExplaining = false
        #expect(first.explainer(seen: [.board]) == nil)
        #expect(try session(control: TimeControl(minutes: 5)).explainer(seen: [.board]) == .clock)
    }

    /// Mitten im Spiel stört eine Karte nur. Wer das Brett dort erst verbindet, baut gerade auf und zieht nicht.
    @Test func neverInTheMiddleOfPlay() async throws {
        let session = try session("e2e4 e7e5", control: TimeControl(minutes: 5))
        #expect(session.explainer(seen: []) == nil)
        await connect()
        #expect(session.phase == .settingUp)
        #expect(session.explainer(seen: []) == .board)
    }

    @Test func neverAfterTheEnd() async throws {
        await connect()
        let session = try session("e2e4 e7e5")
        session.resign()
        #expect(session.explainer(seen: []) == nil)
    }

    /// Am anderen Gerät wartet jemand.
    @Test func neverAgainstSomeoneElsewhere() async throws {
        await connect()
        let game = NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: true, partnerName: "Anna")
        let play = try NearbyPlay(game, moves: [], ownName: "Julius", link: SimulatedNearbyLink.pair().0, heartbeat: .seconds(60))
        let session = try GameSession(record: GameRecord(nearby: game), opponent: QuickOpponent(), board: hub, remote: play) { _ in }
        #expect(session.explainer(seen: []) == nil)
    }

    /// Wer liest, verliert keine Zeit, auch wenn der Gegner inzwischen gezogen hat.
    @Test func readingCostsNoTime() async throws {
        let session = try session(side: .black, control: TimeControl(minutes: 5))
        session.isExplaining = true
        await eventually("Gegner hat gezogen") { session.phase == .playerToMove && session.game.moves.count == 1 }
        #expect(session.clock.running == nil)
        session.isExplaining = false
        #expect(session.clock.running == .black)
    }

    /// Wer am Brett schon zieht, spielt nicht hinter der Karte ohne Bedenkzeit weiter.
    @Test func ownMoveEndsReading() async throws {
        let session = try session(side: .black, control: TimeControl(minutes: 5))
        session.isExplaining = true
        await eventually("Gegner hat gezogen") { session.phase == .playerToMove && session.game.moves.count == 1 }
        #expect(session.isExplaining)
        let move = try #require(session.game.legalMoves.first)
        #expect(session.play(move))
        #expect(!session.isExplaining)
        #expect(session.clock.running == .white)
    }
}
