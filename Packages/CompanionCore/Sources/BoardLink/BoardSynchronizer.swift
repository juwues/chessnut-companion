import ChessDomain

/// Gleicht die Brettstellung mit der Partie ab. Felder in `status` sind Partiekoordinaten,
/// Felder in `leds` die des Bretts (bei gedrehtem Brett also gespiegelt).
///
/// Hier geht es um Zeit und Vorgeschichte. Was eine Stellung für sich bedeutet, steht in `BoardReading`.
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
    /// Danach liegt eine angehobene Figur wohl neben dem Brett, und alle falschen Felder leuchten wieder.
    private static let holdTime = Duration.seconds(10)
    /// So lange sagt das Brett, dass eine Figur nicht gebraucht wird.
    private static let surplusTime = Duration.seconds(3)
    /// So lange kann nach dem Turm noch der König kommen, bevor es ein Turmzug ist.
    private static let castlingTime = Duration.seconds(2)

    /// Wie weit Brett und aktuelle Stellung der Partie schon zusammengefunden haben.
    private enum Phase {
        /// Die Stellung wird erst aufgebaut. Kein Zug vom Brett zählt, und alle falschen Felder gelten gleich viel.
        case settingUp
        /// Nach Rücknahme oder neuer Partie zählt ein Zug erst, wenn das Brett einmal gepasst hat.
        case mustMatch
        /// Das Brett hinkt höchstens einen Zug hinterher, ein eigener Zug zählt sofort.
        case following
        case matched
    }

    /// Letzter Zug der Partie, den das Brett noch nicht zeigt.
    private struct Pending {
        let played: PlayedMove
        /// Das Brett zeigte ihn zumindest kurz; nur dann darf direkt die Antwort folgen.
        var isSeen: Bool
        var move: ChessMove { played.move }
    }

    private var leds = LEDPattern.off
    private var game: ChessGame?
    private var playerSide: Side?

    private var raw: Placement?
    private var lastChange: ContinuousClock.Instant?
    private var settleDeadline: ContinuousClock.Instant?
    private var restDeadline: ContinuousClock.Instant?
    private var handDeadline: ContinuousClock.Instant?

    private var phase = Phase.following
    private var pending: Pending?
    /// Zug, den das Brett gerade gemeldet hat und der noch nicht in der Partie steht.
    private var reported: ChessMove?
    /// Es stimmte schon mehr nicht, als ein Zug erklärt. Wer dann aufräumt, versucht keinen Zug.
    private var isTidying = false
    /// Der Spieler schaut sich die Stellung vor dem letzten Zug noch einmal an.
    private var isLookingBack = false
    /// Das Brett zeigte dabei diese oder die aktuelle Stellung. Nur dann kann es danach etwas zurückstellen.
    private var hasFollowedBack = false
    private var standIns = StandIns()
    private var hand = PiecesInHand()

    public init(settings: Settings = .init()) { self.settings = settings }

    /// Das Brett hat die aktuelle Stellung der Partie schon einmal gezeigt.
    public var hasMatched: Bool { phase == .matched }

    public var nextDeadline: ContinuousClock.Instant? {
        [settleDeadline, restDeadline, handDeadline].compactMap(\.self).min()
    }

    // MARK: - Neues von der Partie

    public mutating func update(game new: ChessGame, playerSide side: Side?, now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        let old = game
        game = new
        let sideChanged = playerSide != side
        playerSide = side
        isLookingBack = false

        if let old, old.startFEN == new.startFEN, old.uciMoves == new.uciMoves {
            guard sideChanged else { return settleDeadline == nil ? evaluate(now: now) : [] }
        } else {
            adoptHistory(from: old, to: new)
        }

        var outputs: [BoardSyncOutput] = []
        let cameFromBoard = pending?.isSeen == true
        if showsGame {
            // Bei einer Umwandlung kann noch der Bauer statt der Figur stehen.
            if pending?.move.promotion == nil { pending = nil } else { pending?.isSeen = true }
        }
        // Kam der Zug gerade vom Brett, ist nichts nachzuziehen, auch wenn die Antwort schon in der Hand liegt.
        if let pending, !cameFromBoard, phase != .settingUp {
            show(.executeOpponentMove(pending.move), guide(pending.played), into: &outputs)
        } else {
            endGuide(&outputs)
        }
        if settleDeadline == nil { outputs += evaluate(now: now) }
        return outputs
    }

    /// Solange der Spieler zurückschaut, darf auch das Brett die Stellung vor dem letzten Zug zeigen, und stellt er seinen eigenen Zug
    /// dazu zurück, nimmt er ihn zurück. Danach gehört der letzte Zug wieder aufs Brett. Endet mit der nächsten Änderung der Partie.
    public mutating func lookBack(_ isLookingBack: Bool, now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        guard isLookingBack != self.isLookingBack else { return [] }
        self.isLookingBack = isLookingBack
        hasFollowedBack = false
        return settleDeadline == nil ? evaluate(now: now) : []
    }

    private mutating func adoptHistory(from old: ChessGame?, to new: ChessGame) {
        let newMoves = new.moves.map(\.move)
        let oldMoves = old?.moves.map(\.move) ?? []
        let sameStart = old?.startFEN == new.startFEN
        let isExtension = sameStart && newMoves.starts(with: oldMoves)
        let isTakeback = sameStart && oldMoves.starts(with: newMoves)

        if isExtension {
            for move in newMoves.dropFirst(oldMoves.count) { standIns.play(move) }
        } else if isTakeback {
            for move in oldMoves.dropFirst(newMoves.count).reversed() { standIns.takeBack(move) }
        } else {
            standIns = StandIns(resuming: newMoves)
        }

        if phase != .settingUp { phase = old == nil || isExtension ? .following : .mustMatch }
        let isReported = isExtension && newMoves.count == oldMoves.count + 1 && reported == newMoves.last
        pending = isTakeback ? nil : new.lastMove.map { Pending(played: $0, isSeen: isReported) }
        reported = nil
    }

    // MARK: - Neues vom Brett

    public mutating func board(_ placement: Placement, now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        // Das Brett sendet fortlaufend; nur Änderungen starten die Ruhezeit neu.
        guard placement != raw else { return [] }
        raw = placement
        lastChange = now
        settleDeadline = now + Self.settleTime
        restDeadline = nil
        handDeadline = nil
        if showsGame { pending?.isSeen = true }
        return []
    }

    public mutating func tick(now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        var due = false
        if let deadline = settleDeadline, deadline <= now { settleDeadline = nil; due = true }
        if let deadline = restDeadline, deadline <= now { restDeadline = nil; due = true }
        if let deadline = handDeadline, deadline <= now {
            if case .placing(_, _, on: nil) = status { hand.putAside() } else { hand.putAllAside() }
            due = true
        }
        return due && settleDeadline == nil ? evaluate(now: now) : []
    }

    /// Die Stellung wird erst aufgebaut, bis sie einmal steht.
    public mutating func beginSetup() { phase = .settingUp }

    public mutating func reset() -> [BoardSyncOutput] {
        raw = nil
        lastChange = nil
        settleDeadline = nil
        restDeadline = nil
        handDeadline = nil
        hand = PiecesInHand()
        pending?.isSeen = false
        if phase == .matched { phase = .following }
        reported = nil
        var outputs: [BoardSyncOutput] = []
        show(.inSync, [], into: &outputs)
        return outputs
    }

    // MARK: - Auswertung der ruhenden Stellung

    private mutating func evaluate(now: ContinuousClock.Instant) -> [BoardSyncOutput] {
        guard let game, let lastChange, let raw else { return [] }
        handDeadline = nil
        hand.follow(raw)
        // Während der Partie ist eine Figur in der Hand ein Zug, erst beim Berichtigen braucht sie Hilfe.
        if !isCorrecting { hand.putAllAside() }
        detectRotation(game)
        guard let board = logicalBoard else { return [] }
        let reading = BoardReading(board: board, game: game, standIns: standIns)
        let isRested = lastChange + Self.restTime <= now
        var outputs: [BoardSyncOutput] = []

        if acceptGame(reading, isRested, &outputs) {
            hasFollowedBack = true
            return outputs
        }
        passSeenMove(&outputs)
        if isLookingBack, let reply = game.lastMove, shows(board, before: [reply]) {
            hasFollowedBack = true
            pending = Pending(played: reply, isSeen: false)
            show(.inSync, [], into: &outputs)
            return outputs
        }
        if isTakenBack(board, game) || isTakenBackWithReply(board, game) {
            show(.inSync, [], into: &outputs)
            outputs.append(.takeBack)
            return outputs
        }
        if let finding = lateCastling(board, game) {
            if case .move(let castling) = finding {
                show(.inSync, [], into: &outputs)
                outputs += [.takeBack, .playerMove(castling)]
            } else {
                follow(finding, isRested, now: now, &outputs)
            }
            return outputs
        }
        if canMove(in: game) {
            // Die Partie kennt den gemeldeten Zug noch nicht.
            if reported != nil { return outputs }
            if let finding = reading.finding(hasMatched: phase == .matched, isShared: playerSide == nil),
               !isBroughtBack(finding, reading) {
                follow(finding, isRested, now: now, &outputs)
                return outputs
            }
        }
        correct(reading, isRested, &outputs)
        return outputs
    }

    /// Es stimmt etwas nicht, und das Brett zeigt es schon. Nach der Partie räumt man nur noch ab.
    private var isCorrecting: Bool {
        guard game?.isOver != true else { return false }
        return switch status {
        case .mismatch, .forbiddenMove, .placing: true
        case .inSync, .lifted, .executeOpponentMove: phase == .settingUp
        }
    }

    /// Beim Berichtigen fehlt nur noch die Figur in der Hand. Ihr Feld geht vor, solange nicht ihre Zielfelder leuchten.
    private func isBroughtBack(_ finding: BoardReading.Finding, _ reading: BoardReading) -> Bool {
        guard isCorrecting, hand.latest != nil, case .lifted(let square, let targets) = finding, reading.wrongSquares == [square] else { return false }
        return targets.isEmpty || !settings.showLegalTargets
    }

    /// Zeigt das Brett die Partie? `true` auch, solange nur noch offen ist, ob der Bauer als Dame stehen bleibt.
    private mutating func acceptGame(_ reading: BoardReading, _ isRested: Bool, _ outputs: inout [BoardSyncOutput]) -> Bool {
        if !reading.isMatch {
            guard let move = pending?.move, move.promotion != nil else { return false }
            let withPawn = standIns.adding(move.to)
            guard withPawn.matches(reading.board, reading.game.placement) else { return false }
            guard isRested else {
                waitForRest()
                return true
            }
            standIns = withPawn
        }
        pending = nil
        phase = .matched
        isTidying = false
        reported = nil
        show(.inSync, [], into: &outputs)
        return true
    }

    /// Stand der letzte Zug schon kurz auf dem Brett, gehört alles Weitere zum nächsten.
    private mutating func passSeenMove(_ outputs: inout [BoardSyncOutput]) {
        guard pending?.isSeen == true else { return }
        pending = nil
        if phase != .settingUp { phase = .matched }
        endGuide(&outputs)
    }

    /// Das Brett zeigte den letzten Zug schon und steht jetzt wieder wie davor. Es muss ein Zug sein, den hier ein Mensch gemacht hat.
    private func isTakenBack(_ board: Placement, _ game: ChessGame) -> Bool {
        guard allowsTakeBack, phase == .matched, !game.isOver, let last = game.lastMove,
              playerSide == nil || playerSide == last.side else { return false }
        return shows(board, before: [last])
    }

    /// Beim Zurückschauen steht auch der eigene Zug davor wieder zurück.
    private func isTakenBackWithReply(_ board: Placement, _ game: ChessGame) -> Bool {
        guard allowsTakeBack, isLookingBack, hasFollowedBack, !game.isOver, game.moves.count >= 2 else { return false }
        return shows(board, before: Array(game.moves.suffix(2)))
    }

    /// Zeigt das Brett die Stellung, bevor diese letzten Züge der Partie gespielt wurden?
    private func shows(_ board: Placement, before moves: [PlayedMove]) -> Bool {
        guard let first = moves.first, let before = Placement(fen: first.fenBefore) else { return false }
        var standIns = standIns
        for played in moves.reversed() { standIns.takeBack(played.move) }
        return standIns.matches(board, before)
    }

    /// Der Turmzug steht schon in der Partie, und jetzt kommt der König dazu. Gegen den Computer kann auch dessen Antwort
    /// schon in der Partie stehen, solange sie auf dem Brett fehlt.
    private func lateCastling(_ board: Placement, _ game: ChessGame) -> BoardReading.Finding? {
        guard allowsTakeBack, phase == .matched || phase == .following, !game.isOver else { return nil }
        var earlier = game, standIns = standIns
        if let playerSide, let reply = earlier.lastMove, reply.side != playerSide {
            earlier.undo()
            standIns.takeBack(reply.move)
        }
        guard let rook = earlier.lastMove else { return nil }
        earlier.undo()
        standIns.takeBack(rook.move)
        return BoardReading(board: board, game: earlier, standIns: standIns).castling(completing: rook.move)
    }

    private func canMove(in game: ChessGame) -> Bool {
        guard pending == nil, !game.isOver, playerSide == nil || playerSide == game.sideToMove else { return false }
        return phase == .following || phase == .matched
    }

    private mutating func follow(_ finding: BoardReading.Finding, _ isRested: Bool, now: ContinuousClock.Instant, _ outputs: inout [BoardSyncOutput]) {
        switch finding {
        case .move(let move): report(move, into: &outputs)
        case .rookBesideKing(let move):
            guard let lastChange, lastChange + Self.castlingTime <= now else {
                show(.inSync, [], into: &outputs)
                restDeadline = lastChange.map { $0 + Self.castlingTime }
                return
            }
            report(move, into: &outputs)
        case .promotionWithPawn(let move):
            guard isRested else { return waitForRest() }
            standIns.insert(move.to)
            report(move, into: &outputs)
        case .unfinished(let squares):
            guard isRested else { return waitForRest() }
            show(.mismatch(squares), Set(squares), into: &outputs)
        case .lifted(let square, let targets):
            show(.lifted(square, targets: targets), settings.showLegalTargets ? Set(targets) : [], into: &outputs)
        case .victimLifted:
            // Noch nichts anzuzeigen.
            show(.inSync, [], into: &outputs)
        }
    }

    /// Führt das Brett zurück zur Partie: erst der ausstehende Zug, dann die Figur in der Hand, sonst alle falschen Felder.
    /// Beim Aufbauen kommt die Figur in der Hand zuerst.
    private mutating func correct(_ reading: BoardReading, _ isRested: Bool, _ outputs: inout [BoardSyncOutput]) {
        let wrong = reading.wrongSquares
        let isOnlyReply = pending.map { Set(wrong).isSubset(of: affectedSquares($0.played)) } ?? false
        if let lifted = hand.latest, let lastChange, phase == .settingUp || !isOnlyReply {
            let origin = isFlipped ? lifted.origin.rotated : lifted.origin
            let goal = reading.goal(of: lifted.piece, from: origin)
            handDeadline = lastChange + (goal == nil ? Self.surplusTime : Self.holdTime)
            show(.placing(lifted.piece, from: origin, on: goal), goal.map { [$0] } ?? [], into: &outputs)
        } else if let pending, !isRested && phase != .settingUp || isOnlyReply {
            show(.executeOpponentMove(pending.move), guide(pending.played), into: &outputs)
            if !isRested { waitForRest() }
        } else if game?.isOver == true {
            // Jetzt räumt man ab oder stellt neu auf, daran ist nichts zu berichtigen.
            show(.inSync, [], into: &outputs)
        } else {
            // Ein neuer Hinweis wartet die Ruhezeit ab, ein vorhandener folgt gleich.
            if isRested || isCorrecting { show(fault(in: reading), Set(wrong), into: &outputs) }
            if !isRested, phase != .settingUp { waitForRest() }
        }
    }

    private mutating func fault(in reading: BoardReading) -> BoardSyncStatus {
        let wrong = reading.wrongSquares
        // Beim Zurückschauen stellt man eigene Figuren zurück, das ist kein Zugversuch.
        // Das Bild einer Rochade entsteht nicht zufällig, auch wenn sie in Etappen kam oder das Brett vorher nie zur Ruhe.
        let isAttempt = wrong.count == 4 ? phase == .matched || phase == .following : phase == .matched && !isTidying
        if isAttempt, pending == nil, !isLookingBack, let move = reading.forbiddenMove(by: playerSide) {
            return .forbiddenMove(move, squares: wrong)
        }
        if reading.isDisordered { isTidying = true }
        return .mismatch(wrong)
    }

    private mutating func waitForRest() { restDeadline = lastChange.map { $0 + Self.restTime } }

    private mutating func report(_ move: ChessMove, into outputs: inout [BoardSyncOutput]) {
        reported = move
        show(.inSync, [], into: &outputs)
        outputs.append(.playerMove(move))
    }

    private mutating func endGuide(_ outputs: inout [BoardSyncOutput]) {
        if case .executeOpponentMove = status { show(.inSync, [], into: &outputs) }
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

    private func affectedSquares(_ played: PlayedMove) -> Set<Square> {
        guard let before = Placement(fen: played.fenBefore), let after = Placement(fen: played.fenAfter) else {
            return [played.move.from, played.move.to]
        }
        return Set(before.differences(to: after))
    }

    /// Start und Ziel, bei Rochade auch die Turmfelder, bei En passant auch der geschlagene Bauer.
    private func guide(_ played: PlayedMove) -> Set<Square> { affectedSquares(played).union([played.move.from, played.move.to]) }

    // MARK: - Drehung

    private var logicalBoard: Placement? {
        raw.map { isFlipped ? $0.rotated : $0 }
    }

    /// Das Brett zeigt gerade die Partie, vielleicht nur im Vorbeigehen.
    private var showsGame: Bool {
        guard let game, let logicalBoard else { return false }
        return standIns.matches(logicalBoard, game.placement)
    }

    private mutating func detectRotation(_ game: ChessGame) {
        guard let board = logicalBoard else { return }
        let turned = board.rotated
        let target = game.placement
        var candidates = [target]
        if pending != nil { candidates.append(Placement(fen: game.fen(atPly: game.moves.count - 1)) ?? target) }

        let direct = candidates.map { standIns.differences(board, $0).count }.min() ?? 64
        let other = candidates.map { standIns.differences(turned, $0).count }.min() ?? 64
        // Auch beim Aufbauen erkennen, wenn noch einzelne Figuren fehlen.
        if direct > 0, other == 0 || (other <= 4 && direct >= other + 8) { isFlipped.toggle() }
    }
}
