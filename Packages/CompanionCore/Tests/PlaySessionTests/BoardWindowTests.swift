import ChessDomain
import Testing
@testable import PlaySession

@Suite struct BoardWindowTests {
    private func window(_ height: Double, _ squares: String..., bottom: Side = .white) -> BoardWindow {
        BoardWindow(side: 320, height: height, around: squares.compactMap { Square($0) }, bottom: bottom)
    }

    /// Reihen des Ausschnitts, von oben gezählt.
    private func shows(_ window: BoardWindow, _ height: Double, _ square: String, bottom: Side = .white) -> Bool {
        let rank = Square(square)!.rank, row = 40 * window.scale
        let top = Double(bottom == .white ? 7 - rank : rank) * row - window.top
        return top >= -0.01 && top + row <= height + 0.01
    }

    @Test func wholeBoardWhenThereIsRoom() {
        #expect(window(320, "e2", "e4") == window(500, "a8"))
        #expect(window(320, "e2", "e4").scale == 1 && window(320, "e2", "e4").top == 0)
    }

    @Test(arguments: [Side.white, .black], [["b7", "d5"], ["e2", "d1"], ["h8", "h6"], ["a1", "a2"]]) func keepsTheMoveInView(bottom: Side, squares: [String]) {
        for height in stride(from: 140.0, through: 320, by: 20) {
            let window = BoardWindow(side: 320, height: height, around: squares.map { Square($0)! }, bottom: bottom)
            #expect(squares.allSatisfy { shows(window, height, $0, bottom: bottom) })
            #expect(window.top >= 0 && window.top + height <= 320 * window.scale + 0.01 || window.scale < 1)
        }
    }

    @Test func shrinksForLongMoves() {
        let window = window(140, "d1", "d5")
        #expect(window.scale < 1)
        #expect(shows(window, 140, "d1") && shows(window, 140, "d5"))
    }

    /// Von der ersten zur achten Reihe reicht auch das nicht: Dann bleibt das Zielfeld im Bild.
    @Test func prefersTheFirstSquare() {
        let window = window(140, "d8", "d1")
        #expect(window.scale == BoardWindow.smallestScale)
        #expect(shows(window, 140, "d8"))
    }

    /// Beim Ziehen darf nichts springen.
    @Test func changesSteadily() {
        var last = window(320, "b7", "d5")
        for height in stride(from: 319.0, through: 140, by: -1) {
            let next = window(height, "b7", "d5")
            #expect(abs(next.top - last.top) < 4 && abs(next.scale - last.scale) < 0.02)
            last = next
        }
    }
}
