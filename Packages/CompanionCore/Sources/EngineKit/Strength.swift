/// Was eine Elo-Zahl in Worten heißt. Dieselbe Zahl heißt bei jedem Gegner gleich.
public enum StrengthLevel: Sendable, CaseIterable, Hashable {
    case beginner, casual, hobby, club, tournament, grandmaster, unlimited

    /// `nil` heißt volle Stärke.
    public init(elo: Int?) {
        switch elo {
        case nil: self = .unlimited
        case .some(..<1000): self = .beginner
        case .some(..<1400): self = .casual
        case .some(..<1800): self = .hobby
        case .some(..<2200): self = .club
        case .some(...2600): self = .tournament
        case .some: self = .grandmaster
        }
    }
}

/// Welche Stärken ein Gegner spielen kann und wo der Regler einrastet.
public struct StrengthScale: Hashable, Sendable {
    public let elo: ClosedRange<Int>
    /// Hinter der letzten Zahl folgt am Regler noch „volle Stärke“.
    public let hasFullStrength: Bool

    public static let maia = StrengthScale(elo: 600...2600, hasFullStrength: false)
    public static let stockfish = StrengthScale(elo: 1320...3190, hasFullStrength: true)

    private static let step = 100

    /// Der nächste Wert, den dieser Gegner spielen kann.
    public func clamped(_ wish: Int?) -> Int? {
        guard let wish else { return hasFullStrength ? nil : elo.upperBound }
        return min(max(wish, elo.lowerBound), elo.upperBound)
    }

    // MARK: - Regler

    public var positions: ClosedRange<Double> {
        Double(elo.lowerBound)...Double(hasFullStrength ? fullPosition : elo.upperBound)
    }

    private var fullPosition: Int { (elo.upperBound / Self.step + 1) * Self.step }

    public func position(of value: Int?) -> Double {
        clamped(value).map(Double.init) ?? positions.upperBound
    }

    /// Der Regler rastet auf vollen Hundertern ein. Genauer geht es über die Eingabe.
    public func value(at position: Double) -> Int? {
        let rounded = Int((position / Double(Self.step)).rounded()) * Self.step
        return hasFullStrength && rounded >= fullPosition ? nil : clamped(rounded)
    }

    public func stronger(than value: Int?) -> Int? { self.value(at: position(of: value) + Double(Self.step)) }
    public func weaker(than value: Int?) -> Int? { self.value(at: position(of: value) - Double(Self.step)) }
}
