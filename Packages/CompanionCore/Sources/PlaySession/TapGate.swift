/// Nimmt einen Tipp erst wieder an, wenn das vorige zu Ende ist.
///
/// Jeder angenommene Tipp hat eine Nummer. Eine alte Aufgabe, die verspätet aufräumt, gibt so nie frei, was inzwischen eine neue belegt.
public struct TapGate: Equatable, Sendable {
    /// Zahl der angenommenen Tipps.
    public private(set) var taps = 0
    private var begun = 0
    private var finished = 0

    public init() {}

    public mutating func tap() {
        if finished == taps { taps += 1 }
    }

    /// Nummer des Tipps, der noch auf Antwort wartet. Jeder kommt nur einmal, auch wenn die Aufgabe von vorn beginnt.
    public mutating func begin() -> Int? {
        guard taps > begun else { return nil }
        begun = taps
        return taps
    }

    public mutating func finish(_ tap: Int) { finished = max(finished, tap) }
}
