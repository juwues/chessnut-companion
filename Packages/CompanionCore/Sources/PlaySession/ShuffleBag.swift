/// Zieht zufällig und doch gerecht: Erst wenn alles einmal dran war, wird neu gemischt, und dieselbe Sache kommt nie zweimal nacheinander.
public struct ShuffleBag<Element: Equatable & Sendable>: Sendable {
    private let all: [Element]
    private var left: [Element] = []
    private var last: Element?

    public init(_ elements: [Element]) { all = elements }

    public mutating func next(using generator: inout some RandomNumberGenerator) -> Element? {
        if left.isEmpty {
            left = all.shuffled(using: &generator)
            // Gezogen wird von hinten. Stünde dort dieselbe Sache wie eben, kommt sie stattdessen als Letztes.
            if left.count > 1, left.last == last { left.swapAt(0, left.count - 1) }
        }
        last = left.popLast()
        return last
    }

    public mutating func next() -> Element? {
        var generator = SystemRandomNumberGenerator()
        return next(using: &generator)
    }
}
