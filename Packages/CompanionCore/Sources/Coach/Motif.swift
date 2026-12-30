import ChessDomain
import EngineKit

/// Was eine Engine-Variante für die Seite bringt, die sie beginnt. Nur Belegbares: Jedes Motiv folgt aus gespielten Zügen.
enum Motif: Equatable {
    case mate(in: Int)
    /// Eine Figur geht verloren. `isImmediate`: schon der erste Zug schlägt sie.
    case wins(PieceKind, on: Square, isImmediate: Bool)
    case fork(by: PieceKind, targets: [Square], wins: PieceKind)
    case promotes

    static let values: [PieceKind: Int] = [.pawn: 1, .knight: 3, .bishop: 3, .rook: 5, .queen: 9, .king: 0]
    static func value(_ kind: PieceKind) -> Int { values[kind] ?? 0 }

    static func balance(_ side: Side, _ board: Placement) -> Int {
        board.pieces.reduce(0) { $0 + value($1.piece.kind) * ($1.piece.side == side ? 1 : -1) }
    }

    /// Ab diesem Gewinn (in Bauern) ist es mehr als ein ungenauer Tausch.
    private static let threshold = 2
    private static let horizon = 7
    /// Ein Matt in 17 Zügen sieht kein Mensch; davon zu sprechen hilft niemandem.
    static let longestMate = 5

    /// `baseline`: Materialstand, mit dem verglichen wird. Nach einem Schlagzug des Gegners liegt er eine Stellung zurück.
    /// `given`: was der Gegner mit diesem Schlagzug schon geholt hat.
    static func find(_ line: [ChessMove], score: Score, in game: ChessGame, baseline: Int? = nil, given: PieceKind? = nil) -> Motif? {
        if case .mate(let moves) = score, (1...longestMate).contains(moves) { return .mate(in: moves) }
        let mover = game.sideToMove
        let start = baseline ?? balance(mover, game.placement)

        struct Step { var gain: Int; var isQuiet: Bool; var victim: (kind: PieceKind, square: Square)?; var promotes: Bool }
        var steps: [Step] = []
        var position = game
        let line = Array(line.prefix(horizon))
        for (index, move) in line.enumerated() {
            let board = position.placement
            guard let played = try? position.play(move) else { break }
            let now = position.placement
            let gain = balance(mover, now) - start
            let victim = played.isCapture ? (kind: board[move.to]?.kind ?? .pawn, square: move.to) : nil
            let isQuiet: Bool
            if index + 1 < line.count {
                isQuiet = now[line[index + 1].to] == nil
            } else {
                // Die Variante bricht ab: Ruhig ist es nur, wenn niemand zurückschlagen kann.
                isQuiet = victim == nil || Attacks.attackers(of: move.to, by: played.side.opposite, in: now).isEmpty
            }
            steps.append(Step(gain: gain, isQuiet: isQuiet, victim: victim, promotes: move.promotion != nil))
        }

        guard let end = steps.indices.first(where: { $0 % 2 == 0 && steps[$0].isQuiet && steps[$0].gain >= threshold }),
              // Der Gewinn muss auch nach den Antworten der Gegenseite bestehen.
              !steps.indices.contains(where: { $0 > end && $0 % 2 == 1 && steps[$0].isQuiet && steps[$0].gain < threshold })
        else { return nil }
        let own = steps.indices.filter { $0 <= end && $0 % 2 == 0 }
        // Dame gegen Dame oder Springer gegen Läufer ist ein Tausch. Gewonnen ist nur, was darüber hinausgeht.
        let lost = steps.indices.filter { $0 <= end && $0 % 2 == 1 }.compactMap { steps[$0].victim?.kind } + [given].compactMap(\.self)
        func isGained(_ kind: PieceKind) -> Bool {
            own.count { steps[$0].victim.map { value($0.kind) } == value(kind) } > lost.count { value($0) == value(kind) }
        }
        guard let best = own.filter({ steps[$0].victim.map { isGained($0.kind) } ?? false })
            .max(by: { value(steps[$0].victim!.kind) < value(steps[$1].victim!.kind) }),
            let victim = steps[best].victim, value(victim.kind) >= threshold
        else { return own.contains { steps[$0].promotes } ? .promotes : nil }

        if best == 2, line[2].from == line[0].to, let targets = forked(by: line[0], in: game), targets.contains(victim.square) {
            return .fork(by: game.placement[line[0].from]?.kind ?? .pawn, targets: targets, wins: victim.kind)
        }
        return .wins(victim.kind, on: victim.square, isImmediate: best == 0)
    }

    /// Mindestens zwei lohnende Ziele, die eine Figur nach ihrem Zug zugleich angreift.
    private static func forked(by move: ChessMove, in game: ChessGame) -> [Square]? {
        var next = game
        guard let played = try? next.play(move), let piece = next.placement[move.to] else { return nil }
        let board = next.placement
        let targets = Attacks.targets(from: move.to, in: board).filter { square in
            guard let target = board[square] else { return false }
            return target.kind == .king || value(target.kind) > value(piece.kind)
                || value(target.kind) >= 3 && Attacks.attackers(of: square, by: played.side.opposite, in: board).isEmpty
        }
        return targets.count >= 2 ? targets.sorted { rank(board[$0]) > rank(board[$1]) } : nil
    }

    private static func rank(_ piece: Piece?) -> Int { piece.map { $0.kind == .king ? 100 : value($0.kind) } ?? 0 }
}
