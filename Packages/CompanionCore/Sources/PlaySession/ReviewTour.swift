/// Weg durch die Auswertung: von der Ausgangsstellung über alle oder ausgewählte Züge bis zum Abschluss.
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
    /// Halbzüge, an denen der Weg hält. `nil` heißt an jedem. Der Weg beginnt dann beim ersten davon, davor gibt es nichts, außer mit `includesStart`.
    /// Umschalten lässt die gezeigte Stellung stehen, nur der nächste Schritt ändert sich.
    public var selection: [Int]? { didSet { selection = selection.map(inGame) } }
    /// Mit Auswahl: Vor dem ersten ausgewählten Halbzug kommt noch die Ausgangsstellung.
    public var includesStart = false
    public private(set) var stop: Stop = .start

    public init(moveCount: Int, highlights: [Int], selection: [Int]? = nil) {
        self.moveCount = moveCount
        self.highlights = Self.valid(highlights, moveCount)
        self.selection = selection.map { Self.valid($0, moveCount) }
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
        let first: Stop? = selection == nil || includesStart ? .start : nil
        return switch stop {
        case .start: nil
        case .move(let index): stops.last { $0 < index }.map(Stop.move) ?? first
        case .end: stops.last.map(Stop.move) ?? first
        }
    }

    /// „2 von 5“, wenn gerade ein Highlight gezeigt wird.
    public var highlightNumber: Int? {
        guard case .move(let index) = stop else { return nil }
        return highlights.firstIndex(of: index).map { $0 + 1 }
    }

    public mutating func advance() { if let next { stop = next } }
    public mutating func goBack() { if let previous { stop = previous } }

    public mutating func restart() { stop = .start }

    /// Beginnt gleich beim ersten Highlight und hält nur an Highlights. Ohne eines steht man schon am Ende.
    public mutating func restartAtHighlight() {
        restart()
        selection = highlights
        includesStart = false
        advance()
    }

    /// Springt zur Stellung nach `ply` Halbzügen, etwa aus Zugliste oder Verlauf.
    public mutating func show(ply: Int) {
        let ply = min(max(ply, 0), moveCount)
        stop = ply == 0 ? .start : .move(ply - 1)
    }

    private var stops: [Int] { selection ?? Array(0..<moveCount) }
    private func inGame(_ plies: [Int]) -> [Int] { Self.valid(plies, moveCount) }
    private static func valid(_ plies: [Int], _ count: Int) -> [Int] { plies.filter { (0..<count).contains($0) }.sorted() }
}
