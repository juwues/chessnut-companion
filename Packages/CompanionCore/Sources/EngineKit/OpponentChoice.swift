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

    public var config: OpponentConfig {
        switch engine {
        case .maia: .maia(maiaModel, elo: elo ?? scale.elo.upperBound)
        case .stockfish: .stockfish(elo: elo)
        }
    }
}
