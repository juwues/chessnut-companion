import ChessDomain
import Testing
@testable import PlaySession

struct PieceTrackerTests {
    /// Zwei Bauern sind geschlagen.
    private static let moves = ["e2e4", "d7d5", "e4d5", "d8d5", "b1c3"].map { ChessMove(uci: $0)! }

    /// Dieselben Figuren gehen zurück auf ihre Plätze, nur die geschlagenen kommen neu dazu.
    @Test func piecesReturnHomeForTheNextGame() throws {
        let start = ChessGame(), game = try ChessGame(moves: Self.moves)
        var tracker = PieceTracker(start.placement)
        let home = Dictionary(uniqueKeysWithValues: tracker.tokens.map { ($0.id, $0) })
        tracker.update(to: game.placement, keepsPieces: true)
        tracker.update(to: start.placement, keepsPieces: true)
        #expect(tracker.tokens.count == 32)
        #expect(tracker.tokens.count { home[$0.id] != nil } == 30)
        #expect(tracker.tokens.allSatisfy { start.placement[$0.square] == $0.piece })
    }

    @Test func aDifferentPositionIsReplacedOtherwise() throws {
        let start = ChessGame(), game = try ChessGame(moves: Self.moves)
        var tracker = PieceTracker(start.placement)
        let first = Set(tracker.tokens.map(\.id))
        tracker.update(to: game.placement)
        #expect(tracker.tokens.contains { !first.contains($0.id) })
        #expect(tracker.tokens.allSatisfy { game.placement[$0.square] == $0.piece })
    }
}
