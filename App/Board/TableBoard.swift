import ChessDomain
import SwiftUI

/// Das Brett, wie es auf dem Tisch steht: schräg von oben, mit stehenden Figuren.
/// Steht für das physische Brett, das auf dem Bildschirm zeigt `BoardView`. Füllt die Breite, die es bekommt.
struct TableBoard: View {
    var placement: Placement
    var bottom: Side = .white

    /// Größen in Feldern. Höher als das Brett, damit auch ein König auf der letzten Reihe ganz zu sehen ist.
    private static let extent = CGSize(width: 12.1, height: 9.6)
    /// Bildgrößen in Feldern und Winkel wie in `scripts/table-board.py`.
    private static let boardImage = CGSize(width: 13, height: 8.6), pieceImage = CGSize(width: 2.4, height: 2.4)
    private static let turn = Angle.degrees(32).radians
    private static let tilt = Angle.degrees(38).radians

    /// So flach wirkt ein Kreis, der auf dem Tisch liegt.
    static let flatness = sin(tilt)

    var body: some View {
        Canvas { context, size in
            let field = size.width / Self.extent.width
            // `x` und `y` in Feldern, gemessen von der Mitte des Bretts.
            func draw(_ name: String, _ image: CGSize, x: Double, y: Double) {
                let rect = CGRect(x: size.width / 2 + (x - image.width / 2) * field, y: size.height / 2 + (y - image.height / 2) * field,
                                  width: image.width * field, height: image.height * field)
                context.draw(Image(name).interpolation(.high), in: rect)
            }
            draw("table-board", Self.boardImage, x: 0, y: 0)
            // Von hinten nach vorn, damit die vorderen Figuren die hinteren verdecken.
            let pieces = placement.pieces.map { (point: Self.point(bottom == .white ? $0.square : $0.square.rotated), name: "table-" + $0.piece.imageName) }
            for piece in pieces.sorted(by: { $0.point.y < $1.point.y }) {
                // Die Bildmitte liegt ein halbes Feld über dem Fuß der Figur.
                draw(piece.name, Self.pieceImage, x: piece.point.x, y: piece.point.y - 0.5)
            }
        }
        .aspectRatio(Self.extent, contentMode: .fit)
        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
    }

    /// Mitte des Felds in Feldern, gemessen von der Mitte des Bretts.
    private static func point(_ square: Square) -> CGPoint {
        let file = Double(square.file) - 3.5, rank = Double(square.rank) - 3.5
        let right = file * cos(turn) + rank * sin(turn)
        let down = (file * sin(turn) - rank * cos(turn)) * flatness
        return CGPoint(x: right, y: down)
    }
}
