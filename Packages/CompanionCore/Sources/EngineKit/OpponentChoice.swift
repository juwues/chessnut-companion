/// Wahl eines Computergegners, als Vorliebe in den Einstellungen und für eine einzelne Partie.
public struct OpponentChoice: Hashable, Sendable, Codable {
    public enum Engine: String, Hashable, Sendable, Codable, CaseIterable { case maia, stockfish }

    public var engine: Engine
    /// Gilt für beide Engines; `nil` heißt volle Stärke. Was eine Engine nicht kann, begrenzt erst `elo`.
    public var wish: Int?
    public var maiaModel: MaiaModel

    public init(_ opponent: OpponentConfig) {
        switch opponent {
        case .maia(let model, let elo): (engine, maiaModel, wish) = (.maia, model, elo)
        case .stockfish(let elo): (engine, maiaModel, wish) = (.stockfish, .small, elo)
        }
    }

    public var scale: StrengthScale { engine == .maia ? .maia : .stockfish }
    public var elo: Int? { scale.clamped(wish) }

    /// Kann diese Engine die gewünschte Stärke nicht spielen, wird der Gegner stärker oder schwächer als zuvor.
    public enum Adjustment: Hashable, Sendable { case stronger(from: Int), weaker(to: Int) }

    public var adjustment: Adjustment? {
        guard elo != wish else { return nil }
        return if let wish, wish < scale.elo.lowerBound { .stronger(from: scale.elo.lowerBound) } else { .weaker(to: scale.elo.upperBound) }
    }

    /// Spürbar stärker als gewünscht, also um mindestens eine ganze Stufe. 1200 und 1320 etwa sind dieselbe.
    public var isTooStrong: Bool {
        guard case .stronger(let least) = adjustment else { return false }
        return StrengthLevel(elo: wish) != StrengthLevel(elo: least)
    }

    public var config: OpponentConfig {
        switch engine {
        case .maia: .maia(maiaModel, elo: elo ?? scale.elo.upperBound)
        case .stockfish: .stockfish(elo: elo)
        }
    }
}
