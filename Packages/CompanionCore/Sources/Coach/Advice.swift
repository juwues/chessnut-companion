import Analysis
import ChessDomain
import EngineKit

extension LocalCoach {
    /// Stellt die Variante nach vorn, zu der der Coach raten soll (C4). Hat der beste Zug keinen greifbaren Grund, hilft einem Einsteiger
    /// ein fast gleich guter mit Grund mehr: rochieren statt eines stillen Bauernzugs, dessen Vorteil nur Stockfish sieht.
    public static func advisable(_ evaluation: PositionEvaluation, in game: ChessGame) -> PositionEvaluation {
        guard let best = evaluation.best, case .centipawns = best.score, let position = ChessGame(fen: game.fen),
              reason(best, in: position, answering: game.lastMove) == .none,
              let index = evaluation.lines.indices.dropFirst().first(where: {
                  let line = evaluation.lines[$0]
                  return isClose(line.score, to: best.score) && reason(line, in: position, answering: game.lastMove) == .good
              }) else { return evaluation }
        var result = evaluation
        result.lines.insert(result.lines.remove(at: index), at: 0)
        return result
    }

    /// Nah genug, dass der Unterschied für Einsteiger keine Rolle spielt. In klar entschiedenen Stellungen
    /// ändert selbst eine ganze Figur die Gewinnchance kaum, deshalb zählen auch die Bauern.
    private static func isClose(_ score: Score, to best: Score) -> Bool {
        guard case .centipawns(let value) = score, case .centipawns(let top) = best else { return false }
        return top - value <= 100 && WinProbability.percent(for: best) - WinProbability.percent(for: score) <= 3
    }

    private enum Reason { case none, weak, good }

    private static func reason(_ line: EngineLine, in position: ChessGame, answering last: PlayedMove?) -> Reason {
        let moves = line.pv.compactMap(ChessMove.init(uci:))
        var next = position
        guard let move = moves.first, let piece = position.placement[move.from], let played = try? next.play(move) else { return .none }
        if let last, last.isCapture, last.move.to == move.to { return .good }
        guard let purpose = Purpose.find(moves, score: line.score, in: position) else { return .none }
        // Früh unterwegs wird die Dame gejagt und kostet Zeit. Dafür muss sie etwas gewinnen oder in Not sein.
        if piece.kind == .queen, played.number <= 10 {
            switch purpose {
            case .attacks, .activates, .check, .trade: return .none
            default: break
            }
        }
        return Purpose.isStrong(purpose) ? .good : .weak
    }
}
