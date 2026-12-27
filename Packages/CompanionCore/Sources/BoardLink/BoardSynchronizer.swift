import ChessDomain

/// Gleicht die Brettstellung mit der Partie ab. Felder in `status` sind Partiekoordinaten,
/// Felder in `leds` die des Bretts (bei gedrehtem Brett also gespiegelt).
public struct BoardSynchronizer: Sendable {
    public struct Settings: Sendable, Hashable {
        public var showLegalTargets: Bool
        public init(showLegalTargets: Bool = false) { self.showLegalTargets = showLegalTargets }
    }

    public var settings: Settings
    /// Zurückstellen nimmt den letzten Zug zurück. Sonst gilt es als Abweichung.
    public var allowsTakeBack = false
    public private(set) var status: BoardSyncStatus = .inSync
    public private(set) var isFlipped = false

    private static let settleTime = Duration.milliseconds(300)
    private static let restTime = Duration.milliseconds(1500)

    private var leds = LEDPattern.off
    private var game: ChessGame?
    private var playerSide: Side?

    private var raw: Placement?
    private var lastChange: ContinuousClock.Instant?
    private var settleDeadline: ContinuousClock.Instant?
    private var restDeadline: ContinuousClock.Instant?

    /// Letzter Zug der Partie, den das Brett noch nicht zeigt.
    private var pending: PlayedMove?
    /// Das Brett zeigte den ausstehenden Zug zumindest kurz; nur dann darf direkt die Antwort folgen.
    private var pendingSeen = false
    /// Nach Rücknahme oder neuer Partie zählt ein Zug erst, wenn das Brett einmal gepasst hat.
    private var mustSync = false
    private var seenInSync = false
    private var isSettingUp = false
    /// Zug, den das Brett gerade gemeldet hat und der noch nicht in der Partie steht.
    private var reported: ChessMove?
    /// Felder, auf denen ein Bauer als Umwandlungsfigur gilt.
    private var standIns: Set<Square> = []

    public init(settings: Settings = .init()) { self.settings = settings }

    /// Das Brett hat die aktuelle Stellung der Partie schon einmal gezeigt.
    public var hasMatched: Bool { seenInSync }

    public var nextDeadline: ContinuousClock.Instant? {
        [settleDeadline, restDeadline].compactMap(\.self).min()
    }

    public mutating func update(game new: ChessGame, playerSide side: Side?, now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        let old = game
        game = new
        let sideChanged = playerSide != side
        playerSide = side

        if let old, old.startFEN == new.startFEN, old.uciMoves == new.uciMoves {
            guard sideChanged else { return settleDeadline == nil ? evaluate(now: now) : [] }
        } else {
            adoptHistory(from: old, to: new)
        }

        var outputs: [BoardSyncOutput] = []
        let cameFromBoard = pending != nil && pendingSeen
        if let pending, let board = logicalBoard, matches(board, new.placement, standIns) {
            pendingSeen = true
            if pending.move.promotion == nil { self.pending = nil }
        }
        // Kam der Zug gerade vom Brett, ist nichts nachzuziehen, auch wenn die Antwort schon in der Hand liegt.
        if let pending, !cameFromBoard, !isSettingUp {
            show(.executeOpponentMove(pending.move), guide(pending), into: &outputs)
        } else if case .executeOpponentMove = status {
            show(.inSync, [], into: &outputs)
        }
        if settleDeadline == nil { outputs += evaluate(now: now) }
        return outputs
    }

    private mutating func adoptHistory(from old: ChessGame?, to new: ChessGame) {
        let newMoves = new.moves.map(\.move)
        let oldMoves = old?.moves.map(\.move) ?? []
        let sameStart = old?.startFEN == new.startFEN
        let isExtension = sameStart && newMoves.starts(with: oldMoves)
        let isTakeback = sameStart && oldMoves.starts(with: newMoves)

        if isExtension {
            for move in newMoves.dropFirst(oldMoves.count) { standIns = Self.moved(standIns, by: move) }
        } else if isTakeback {
            for move in oldMoves.dropFirst(newMoves.count).reversed() { standIns = Self.takenBack(standIns, move) }
        } else {
            // Wird eine Partie fortgesetzt, darf für jede frühere Umwandlung weiter ein Bauer stehen.
            // Für den letzten Zug gilt das erst nach der Ruhezeit, siehe `evaluate`.
            standIns = []
            for (index, move) in newMoves.enumerated() {
                standIns = Self.moved(standIns, by: move)
                if move.promotion != nil, index < newMoves.count - 1 { standIns.insert(move.to) }
            }
        }

        mustSync = old != nil && !isExtension
        pending = isTakeback ? nil : new.lastMove
        pendingSeen = isExtension && newMoves.count == oldMoves.count + 1 && reported == newMoves.last
        seenInSync = false
        reported = nil
    }

    public mutating func board(_ placement: Placement, now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        // Das Brett sendet fortlaufend; nur Änderungen starten die Ruhezeit neu.
        guard placement != raw else { return [] }
        raw = placement
        lastChange = now
        settleDeadline = now + Self.settleTime
        restDeadline = nil
        if pending != nil, let game, let board = logicalBoard, matches(board, game.placement, standIns) {
            pendingSeen = true
        }
        return []
    }

    public mutating func tick(now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        var due = false
        if let deadline = settleDeadline, deadline <= now { settleDeadline = nil; due = true }
        if let deadline = restDeadline, deadline <= now { restDeadline = nil; due = true }
        return due && settleDeadline == nil ? evaluate(now: now) : []
    }

    /// Die Stellung wird erst aufgebaut. Bis sie einmal steht, zählt kein Zug vom Brett, und alle falschen Felder gelten gleich viel.
    public mutating func beginSetup() { isSettingUp = true }

    public mutating func reset() -> [BoardSyncOutput] {
        raw = nil
        lastChange = nil
        settleDeadline = nil
        restDeadline = nil
        pendingSeen = false
        seenInSync = false
        reported = nil
        var outputs: [BoardSyncOutput] = []
        show(.inSync, [], into: &outputs)
        return outputs
    }

    // MARK: - Auswertung der ruhenden Stellung

    private mutating func evaluate(now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        guard let game, raw != nil, let lastChange else { return [] }
        detectRotation(game)
        guard let board = logicalBoard else { return [] }
        let rested = lastChange + Self.restTime <= now
        let target = game.placement
        var outputs: [BoardSyncOutput] = []

        if matches(board, target, standIns) {
            inSync(&outputs)
            return outputs
        }
        if let move = pending, move.move.promotion != nil {
            let withStandIn = standIns.union([move.move.to])
            if matches(board, target, withStandIn) {
                if rested {
                    standIns = withStandIn
                    inSync(&outputs)
                } else {
                    restDeadline = lastChange + Self.restTime
                }
                return outputs
            }
        }
        if pending != nil, pendingSeen {
            pending = nil
            seenInSync = true
            mustSync = false
            if case .executeOpponentMove = status { show(.inSync, [], into: &outputs) }
        }
        if isTakenBack(board, game) {
            show(.inSync, [], into: &outputs)
            outputs.append(.takeBack)
            return outputs
        }

        let isUsersTurn = pending == nil && (playerSide == nil || playerSide == game.sideToMove)
        var missingIsFine = false
        if isUsersTurn, !mustSync, !isSettingUp, !game.isOver {
            if reported != nil { return outputs }
            let legal = game.legalMoves
            for move in legal {
                guard let result = Self.placement(after: move, in: game) else { continue }
                var expected = Self.moved(standIns, by: move)
                if matches(board, result, expected) {
                    report(move, into: &outputs)
                    return outputs
                }
                if move.promotion == .queen {
                    expected.insert(move.to)
                    if matches(board, result, expected) {
                        if rested {
                            standIns.insert(move.to)
                            report(move, into: &outputs)
                        } else {
                            restDeadline = lastChange + Self.restTime
                        }
                        return outputs
                    }
                }
            }
            // Die Figur in der Hand geht vor: Könnte der Gegner auf einem ihrer Zielfelder schlagen, sähe ihr leeres Feld
            // sonst so aus, als hätte sie dorthin gezogen und würde gerade geschlagen.
            let inHand = seenInSync ? lift(board, game, legal, standIns) : nil
            if playerSide == nil, seenInSync, inHand == nil, let move = answeredMove(board, game, legal) {
                report(move, into: &outputs)
                return outputs
            }
            if let open = unfinishedSquares(board, game, legal) {
                if rested {
                    show(.mismatch(open.sorted()), Set(open), into: &outputs)
                } else {
                    restDeadline = lastChange + Self.restTime
                }
                return outputs
            }
            if let inHand {
                if case .piece(let square) = inHand {
                    let targets = Set(legal.filter { $0.from == square }.map(\.to)).sorted()
                    show(.lifted(square, targets: targets), settings.showLegalTargets ? Set(targets) : [], into: &outputs)
                    return outputs
                }
                // Erst die geschlagene Figur abgehoben: noch nichts anzuzeigen.
                missingIsFine = true
                show(.inSync, [], into: &outputs)
            }
        }

        let wrong = differences(board, target, standIns)
        if let pending, !rested && !isSettingUp || Set(wrong).isSubset(of: affectedSquares(pending, game)) {
            show(.executeOpponentMove(pending.move), guide(pending), into: &outputs)
            if !rested { restDeadline = lastChange + Self.restTime }
        } else if missingIsFine {
            return outputs
        } else if rested || isSettingUp {
            show(.mismatch(wrong), Set(wrong), into: &outputs)
        } else {
            if case .mismatch = status { show(.mismatch(wrong), Set(wrong), into: &outputs) }
            restDeadline = lastChange + Self.restTime
        }
        return outputs
    }

    private mutating func inSync(_ outputs: inout [BoardSyncOutput]) {
        pending = nil
        pendingSeen = false
        mustSync = false
        isSettingUp = false
        seenInSync = true
        reported = nil
        show(.inSync, [], into: &outputs)
    }

    private mutating func report(_ move: ChessMove, into outputs: inout [BoardSyncOutput]) {
        reported = move
        show(.inSync, [], into: &outputs)
        outputs.append(.playerMove(move))
    }

    private mutating func show(_ newStatus: BoardSyncStatus, _ squares: Set<Square>, into outputs: inout [BoardSyncOutput]) {
        if newStatus != status {
            status = newStatus
            outputs.append(.status(newStatus))
        }
        let pattern = LEDPattern(isFlipped ? Set(squares.map(\.rotated)) : squares)
        if pattern != leds {
            leds = pattern
            outputs.append(.leds(pattern))
        }
    }

    // MARK: - Drehung

    private var logicalBoard: Placement? {
        raw.map { isFlipped ? $0.rotated : $0 }
    }

    private mutating func detectRotation(_ game: ChessGame) {
        guard let board = logicalBoard else { return }
        let turned = board.rotated
        let target = game.placement
        var candidates = [target]
        if pending != nil { candidates.append(Placement(fen: game.fen(atPly: game.moves.count - 1)) ?? target) }

        let direct = candidates.map { differences(board, $0, standIns).count }.min() ?? 64
        let other = candidates.map { differences(turned, $0, standIns).count }.min() ?? 64
        // Auch beim Aufbauen erkennen, wenn noch einzelne Figuren fehlen.
        if direct > 0, other == 0 || (other <= 4 && direct >= other + 8) { isFlipped.toggle() }
    }

    // MARK: - Hilfen

    private func differences(_ board: Placement, _ target: Placement, _ standIns: Set<Square>) -> [Square] {
        board.differences(to: target).filter { square in
            guard standIns.contains(square), let expected = target[square] else { return true }
            return board[square] != Piece(expected.side, .pawn)
        }
    }

    private func matches(_ board: Placement, _ target: Placement, _ standIns: Set<Square>) -> Bool {
        differences(board, target, standIns).isEmpty
    }

    private static func moved(_ standIns: Set<Square>, by move: ChessMove) -> Set<Square> {
        var result = standIns
        // Bei einer Umwandlung ist das Zielfeld gegebenenfalls schon vorgemerkt.
        guard move.promotion == nil else { return result }
        if result.remove(move.from) != nil { result.insert(move.to) } else { result.remove(move.to) }
        return result
    }

    private static func takenBack(_ standIns: Set<Square>, _ move: ChessMove) -> Set<Square> {
        var result = standIns
        if result.remove(move.to) != nil, move.promotion == nil { result.insert(move.from) }
        return result
    }

    /// Das Brett zeigte den letzten Zug schon und steht jetzt wieder wie davor. Es muss ein Zug sein, den hier ein Mensch gemacht hat.
    private func isTakenBack(_ board: Placement, _ game: ChessGame) -> Bool {
        guard allowsTakeBack, seenInSync, !isSettingUp, !game.isOver, let last = game.lastMove,
              playerSide == nil || playerSide == last.side, let before = Placement(fen: last.fenBefore) else { return false }
        return matches(board, before, Self.takenBack(standIns, last.move))
    }

    private static func placement(after move: ChessMove, in game: ChessGame) -> Placement? {
        var copy = game
        return (try? copy.play(move)) == nil ? nil : copy.placement
    }

    private func affectedSquares(_ played: PlayedMove, _ game: ChessGame) -> Set<Square> {
        guard let before = Placement(fen: played.fenBefore), let after = Placement(fen: played.fenAfter) else {
            return [played.move.from, played.move.to]
        }
        return Set(before.differences(to: after))
    }

    /// Start und Ziel, bei Rochade auch die Turmfelder, bei En passant auch der geschlagene Bauer.
    private func guide(_ played: PlayedMove) -> Set<Square> {
        guard let game else { return [played.move.from, played.move.to] }
        return affectedSquares(played, game).union([played.move.from, played.move.to])
    }

    private func rookMove(forCastling move: ChessMove, _ placement: Placement) -> (from: Square, to: Square)? {
        guard placement[move.from]?.kind == .king, abs(move.to.file - move.from.file) == 2,
              let from = Square(file: move.to.file > move.from.file ? 7 : 0, rank: move.from.rank),
              let to = Square(file: (move.from.file + move.to.file) / 2, rank: move.from.rank)
        else { return nil }
        return (from, to)
    }

    /// Halb ausgeführte Rochade oder En passant: die Felder, an denen noch etwas zu tun ist.
    private func unfinishedSquares(_ board: Placement, _ game: ChessGame, _ legal: [ChessMove]) -> [Square]? {
        let current = game.placement
        for move in legal {
            var half = current
            half[move.to] = half[move.from]
            half[move.from] = nil
            if let rook = rookMove(forCastling: move, current) {
                if matches(board, half, standIns) { return [rook.from, rook.to] }
                half[rook.from] = nil
                if matches(board, half, standIns) { return [rook.from, rook.to] }
            } else if current[move.from]?.kind == .pawn, current[move.to] == nil, move.from.file != move.to.file,
                      let victim = Square(file: move.to.file, rank: move.from.rank), matches(board, half, standIns) {
                return [victim]
            }
        }
        return nil
    }

    /// Zu zweit: Der Zug steht schon, und die Antwort ist ausgeführt oder in der Hand. Gemeldet wird erst nur der Zug,
    /// die Antwort folgt beim nächsten Abgleich. `nil`, wenn mehrere Züge infrage kommen.
    private func answeredMove(_ board: Placement, _ game: ChessGame, _ legal: [ChessMove]) -> ChessMove? {
        let candidates = legal.filter { move in
            var next = game
            guard (try? next.play(move)) != nil else { return false }
            let standIns = Self.moved(standIns, by: move)
            // Mehr als vier Felder ändert kein einzelner Zug. Das erspart fast immer die Suche nach Antworten.
            guard differences(board, next.placement, standIns).count <= 4 else { return false }
            let answers = next.legalMoves
            return lift(board, next, answers, standIns) != nil || answers.contains { answer in
                Self.placement(after: answer, in: next).map { matches(board, $0, Self.moved(standIns, by: answer)) } ?? false
            }
        }
        return candidates.count == 1 ? candidates[0] : nil
    }

    private enum Lift {
        case piece(Square)
        case victimOnly
    }

    /// Nur Figuren fehlen, und ein legaler Zug erklärt das.
    private func lift(_ board: Placement, _ game: ChessGame, _ legal: [ChessMove], _ standIns: Set<Square>) -> Lift? {
        let current = game.placement
        let missing = differences(board, current, standIns)
        guard missing.allSatisfy({ board[$0] == nil }) else { return nil }
        let own = missing.filter { current[$0]?.side == game.sideToMove }
        let others = missing.filter { current[$0]?.side != game.sideToMove }
        guard others.count <= 1 else { return nil }

        func victim(of move: ChessMove) -> Square? {
            if current[move.to] != nil { return move.to }
            guard current[move.from]?.kind == .pawn, move.from.file != move.to.file else { return nil }
            return Square(file: move.to.file, rank: move.from.rank)
        }

        if own.isEmpty {
            return legal.contains { victim(of: $0) == others.first } ? .victimOnly : nil
        }
        if own.count == 1 {
            if let other = others.first, !legal.contains(where: { $0.from == own[0] && victim(of: $0) == other }) { return nil }
            return .piece(own[0])
        }
        // Bei der Rochade dürfen König und Turm zugleich in der Hand sein.
        guard own.count == 2, others.isEmpty else { return nil }
        for move in legal {
            if let rook = rookMove(forCastling: move, current), Set(own) == [move.from, rook.from] {
                return .piece(move.from)
            }
        }
        return nil
    }
}

extension Square {
    /// Dasselbe Feld bei um 180° gedrehtem Brett.
    public var rotated: Square { Square.allCases[63 - index] }
}

extension Placement {
    public var rotated: Placement {
        var result = Placement.empty
        for (square, piece) in pieces { result[square.rotated] = piece }
        return result
    }
}
