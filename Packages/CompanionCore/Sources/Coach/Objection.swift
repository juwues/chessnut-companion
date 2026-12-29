import Analysis
import ChessDomain
import EngineKit

/// „Aber dann schlägt er mir doch die Dame?“ Der naheliegende Einwand gegen einen guten Zug, der wie ein Verlust aussieht.
struct Objection {
    /// Nach dem guten Zug und dem Zurückschlagen. Am Zug ist wieder die Seite, die den guten Zug gemacht hat.
    let position: ChessGame
    /// Wie sie dann am besten weiterspielt.
    let line: EngineLine

    /// Womit ein Mensch zuerst zurückschlüge: mit der billigsten Figur. `nil`, wenn der Zug nicht nach Verlust aussieht.
    static func capture(after move: ChessMove, in game: ChessGame) -> ChessMove? {
        guard var next = ChessGame(fen: game.fen), let played = try? next.play(move), let piece = game.placement[move.from] else { return nil }
        let board = next.placement
        // Mit dem König schlägt man erst, wenn nichts anderes da ist.
        func value(_ square: Square) -> Int { board[square].map { $0.kind == .king ? 100 : Motif.value($0.kind) } ?? 0 }
        let cost = Motif.value(piece.kind)
        guard piece.kind != .king, cost > (played.isCapture ? Motif.value(game.placement[move.to]?.kind ?? .pawn) : 0) else { return nil }
        guard let taker = next.legalMoves.filter({ $0.to == move.to && $0.promotion ?? .queen == .queen })
            .min(by: { value($0.from) < value($1.from) }) else { return nil }
        let isGuarded = !Attacks.attackers(of: move.to, by: played.side, in: board).isEmpty
        return !isGuarded || value(taker.from) < cost ? taker : nil
    }

    /// `nil` auch dann, wenn der Zug dem Zurückschlagen doch nicht standhält. Dann gäbe es nur eine erfundene Antwort.
    static func find(against move: ChessMove, worth score: Score, in game: ChessGame, _ analyzer: any PositionAnalyzer, _ limit: SearchLimit) async -> Objection? {
        guard let capture = capture(after: move, in: game), var next = ChessGame(fen: game.fen),
              (try? next.play(move)) != nil, (try? next.play(capture)) != nil, !next.isOver,
              let line = try? await analyzer.evaluate(EnginePosition(next), limit: limit, multiPV: 1).best, !line.pv.isEmpty,
              WinProbability.percent(for: score) - WinProbability.percent(for: line.score) < 10 else { return nil }
        return Objection(position: next, line: line)
    }
}
