import ChessDomain
import Foundation
import Testing
@testable import PlaySession

/// Das Brett auf dem Tisch in der Partie (P13): Was man antippt, ist gemeint.
struct TableGeometryTests {
    private func center(_ square: Square, _ bottom: Side) -> CGPoint {
        bottom == .white ? CGPoint(x: Double(square.file) + 0.5, y: 7.5 - Double(square.rank)) : CGPoint(x: 7.5 - Double(square.file), y: Double(square.rank) + 0.5)
    }

    /// Stelle auf dem flachen Brett, über der auf dem Bildschirm der Punkt `height` Felder über der Mitte des Felds liegt.
    private func above(_ square: Square, _ height: Double, _ bottom: Side) -> CGPoint {
        let middle = center(square, bottom), up = height / TableGeometry.flatness
        return CGPoint(x: middle.x - up * sin(TableGeometry.turn), y: middle.y - up * cos(TableGeometry.turn))
    }

    @Test func theBoardLiesAroundItsMiddle() {
        let middle = TableGeometry.place(of: CGPoint(x: 4, y: 4))
        #expect(middle == .zero)
        let left = TableGeometry.place(of: Square("a1")!, bottom: .white), right = TableGeometry.place(of: Square("h8")!, bottom: .white)
        #expect(abs(left.x + right.x) < 1e-9 && abs(left.y + right.y) < 1e-9)
        // Weiß sitzt vorn, mit Schwarz unten ist es umgekehrt.
        #expect(TableGeometry.place(of: Square("e1")!, bottom: .white).y > TableGeometry.place(of: Square("e8")!, bottom: .white).y)
        #expect(TableGeometry.place(of: Square("e1")!, bottom: .black) == TableGeometry.place(of: Square("d8")!, bottom: .white))
    }

    /// Die Mitte jedes Felds trifft das Feld, auch wenn überall die höchsten Figuren stehen.
    @Test(arguments: Side.allCases) func theMiddleOfASquareAlwaysCounts(bottom: Side) {
        let kings = Placement(fen: Array(repeating: "KKKKKKKK", count: 8).joined(separator: "/"))!
        for square in Square.allCases {
            #expect(TableGeometry.square(at: center(square, bottom), bottom: bottom, placement: kings, pieces: Set(Square.allCases)) == square)
        }
    }

    @Test(arguments: Side.allCases) func theHeadBelongsToThePiece(bottom: Side) {
        let king = Square("e1")!, head = above(king, 1.3, bottom)
        #expect(TableGeometry.square(at: head, bottom: bottom, placement: .start, pieces: [king]) == king)
        // Bewirkt der König gerade nichts, zählt das Feld dahinter.
        #expect(TableGeometry.square(at: head, bottom: bottom, placement: .start, pieces: []) != king)
    }

    /// Auf der hintersten Reihe ragt die Figur über das Brett hinaus.
    @Test func aHeadBeyondTheEdge() {
        let king = Square("e8")!, head = above(king, 1.3, .white)
        #expect(head.y < 0)
        #expect(TableGeometry.square(at: head, bottom: .white, placement: .start, pieces: [king]) == king)
        #expect(TableGeometry.square(at: head, bottom: .white, placement: .start, pieces: []) == nil)
    }

    @Test func thePieceInFrontWins() {
        let placement = Placement(fen: "8/8/8/8/8/3Q4/3Q4/8")!, front = Square("d2")!
        let touch = above(front, 0.6, .white)
        #expect(TableGeometry.square(at: touch, bottom: .white, placement: placement, pieces: [front, Square("d3")!]) == front)
    }

    /// Der geschlagene König braucht Platz zum Liegen.
    @Test func theKingFallsWhereThereIsRoom() throws {
        func fallsRight(_ fen: String, bottom: Side = .white) throws -> Bool {
            TableGeometry.fallsRight(Square("e8")!, bottom: bottom, placement: try #require(Placement(fen: fen)))
        }
        #expect(try fallsRight("3rk3/8/8/8/8/8/8/4K3 b - - 0 1"))
        #expect(try !fallsRight("4kr2/8/8/8/8/8/8/4K3 b - - 0 1"))
        #expect(try fallsRight("4kr2/8/8/8/8/8/8/4K3 b - - 0 1", bottom: .black), "Von der anderen Seite gesehen liegt der Turm links")
        #expect(try fallsRight("4k3/8/8/8/8/8/8/4K3 b - - 0 1"))
    }
}
