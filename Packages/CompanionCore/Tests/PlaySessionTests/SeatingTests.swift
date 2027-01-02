import ChessDomain
import Coach
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct SleepyComputer: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        try await Task.sleep(for: .seconds(60))
        throw EngineError.noLegalMove
    }
}

/// Die Dame auf g4 geht verloren, alles andere ist ausgeglichen.
private struct QueenAnalyzer: PositionAnalyzer {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let line = switch position.moves {
        case ["e2e4", "d7d5"]: EngineLine(score: .centipawns(60), pv: ["e4d5"], depth: 10)
        case ["e2e4", "d7d5", "d1g4"]: EngineLine(score: .centipawns(900), pv: ["c8g4", "f2f3"], depth: 10)
        default: EngineLine(score: .centipawns(0), pv: [], depth: 10)
        }
        return PositionEvaluation(lines: [line])
    }
}

/// P26: wohin sich das Brett dreht, wenn zwei an einem Bildschirm spielen.
@MainActor @Suite struct SeatingTests {
    private func session(_ moves: String = "", computer: Bool = false, side: Side = .white, analyzer: (any PositionAnalyzer)? = nil) throws -> GameSession {
        let moves = moves.split(separator: " ").map { ChessMove(uci: String($0))! }
        let record = GameRecord(opponent: computer ? .maia(.small, elo: 1500) : nil, playerSide: side, moves: moves)
        let session = try GameSession(record: record, opponent: SleepyComputer(), analyzer: analyzer, isLiveCoachOn: { _, _ in true }, thinkTime: .none)
        session.start()
        return session
    }

    @Test func onlyWhereTwoPeopleMoveOnOneScreen() throws {
        #expect(try session().sharesScreen(isAtBoard: false))
        #expect(try !session().sharesScreen(isAtBoard: true))
        #expect(try !session(computer: true).sharesScreen(isAtBoard: false))
    }

    /// Sonst drehte sich das Brett, während die neue Figur noch unterwegs ist.
    @Test func waitsForThePromotedPiece() throws {
        #expect(try session("e2e4").turnPause == .seconds(0.8))
        #expect(try session("a2a4 b7b5 a4b5 a7a6 b5a6 c8b7 a6b7 h7h6 b7a8q").turnPause > PieceExchange.landing)
    }

    /// Nach einer Übergabe zählt, wer jetzt spielt.
    @Test func followsAHandover() throws {
        let session = try session("e2e4 e7e5", computer: true)
        session.letHumanTakeOver()
        #expect(session.sharesScreen(isAtBoard: false))
    }

    /// Auch wenn das Gerät dem gehört, der Schwarz spielt.
    @Test(arguments: Side.allCases) func facesWhoeverMoves(owner: Side) throws {
        let session = try session(side: owner)
        #expect(session.sideToFace(from: owner) == .white)
        #expect(session.play(ChessMove(uci: "e2e4")!))
        #expect(session.sideToFace(from: .white) == .black)
        session.takeBack()
        #expect(session.sideToFace(from: .black) == .white)
    }

    @Test(arguments: Side.allCases) func restsAfterTheEnd(shown: Side) throws {
        let mate = try session("f2f3 e7e5 g2g4 d8h4"), resigned = try session("e2e4")
        resigned.resign(.white)
        #expect(mate.sideToFace(from: shown) == shown)
        #expect(resigned.sideToFace(from: shown) == shown)
    }

    /// Solange die Meldung zugeklappt ist, hält sie den anderen nicht auf.
    @Test func turnsBackToWhomJessExplains() async throws {
        let session = try session("e2e4 d7d5", analyzer: QueenAnalyzer())
        #expect(session.addressee == nil)
        #expect(session.play(ChessMove(uci: "d1g4")!))
        await eventually("Meldung") { session.talk != nil }
        #expect(session.addressee == .white)
        #expect(session.sideToFace(from: .white) == .black)
        session.openTalk()
        #expect(session.sideToFace(from: .black) == .white)
        session.closeTalk()
        #expect(session.sideToFace(from: .white) == .black)
    }
}
