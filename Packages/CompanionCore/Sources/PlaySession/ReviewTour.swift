/// Weg durch die Auswertung: von der Ausgangsstellung über Highlights oder alle Züge bis zum Abschluss.
public struct ReviewTour: Hashable, Sendable {
    public enum Stop: Hashable, Sendable {
        case start
        /// Index des gezeigten Halbzugs.
        case move(Int)
        case end
    }

    public let moveCount: Int
    /// Halbzüge der Highlights, aufsteigend.
    public let highlights: [Int]
    /// Umschalten lässt die gezeigte Stellung stehen, nur der nächste Schritt ändert sich.
    public var highlightsOnly: Bool
    public private(set) var stop: Stop = .start
    /// Der Weg beginnt beim ersten Highlight, davor gibt es nichts.
    private var skipsStart = false

    public init(moveCount: Int, highlights: [Int], highlightsOnly: Bool = true) {
        self.moveCount = moveCount
        self.highlights = highlights.filter { (0..<moveCount).contains($0) }.sorted()
        self.highlightsOnly = highlightsOnly
    }

    /// Anzahl gespielter Halbzüge in der gezeigten Stellung.
    public var ply: Int {
        switch stop {
        case .start: 0
        case .move(let index): index + 1
        case .end: moveCount
        }
    }

    public var next: Stop? {
        switch stop {
        case .start: stops.first.map(Stop.move) ?? .end
        case .move(let index): stops.first { $0 > index }.map(Stop.move) ?? .end
        case .end: nil
        }
    }

    public var previous: Stop? {
        switch stop {
        case .start: nil
        case .move(let index): stops.last { $0 < index }.map(Stop.move) ?? (skipsStart ? nil : .start)
        case .end: stops.last.map(Stop.move) ?? (skipsStart ? nil : .start)
        }
    }

    /// „2 von 5“, wenn gerade ein Highlight gezeigt wird.
    public var highlightNumber: Int? {
        guard case .move(let index) = stop else { return nil }
        return highlights.firstIndex(of: index).map { $0 + 1 }
    }

    public mutating func advance() { if let next { stop = next } }
    public mutating func goBack() { if let previous { stop = previous } }

    public mutating func restart() {
        skipsStart = false
        stop = .start
    }

    /// Beginnt gleich beim ersten Highlight und zeigt nur Highlights. Ohne eines steht man schon am Ende.
    public mutating func restartAtHighlight() {
        restart()
        highlightsOnly = true
        advance()
        skipsStart = true
    }

    /// Springt zur Stellung nach `ply` Halbzügen, etwa aus Zugtabelle oder Verlauf.
    public mutating func show(ply: Int) {
        let ply = min(max(ply, 0), moveCount)
        stop = ply == 0 ? .start : .move(ply - 1)
    }

    private var stops: [Int] { highlightsOnly ? highlights : Array(0..<moveCount) }
}
