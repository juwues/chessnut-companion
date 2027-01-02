import ChessDomain
import Foundation

/// Lage des Bretts auf dem Tisch: schräg von oben, ohne Perspektive. Gemessen in Feldern, von der Mitte des Bretts aus, `y` nach unten.
/// Winkel wie in `scripts/table-board.py`.
public enum TableGeometry {
    public static let turn = 32 * Double.pi / 180
    public static let tilt = 38 * Double.pi / 180
    /// So flach wirkt ein Kreis, der auf dem Tisch liegt.
    public static let flatness = sin(tilt)

    /// Wo ein Punkt des flachen Bretts auf dem Tisch zu sehen ist. `point` in Feldern ab der linken oberen Ecke.
    public static func place(of point: CGPoint) -> CGPoint {
        let x = point.x - 4, y = point.y - 4
        return CGPoint(x: x * cos(turn) - y * sin(turn), y: (x * sin(turn) + y * cos(turn)) * flatness)
    }

    /// Wo die Figur auf diesem Feld steht.
    public static func place(of square: Square, bottom: Side) -> CGPoint { place(of: center(of: square, bottom: bottom)) }

    /// Welches Feld gemeint ist, wenn jemand auf das Brett auf dem Tisch tippt. Wer eine hohe Figur oben antippt, meint sie und nicht
    /// das Feld dahinter. Das gilt nur für `pieces`, die gerade etwas bewirken, sonst wäre hinter den anderen manches Feld kaum zu treffen.
    /// `point`: die Stelle auf dem flachen Brett darunter, auch etwas außerhalb.
    public static func square(at point: CGPoint, bottom: Side, placement: Placement, pieces: Set<Square>) -> Square? {
        let touch = place(of: point)
        let touched = pieces.filter { square in
            guard let piece = placement[square] else { return false }
            let foot = place(of: square, bottom: bottom)
            return abs(touch.x - foot.x) <= halfWidth && (foot.y - height(of: piece.kind) * cos(tilt)...foot.y).contains(touch.y)
        }
        // Von mehreren steht die vordere vor den anderen.
        if let front = touched.max(by: { place(of: $0, bottom: bottom).y < place(of: $1, bottom: bottom).y }) { return front }
        let column = Int(point.x.rounded(.down)), row = Int(point.y.rounded(.down))
        guard (0..<8).contains(column), (0..<8).contains(row) else { return nil }
        return bottom == .white ? Square(file: column, rank: 7 - row) : Square(file: 7 - column, rank: row)
    }

    /// Nach welcher Seite ein König umkippt: dorthin, wo weniger Figuren stehen. Er fällt immer quer zum Blick, da ist er am besten zu sehen.
    public static func fallsRight(_ king: Square, bottom: Side, placement: Placement) -> Bool {
        let foot = place(of: king, bottom: bottom)
        let near = placement.pieces.map { place(of: $0.square, bottom: bottom) }.filter { abs($0.y - foot.y) < 0.45 && abs($0.x - foot.x) < 2.2 }
        return near.count { $0.x > foot.x } <= near.count { $0.x < foot.x }
    }

    /// Die Mitte eines Felds, in Feldern ab der linken oberen Ecke des flachen Bretts.
    public static func center(of square: Square, bottom: Side) -> CGPoint {
        let column = bottom == .white ? square.file : 7 - square.file, row = bottom == .white ? 7 - square.rank : square.rank
        return CGPoint(x: Double(column) + 0.5, y: Double(row) + 0.5)
    }

    /// So schmal, dass keine Figur die Mitte eines anderen Felds verdeckt.
    private static let halfWidth = 0.2

    /// Höhe der Modelle.
    private static func height(of kind: PieceKind) -> Double {
        switch kind {
        case .pawn: 0.9
        case .rook: 1.07
        case .knight: 1.24
        case .bishop: 1.42
        case .queen: 1.62
        case .king: 1.85
        }
    }
}
