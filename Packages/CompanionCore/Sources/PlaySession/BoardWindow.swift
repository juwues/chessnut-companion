import ChessDomain

/// Ausschnitt eines Bretts, wenn für das ganze kein Platz ist. Die Felder, um die es geht, bleiben sichtbar.
public struct BoardWindow: Equatable, Sendable {
    /// Verkleinerung des ganzen Bretts, 1 = volle Größe.
    public let scale: Double
    /// So viel vom verkleinerten Brett liegt oberhalb des Ausschnitts.
    public let top: Double

    /// Kleiner werden Figuren und Pfeile unleserlich.
    static let smallestScale = 0.6

    /// So viele Reihen soll ein Ausschnitt zeigen, damit diese Felder in voller Größe Platz haben.
    /// Mehr als fünfeinhalb nähmen dem Text zu viel, dann wird das Brett lieber kleiner.
    public static func rows(for squares: [Square]) -> Double {
        guard let low = squares.map(\.rank).min(), let high = squares.map(\.rank).max() else { return 3.5 }
        return min(5.5, max(3.5, Double(high - low) + 1.5))
    }

    /// `side`: Kantenlänge des ganzen Bretts. `height`: verfügbare Höhe. `squares`: das wichtigste Feld zuerst.
    public init(side: Double, height: Double, around squares: [Square], bottom: Side) {
        guard side > 0, height < side else { (scale, top) = (1, 0); return }
        let rows = squares.map { Double(bottom == .white ? 7 - $0.rank : $0.rank) }
        guard let first = rows.first, let low = rows.min(), let high = rows.max() else { (scale, top) = (1, 0); return }
        // Eine Viertelreihe Luft auf jeder Seite, sonst kleben die Figuren am Rand.
        let needed = min(8, high - low + 1.5) * side / 8
        let scale = min(1, max(Self.smallestScale, height / needed))
        let row = side * scale / 8
        // Passt nicht alles hinein, zählt das wichtigste Feld.
        let center = needed * scale <= height + 0.5 ? (low + high + 1) / 2 : first + 0.5
        self.scale = scale
        top = max(0, min(center * row - height / 2, side * scale - height))
    }
}
