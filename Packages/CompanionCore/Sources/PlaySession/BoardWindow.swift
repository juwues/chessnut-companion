import ChessDomain

/// Lage eines Bretts, über das sich von unten eine Karte schiebt. Das Brett bleibt ganz und quadratisch. Es rückt nur so weit
/// nach oben, dass die Felder, um die es geht, sichtbar bleiben, und wird erst kleiner, wenn das nicht reicht.
public struct BoardWindow: Equatable, Sendable {
    /// Verkleinerung des ganzen Bretts samt Rand, 1 = volle Größe.
    public let scale: Double
    /// So weit rückt das verkleinerte Brett nach oben.
    public let shift: Double

    /// Kleiner werden Figuren und Pfeile unleserlich.
    static let smallestScale = 0.6

    /// So viele Reihen soll die Karte frei lassen, damit diese Felder in voller Größe Platz haben.
    /// Mehr als fünfeinhalb nähmen dem Text zu viel, dann wird das Brett lieber kleiner.
    public static func rows(for squares: [Square]) -> Double {
        guard let low = squares.map(\.rank).min(), let high = squares.map(\.rank).max() else { return 3.5 }
        return min(5.5, max(3.5, Double(high - low) + 1.5))
    }

    /// `side`: Kantenlänge des ganzen Bretts. `inset`: Rand über der ersten Reihe. `height`: Höhe über der Karte.
    /// `squares`: das wichtigste Feld zuerst.
    public init(side: Double, inset: Double, height: Double, around squares: [Square], bottom: Side) {
        let rows = squares.map { Double(bottom == .white ? 7 - $0.rank : $0.rank) }
        guard side > 0, let first = rows.first, let low = rows.min(), let high = rows.max() else { (scale, shift) = (1, 0); return }
        // Eine Viertelreihe Luft auf jeder Seite, sonst kleben die Figuren am Rand.
        let air = 0.25
        // Unter der letzten Reihe stehen die Buchstaben im Rahmen. Dorthin kommt die ganze Luft, sonst schnitte die Karte sie an.
        let below = high == 7 ? 2 * air : air, above = 2 * air - below
        let scale = min(1, max(Self.smallestScale, height / ((high - low + 1 + 2 * air) * side / 8)))
        let row = side * scale / 8, start = inset * scale
        self.scale = scale
        // Passt nicht alles hinein, zählt das wichtigste Feld.
        shift = max(0, min(start + (high + 1 + below) * row - height, start + (first - above) * row))
    }
}
