import ChessDomain
import SwiftUI

/// Das Brett, wie es auf dem Tisch steht: schräg von oben, mit stehenden Figuren.
/// Steht für das physische Brett, das auf dem Bildschirm zeigt `BoardView`.
struct TableBoard: View {
    var placement: Placement

    /// Breite eines Felds. Dafür sind die Bilder aus `scripts/table-board.py` gerechnet, auch Winkel und Bildgrößen kommen von dort.
    private static let field = 24.0
    private static let turn = Angle.degrees(32).radians
    private static let tilt = Angle.degrees(38).radians

    /// So flach wirkt ein Kreis, der auf dem Tisch liegt.
    static let flatness = sin(tilt)

    var body: some View {
        Canvas { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            context.draw(Image("table-board"), at: middle)
            // Von hinten nach vorn, damit die vorderen Figuren die hinteren verdecken.
            let pieces = placement.pieces.map { (point: Self.point($0.square), image: Image("table-" + $0.piece.imageName)) }
            for piece in pieces.sorted(by: { $0.point.y < $1.point.y }) {
                // Die Bildmitte liegt ein halbes Feld über dem Fuß der Figur.
                context.draw(piece.image, at: CGPoint(x: middle.x + piece.point.x, y: middle.y + piece.point.y - Self.field / 2))
            }
        }
        // Höher als das Brett, damit auch ein König auf der letzten Reihe ganz zu sehen ist.
        .frame(width: 13 * Self.field, height: 9.6 * Self.field)
        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
    }

    /// Mitte des Felds, gemessen von der Mitte des Bretts.
    private static func point(_ square: Square) -> CGPoint {
        let file = Double(square.file) - 3.5, rank = Double(square.rank) - 3.5
        let right = file * cos(turn) + rank * sin(turn)
        let down = (file * sin(turn) - rank * cos(turn)) * flatness
        return CGPoint(x: right * field, y: down * field)
    }
}
