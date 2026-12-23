import ChessDomain

extension EnginePosition {
    /// Prüft FEN und Züge, bevor etwas an eine Engine geht.
    func game() throws -> ChessGame {
        let parsed = moves.compactMap(ChessMove.init(uci:))
        guard parsed.count == moves.count, let game = try? ChessGame(startFEN: startFEN, moves: parsed) else {
            throw EngineError.failed("Ungültige Stellung")
        }
        return game
    }
}
