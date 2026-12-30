import ChessDomain
import SwiftUI

/// Das Brett, wie es auf dem Tisch steht: schräg von oben, mit stehenden Figuren.
/// Steht für das Bluetooth-Schachbrett, das auf dem Bildschirm zeigt `BoardView`. Füllt die Breite, die es bekommt.
struct TableBoard: View {
    var placement: Placement
    var bottom: Side = .white
    /// Felder, deren LEDs leuchten.
    var lit: Set<Square> = []

    /// Größen in Feldern. Höher als das Brett, damit auch ein König auf der letzten Reihe ganz zu sehen ist.
    private static let extent = CGSize(width: 12.1, height: 9.6)
    /// Bildgrößen in Feldern und Winkel wie in `scripts/table-board.py`.
    private static let boardImage = CGSize(width: 13, height: 8.6), pieceImage = CGSize(width: 3.6, height: 3.6)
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
            // Flach gezeichnet und in die Lage des Bretts gedreht, damit sie genau auf ihren Feldern liegen.
            var surface = context
            surface.translateBy(x: size.width / 2, y: size.height / 2)
            surface.scaleBy(x: 1, y: Self.flatness)
            surface.rotate(by: .radians(Self.turn))
            for square in lit.map({ bottom == .white ? $0 : $0.rotated }) {
                BoardView.drawLED(surface, CGRect(x: (Double(square.file) - 4) * field, y: (3 - Double(square.rank)) * field, width: field, height: field), field)
            }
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

    /// Dreht ein flaches Brett um seine Mitte in die Lage von diesem hier. Bei `progress` 1 liegt jedes Feld genau auf dem gleichen Feld
    /// eines `TableBoard` der Breite `width`: Ohne Perspektive genügt dafür Drehen, Stauchen und Verkleinern.
    static func layDown(_ progress: Double, field: Double, width: Double, around middle: CGPoint) -> CGAffineTransform {
        let scale = 1 + (width / extent.width / field - 1) * progress
        let upright = Angle.degrees(90).radians
        return CGAffineTransform(translationX: -middle.x, y: -middle.y)
            .concatenating(CGAffineTransform(rotationAngle: turn * progress))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale * sin(upright + (tilt - upright) * progress)))
            .concatenating(CGAffineTransform(translationX: middle.x, y: middle.y))
    }

    /// Mitte des Felds in Feldern, gemessen von der Mitte des Bretts.
    private static func point(_ square: Square) -> CGPoint {
        let file = Double(square.file) - 3.5, rank = Double(square.rank) - 3.5
        let right = file * cos(turn) + rank * sin(turn)
        let down = (file * sin(turn) - rank * cos(turn)) * flatness
        return CGPoint(x: right, y: down)
    }
}

/// Das flache Brett legt sich auf den Tisch und wird zu `TableBoard`, oder richtet sich von dort wieder auf. Beide sind dabei nie
/// durchscheinend übereinander zu sehen: Erst gehen die Figuren, dann dreht sich das leere Brett, und erst wenn die Felder
/// aufeinanderliegen, wechselt das Bild.
struct TurningBoard: View, Animatable {
    /// 0 flach auf dem Bildschirm, 1 auf dem Tisch. Gleichmäßig animieren, die Kurven stecken in den Abschnitten.
    var progress: Double
    var flat: Placement
    var onTable: Placement
    var bottom: Side
    var lastMove: ChessMove?

    /// Schräg wirkt das Brett kleiner, deshalb ist es breiter. Auf dem iPhone schließt es so mit den Knöpfen darunter ab.
    private static let tableWidth = 1.14
    /// So gut wie unsichtbar. Bei 0 zeichnet SwiftUI eine Ebene erst, wenn sie auftaucht, und die Drehung bliebe dafür kurz stehen.
    private static let hidden = 0.002

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width, width = side * Self.tableWidth
            ZStack {
                ZStack {
                    // Liegt immer darunter, damit nur die Figuren verblassen und nicht das Brett.
                    BoardView(placement: .empty, bottom: bottom)
                    BoardView(placement: flat, bottom: bottom, lastMove: lastMove).opacity(max(Self.hidden, reduceMotion ? 1 : 1 - share(0, 0.25)))
                }
                .boardFrame()
                .transformEffect(TableBoard.layDown(reduceMotion ? 0 : share(0.08, 0.72), field: (side - 2 * BoardFrame.rim) / 8, width: width,
                                                    around: CGPoint(x: side / 2, y: side / 2)))
                // Verschwindet erst, wenn das Brett auf dem Tisch es ganz verdeckt.
                .opacity(max(Self.hidden, 1 - (reduceMotion ? share(0, 0.45) : share(0.94, 1))))
                TableBoard(placement: onTable, bottom: bottom)
                    .frame(width: width)
                    .opacity(max(Self.hidden, reduceMotion ? share(0.55, 1) : share(0.7, 0.94)))
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Wie weit der Abschnitt von `start` bis `end` ist, mit weichem Anfang und Ende.
    private func share(_ start: Double, _ end: Double) -> Double {
        let part = min(1, max(0, (progress - start) / (end - start)))
        return part * part * (3 - 2 * part)
    }
}
