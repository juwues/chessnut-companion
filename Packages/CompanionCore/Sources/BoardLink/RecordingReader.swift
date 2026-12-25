import ChessDomain

/// Aus den Stellungen einer Aufzeichnung erkannte Partie.
public struct RecordedGame: Hashable, Sendable {
    public var startFEN: String
    public var moves: [ChessMove]
    /// Danach wurde weitergespielt, aber kein legaler Zug passt mehr.
    public var isCutShort: Bool
}

extension BoardRecording {
    /// Sucht die legalen Zugfolgen hinter den Stellungen. Wer die Figuren neu aufstellt, ohne zu speichern,
    /// hat mehrere Partien in einer Aufzeichnung.
    public func games() -> [RecordedGame] {
        // Fehlt eine Ersatzdame, bleibt der Bauer auf der letzten Reihe stehen und gilt als Dame.
        var placements = self.placements.map(\.promotingStrandedPawns)
        guard let first = placements.first else { return [] }

        let turned = Placement.start.rotated
        let isStartKnown = placements.contains { $0 == .start || $0 == turned } || first.isNearly(.start) || first.isNearly(turned)
        if isStartKnown {
            let direct = placements.count { $0 == .start }, rotated = placements.count { $0 == turned }
            if rotated > direct || (rotated == direct && first.isNearly(turned)) { placements = placements.map(\.rotated) }
        }

        let starts = placements.indices.filter { placements[$0] == .start }
        var games: [RecordedGame] = []
        // Vor der ersten Grundstellung liegt der Aufbau oder eine Partie, deren Anfang das Brett nicht festgehalten hat.
        let lead = placements[..<(starts.first ?? placements.count)]
        if !lead.isEmpty {
            let endsAtStart = !starts.isEmpty
            if placements[0].isNearly(.start) {
                games.append(MoveSearch.run(ChessGame(), Array(lead), endsAtStart: endsAtStart))
            } else {
                games += Self.gameFromUnknownStart(Array(lead), mayBeRotated: !isStartKnown, endsAtStart: endsAtStart)
            }
        }
        for (index, start) in starts.enumerated() {
            let isLast = index == starts.count - 1
            let end = isLast ? placements.count : starts[index + 1]
            games.append(MoveSearch.run(ChessGame(), Array(placements[start..<end]), endsAtStart: !isLast))
        }
        // Ein, zwei Züge und zurück auf Anfang sind ein Fehlstart, solange es daneben eine richtige Partie gibt.
        let hasRealGame = games.contains { $0.moves.count >= 4 }
        return games.filter { $0.moves.count >= (hasRealGame ? 4 : 1) }
    }

    /// Wer am Zug ist und wie herum das Brett steht, zeigt sich daran, welche Annahme am weitesten trägt.
    private static func gameFromUnknownStart(_ placements: [Placement], mayBeRotated: Bool, endsAtStart: Bool) -> [RecordedGame] {
        let views = mayBeRotated ? [placements, placements.map(\.rotated)] : [placements]
        let found = views.flatMap { view in
            Side.allCases.compactMap { side in
                view[0].game(sideToMove: side).map { MoveSearch.run($0, view, endsAtStart: endsAtStart) }
            }
        }
        // Bei Gleichstand gewinnt die erste Annahme: Weiß am Zug, Brett richtig herum.
        return found.reduce(nil as RecordedGame?) { best, next in next.moves.count > (best?.moves.count ?? 0) ? next : best }.map { [$0] } ?? []
    }
}

/// Verfolgt alle Zugfolgen, die zu den bisherigen Stellungen passen. Eine geschobene Figur erzeugt auf jedem
/// Zwischenfeld einen scheinbaren Zug. Solche Irrwege enden von selbst, weil die Antwort nicht mehr passt.
private struct MoveSearch {
    private struct Node {
        var game: ChessGame
        var parent: Int?
        var placement: Placement
        var depth: Int { game.moves.count }
        /// Zuletzt stand diese Stellung genau so auf dem Brett.
        var lastSeen: Int?
        /// Halbzüge, die danach noch folgten.
        var followers = 0
    }

    private struct Step { var node: Int; var move: ChessMove }

    private var nodes: [Node] = []
    private var byPlacement: [UInt64: [Int]] = [:]
    /// Tiefster Knoten je Stellung samt Zugrecht.
    private var byPosition: [String: Int] = [:]
    private var steps: [UInt64: [Step]] = [:]

    static func run(_ start: ChessGame, _ placements: [Placement], endsAtStart: Bool) -> RecordedGame {
        var search = MoveSearch()
        search.add(start, parent: nil)
        for (index, placement) in placements.enumerated() { search.visit(placement, at: index) }
        return search.result(placements, endsAtStart: endsAtStart)
    }

    private mutating func visit(_ placement: Placement, at index: Int) {
        let key = placement.zobrist
        follow(key, to: placement)
        // Der andere hält schon seine Figur in der Hand: Der Zug davor ist trotzdem fertig.
        for square in Square.allCases where placement[square] == nil {
            for side in Side.allCases {
                for kind in PieceKind.allCases {
                    let piece = Piece(side, kind), whole = key ^ Zobrist.value(piece, square)
                    guard steps[whole] != nil else { continue }
                    var complete = placement
                    complete[square] = piece
                    follow(whole, to: complete, nextMover: side)
                }
            }
        }
        for node in byPlacement[key] ?? [] where nodes[node].placement == placement { see(node, at: index) }
    }

    private mutating func follow(_ key: UInt64, to placement: Placement, nextMover: Side? = nil) {
        // Tiefere zuerst: Bei Zugwiederholung zählt die ganze Zugfolge, nicht die Abkürzung.
        for step in (steps[key] ?? []).sorted(by: { nodes[$0.node].depth > nodes[$1.node].depth }) {
            guard nextMover == nil || nodes[step.node].game.sideToMove != nextMover else { continue }
            var game = nodes[step.node].game
            guard (try? game.play(step.move)) != nil, game.placement == placement else { continue }
            add(game, parent: step.node)
        }
    }

    private mutating func add(_ game: ChessGame, parent: Int?) {
        let position = game.fen.split(separator: " ").prefix(4).joined(separator: " ")
        if let known = byPosition[position], nodes[known].depth >= game.moves.count { return }
        let index = nodes.count, placement = game.placement
        nodes.append(Node(game: game, parent: parent, placement: placement))
        byPosition[position] = index
        byPlacement[placement.zobrist, default: []].append(index)
        for move in game.legalMoves {
            steps[placement.after(move).zobrist, default: []].append(Step(node: index, move: move))
        }
    }

    private mutating func see(_ node: Int, at index: Int) {
        nodes[node].lastSeen = index
        var ancestor = nodes[node].parent
        while let current = ancestor {
            nodes[current].followers = max(nodes[current].followers, nodes[node].depth - nodes[current].depth)
            ancestor = nodes[current].parent
        }
    }

    // MARK: - Ergebnis

    private func result(_ placements: [Placement], endsAtStart: Bool) -> RecordedGame {
        // Ein einzelner zurückgenommener Zug zählt nicht. Führt der Weg weiter zurück, räumt jemand ab.
        let ends = nodes.filter { $0.lastSeen != nil && $0.followers <= 1 }
        guard let end = ends.max(by: { ($0.lastSeen ?? 0, $0.depth) < ($1.lastSeen ?? 0, $1.depth) }), let seen = end.lastSeen else {
            return RecordedGame(startFEN: nodes[0].game.startFEN, moves: [], isCutShort: false)
        }
        let rest = placements[seen...]
        var moves = end.game.moves
        let atHome = end.placement.piecesAtHome
        if endsAtStart || rest.contains(where: { $0.piecesAtHome >= atHome + 3 }) {
            // Beim Aufräumen wirkt die erste Figur, die heimkehrt, wie ein letzter Zug.
            while let last = moves.last, !last.isCapture, let after = Placement(fen: last.fenAfter),
                  after[last.move.to] == Placement.start[last.move.to] { moves.removeLast() }
        }
        return RecordedGame(startFEN: end.game.startFEN, moves: moves.map(\.move),
                            isCutShort: !end.game.isOver && Self.isPlayContinued(rest))
    }

    /// Beim Abräumen landen Figuren auf ihren Ausgangsfeldern oder neben dem Brett, Könige gern in der Mitte.
    private static func isPlayContinued(_ rest: ArraySlice<Placement>) -> Bool {
        let landings = zip(rest, rest.dropFirst()).reduce(0) { sum, pair in
            sum + pair.1.pieces.count { $0.piece.kind != .king && pair.0[$0.square] != $0.piece && Placement.start[$0.square] != $0.piece }
        }
        return landings >= 6
    }
}

// MARK: - Stellungen

private extension Placement {
    var promotingStrandedPawns: Placement {
        var result = self
        for (square, piece) in pieces where piece.kind == .pawn {
            if square.rank == (piece.side == .white ? 7 : 0) { result[square] = Piece(piece.side, .queen) }
        }
        return result
    }

    func isNearly(_ other: Placement) -> Bool { differences(to: other).count <= 4 }

    var piecesAtHome: Int { pieces.count { Placement.start[$0.square] == $0.piece } }

    /// Nur Geometrie, ohne die Partie weiterzuspielen: Das spart für jeden möglichen Zug eine Regelprüfung.
    func after(_ move: ChessMove) -> Placement {
        var result = self
        guard let piece = self[move.from] else { return result }
        result[move.from] = nil
        result[move.to] = move.promotion.map { Piece(piece.side, $0) } ?? piece
        if piece.kind == .pawn, move.from.file != move.to.file, self[move.to] == nil {
            if let passed = Square(file: move.to.file, rank: move.from.rank) { result[passed] = nil }
        }
        if piece.kind == .king, abs(move.to.file - move.from.file) == 2,
           let corner = Square(file: move.to.file > move.from.file ? 7 : 0, rank: move.from.rank),
           let beside = Square(file: (move.from.file + move.to.file) / 2, rank: move.from.rank) {
            result[beside] = result[corner]
            result[corner] = nil
        }
        return result
    }

    /// Partie ab dieser Stellung, wenn sie regelgerecht sein kann. Rochaderechte gelten, solange König und Turm zu Hause stehen.
    func game(sideToMove side: Side) -> ChessGame? {
        guard Side.allCases.allSatisfy({ side in pieces.count { $0.piece == Piece(side, .king) } == 1 }),
              !pieces.contains(where: { $0.piece.kind == .pawn && ($0.square.rank == 0 || $0.square.rank == 7) }) else { return nil }
        let rights = [("e1", "h1", "K"), ("e1", "a1", "Q"), ("e8", "h8", "k"), ("e8", "a8", "q")].filter { king, rook, _ in
            [king, rook].allSatisfy { name in Square(name).map { self[$0] == Placement.start[$0] } ?? false }
        }.map(\.2).joined()
        func full(_ side: Side) -> String { "\(fen) \(side == .white ? "w" : "b") \(rights.isEmpty ? "-" : rights) - 0 1" }
        // Wer nicht am Zug ist, darf nicht im Schach stehen.
        guard ChessGame(fen: full(side.opposite))?.checkedKing == nil else { return nil }
        return ChessGame(fen: full(side))
    }

    var zobrist: UInt64 { pieces.reduce(0) { $0 ^ Zobrist.value($1.piece, $1.square) } }
}

/// Feste Zufallszahl je Figur und Feld. So lässt sich eine Stellung mit einer Figur mehr ohne Neuberechnung nachschlagen.
private enum Zobrist {
    private static let table: [UInt64] = (0..<768).map { index in
        // SplitMix64
        var value = (UInt64(index) + 1) &* 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    static func value(_ piece: Piece, _ square: Square) -> UInt64 {
        let kind = switch piece.kind { case .pawn: 0; case .knight: 1; case .bishop: 2; case .rook: 3; case .queen: 4; case .king: 5 }
        return table[(piece.side == .white ? 0 : 6) * 64 + kind * 64 + square.index]
    }
}
