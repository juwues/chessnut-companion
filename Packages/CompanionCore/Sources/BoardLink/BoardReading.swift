import ChessDomain

/// Felder, auf denen ein Bauer als Umwandlungsfigur gilt, weil dem Spieler gerade keine zweite Dame zur Hand ist.
struct StandIns: Sendable, Hashable {
    private(set) var squares: Set<Square> = []

    init() {}

    /// Wird eine Partie fortgesetzt, darf für jede frühere Umwandlung weiter ein Bauer stehen.
    /// Für den letzten Zug gilt das erst nach der Ruhezeit, siehe `BoardSynchronizer`.
    init(resuming moves: [ChessMove]) {
        for (index, move) in moves.enumerated() {
            play(move)
            if move.promotion != nil, index < moves.count - 1 { squares.insert(move.to) }
        }
    }

    mutating func insert(_ square: Square) { squares.insert(square) }

    mutating func play(_ move: ChessMove) {
        // Bei einer Umwandlung ist das Zielfeld gegebenenfalls schon vorgemerkt.
        guard move.promotion == nil else { return }
        if squares.remove(move.from) != nil { squares.insert(move.to) } else { squares.remove(move.to) }
    }

    mutating func takeBack(_ move: ChessMove) {
        if move.promotion != nil {
            squares.remove(move.to)
        } else if squares.remove(move.to) != nil {
            squares.insert(move.from)
        }
    }

    func playing(_ move: ChessMove) -> StandIns {
        var result = self
        result.play(move)
        return result
    }

    func adding(_ square: Square) -> StandIns {
        var result = self
        result.insert(square)
        return result
    }

    /// Darf `piece` auf `square` stehen, wenn `target` aufgebaut wird?
    func accepts(_ piece: Piece, on square: Square, of target: Placement) -> Bool {
        guard let expected = target[square] else { return false }
        return piece == expected || squares.contains(square) && piece == Piece(expected.side, .pawn)
    }

    /// Wo das Brett etwas anderes zeigt als `target`.
    func differences(_ board: Placement, _ target: Placement) -> [Square] {
        board.differences(to: target).filter { square in
            board[square].map { !accepts($0, on: square, of: target) } ?? true
        }
    }

    func matches(_ board: Placement, _ target: Placement) -> Bool { differences(board, target).isEmpty }
}

/// Was eine Brettstellung für die Partie bedeutet. Kennt weder Zeit noch Vorgeschichte, darüber entscheidet `BoardSynchronizer`.
struct BoardReading {
    /// Wie sich ein Brett erklärt, an dem jemand am Zug ist und das nicht mehr zur Partie passt.
    enum Finding: Hashable {
        case move(ChessMove)
        /// Umgewandelt, aber auf dem Zielfeld steht noch der Bauer.
        case promotionWithPawn(ChessMove)
        /// Der Turm steht neben dem König: ein ganzer Zug oder der Anfang einer Rochade.
        case rookBesideKing(ChessMove)
        /// Halb ausgeführte Rochade oder En passant: die Felder, an denen noch etwas zu tun ist.
        case unfinished([Square])
        case lifted(Square, targets: [Square])
        /// Erst die geschlagene Figur ist abgehoben.
        case victimLifted
    }

    let board: Placement
    let game: ChessGame
    let standIns: StandIns

    var wrongSquares: [Square] { standIns.differences(board, game.placement) }
    var isMatch: Bool { standIns.matches(board, game.placement) }

    /// Wohin eine angehobene Figur gehört: das nächste falsche Feld, auf dem sie stehen soll. Freie Felder gehen vor.
    /// `nil`, wenn sie nicht gebraucht wird.
    func goal(of piece: Piece, from origin: Square) -> Square? {
        func effort(_ square: Square) -> (Int, Int) {
            let files = square.file - origin.file, ranks = square.rank - origin.rank
            return (board[square] == nil ? 0 : 1, files * files + ranks * ranks)
        }
        return wrongSquares.filter { standIns.accepts(piece, on: $0, of: game.placement) }.min { effort($0) < effort($1) }
    }

    /// Ein Zugversuch, den die Regeln nicht erlauben: Genau eine Figur steht woanders, bei der Rochade König und Turm.
    /// `player` ist die Seite, die hier zieht, `nil`, wenn es beide tun. Figuren der anderen Seite sind nur verrutscht.
    func forbiddenMove(by player: Side?) -> ChessMove? {
        let wrong = wrongSquares, current = game.placement
        guard wrong.count == 2 || wrong.count == 4, let from = wrong.first(where: { square in
            board[square] == nil && current[square].map { wrong.count == 2 || $0.kind == .king } ?? false
        }), let piece = current[from], player == nil || player == piece.side else { return nil }
        let isAttempt = { (to: Square) -> Bool in
            guard let placed = board[to], to != from else { return false }
            if wrong.count == 4 {
                guard let path = CastlingPath(ChessMove(from: from, to: to)), path.squares == Set(wrong), current[path.rook] == Piece(piece.side, .rook) else { return false }
                return placed == piece && board[path.rook] == nil && board[path.rookTarget] == Piece(piece.side, .rook)
            }
            // Auch ein Umwandlungsbauer kann gefesselt sein.
            let isPromoted = piece.kind == .pawn && [0, 7].contains(to.rank) && placed.side == piece.side && PieceKind.promotions.contains(placed.kind)
            return isPromoted || standIns.accepts(placed, on: from, of: current)
        }
        return wrong.first(where: isAttempt).map { ChessMove(from: from, to: $0) }.flatMap { game.objection(to: $0) == nil ? nil : $0 }
    }

    /// Stehen Figuren falsch? Fehlen nur welche, sind sie wohl gerade in der Hand.
    var isDisordered: Bool { wrongSquares.contains { board[$0] != nil } }

    /// `hasMatched`: Das Brett hat die Partie schon gezeigt, fehlende Figuren sind also in der Hand.
    /// `isShared`: Beide Seiten ziehen an diesem Brett, die Antwort kann schon mit dem Zug zusammen kommen.
    func finding(hasMatched: Bool, isShared: Bool) -> Finding? {
        let legal = game.legalMoves
        if let done = finished(legal) { return done }
        if let king = castlingKingInHand(legal) { return .lifted(king.from, targets: [king.to]) }
        // Die Figur in der Hand geht vor: Könnte der Gegner auf einem ihrer Zielfelder schlagen, sähe ihr leeres Feld
        // sonst so aus, als hätte sie dorthin gezogen und würde gerade geschlagen.
        let inHand = hasMatched ? lift(legal) : nil
        if isShared, hasMatched, inHand == nil, let move = answeredMove(legal) { return .move(move) }
        if let open = unfinishedSquares(legal) { return .unfinished(open.sorted()) }
        guard let inHand else { return nil }
        switch inHand {
        case .piece(let square): return .lifted(square, targets: Set(legal.filter { $0.from == square }.map(\.to)).sorted())
        case .victimOnly: return .victimLifted
        }
    }

    private func finished(_ legal: [ChessMove]) -> Finding? {
        for move in legal {
            guard let result = game.placement(after: move) else { continue }
            let expected = standIns.playing(move)
            if expected.matches(board, result) { return castling(startingWith: move, legal) == nil ? .move(move) : .rookBesideKing(move) }
            if move.promotion == .queen, expected.adding(move.to).matches(board, result) { return .promotionWithPawn(move) }
        }
        return nil
    }

    /// Wie das Brett eine Rochade zeigt, die mit dem Turmzug `rook` begonnen hat: fertig oder mit dem König in der Hand.
    /// Beides lässt sich nicht anders erklären, denn allein kommt der König nicht über den Turm.
    func castling(completing rook: ChessMove) -> Finding? {
        let legal = game.legalMoves
        guard let castling = castling(startingWith: rook, legal) else { return nil }
        if let king = castlingKingInHand([castling]) { return .lifted(king.from, targets: [king.to]) }
        guard let result = game.placement(after: castling), standIns.playing(castling).matches(board, result) else { return nil }
        return .move(castling)
    }

    private func castling(startingWith rook: ChessMove, _ legal: [ChessMove]) -> ChessMove? {
        guard game.placement[rook.from]?.kind == .rook else { return nil }
        return legal.first { move in game.placement.rookMove(forCastling: move).map { $0 == (rook.from, rook.to) } ?? false }
    }

    /// Der Turm steht schon auf seinem Rochadefeld, der König ist angehoben.
    private func castlingKingInHand(_ legal: [ChessMove]) -> ChessMove? {
        legal.first { move in
            guard let rook = game.placement.rookMove(forCastling: move) else { return false }
            var half = game.placement
            half[rook.to] = half[rook.from]
            half[rook.from] = nil
            half[move.from] = nil
            return standIns.matches(board, half)
        }
    }

    private func unfinishedSquares(_ legal: [ChessMove]) -> [Square]? {
        let current = game.placement
        for move in legal {
            var half = current
            half[move.to] = half[move.from]
            half[move.from] = nil
            if let rook = current.rookMove(forCastling: move) {
                if standIns.matches(board, half) { return [rook.from, rook.to] }
                half[rook.from] = nil
                if standIns.matches(board, half) { return [rook.from, rook.to] }
            } else if let victim = current.enPassantVictim(of: move), standIns.matches(board, half) {
                return [victim]
            }
        }
        return nil
    }

    /// Der Zug steht schon, und die Antwort ist ausgeführt oder in der Hand. Gemeldet wird erst nur der Zug,
    /// die Antwort folgt beim nächsten Abgleich. `nil`, wenn mehrere Züge infrage kommen.
    private func answeredMove(_ legal: [ChessMove]) -> ChessMove? {
        let candidates = legal.filter { move in
            var next = game
            guard (try? next.play(move)) != nil else { return false }
            let reading = BoardReading(board: board, game: next, standIns: standIns.playing(move))
            // Mehr als vier Felder ändert kein einzelner Zug. Das erspart fast immer die Suche nach Antworten.
            guard reading.wrongSquares.count <= 4 else { return false }
            let answers = next.legalMoves
            return reading.lift(answers) != nil || answers.contains { answer in
                next.placement(after: answer).map { reading.standIns.playing(answer).matches(board, $0) } ?? false
            }
        }
        return candidates.count == 1 ? candidates[0] : nil
    }

    private enum Lift {
        case piece(Square)
        case victimOnly
    }

    /// Nur Figuren fehlen, und ein legaler Zug erklärt das.
    private func lift(_ legal: [ChessMove]) -> Lift? {
        let current = game.placement, missing = wrongSquares
        guard missing.allSatisfy({ board[$0] == nil }) else { return nil }
        let own = missing.filter { current[$0]?.side == game.sideToMove }
        let others = missing.filter { current[$0]?.side != game.sideToMove }
        guard others.count <= 1 else { return nil }

        func victim(of move: ChessMove) -> Square? { current[move.to] != nil ? move.to : current.enPassantVictim(of: move) }

        switch own.count {
        case 0: return legal.contains { victim(of: $0) == others.first } ? .victimOnly : nil
        case 1:
            if let other = others.first, !legal.contains(where: { $0.from == own[0] && victim(of: $0) == other }) { return nil }
            return .piece(own[0])
        case 2 where others.isEmpty:
            // Bei der Rochade dürfen König und Turm zugleich in der Hand sein.
            let castling = legal.first { move in current.rookMove(forCastling: move).map { Set(own) == [move.from, $0.from] } ?? false }
            return castling.map { .piece($0.from) }
        default: return nil
        }
    }
}

private extension ChessGame {
    func placement(after move: ChessMove) -> Placement? {
        var copy = self
        return (try? copy.play(move)) == nil ? nil : copy.placement
    }
}

private extension Placement {
    func rookMove(forCastling move: ChessMove) -> (from: Square, to: Square)? {
        guard self[move.from]?.kind == .king, abs(move.to.file - move.from.file) == 2,
              let from = Square(file: move.to.file > move.from.file ? 7 : 0, rank: move.from.rank),
              let to = Square(file: (move.from.file + move.to.file) / 2, rank: move.from.rank)
        else { return nil }
        return (from, to)
    }

    func enPassantVictim(of move: ChessMove) -> Square? {
        guard self[move.from]?.kind == .pawn, self[move.to] == nil, move.from.file != move.to.file else { return nil }
        return Square(file: move.to.file, rank: move.from.rank)
    }
}
