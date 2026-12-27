import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import LichessKit
import Observation

/// Steuert eine Partie gegen eine Engine, zwischen zwei Menschen oder online über Lichess. Bildschirm und Brett sind gleichberechtigte Eingaben.
@MainActor @Observable
public final class GameSession: Identifiable {
    public enum Phase: Equatable, Sendable {
        /// Fortgesetzt oder mitten in der Partie ein Brett verbunden: Es geht erst weiter, wenn die Stellung darauf steht.
        case settingUp
        /// Online: Der Stand von Lichess fehlt noch.
        case connecting
        /// Ein Mensch ist am Zug. Welcher, sagt `game.sideToMove`.
        case playerToMove
        case opponentThinking
        /// Der Live-Coach hat etwas zum letzten Zug gesagt, der Gegner wartet kurz.
        case coachInterrupts
        case opponentFailed(String)
        case over(GameOutcome)
        /// Online abgebrochen, bevor beide gezogen haben. Es gibt kein Ergebnis.
        case aborted
    }

    public private(set) var record: GameRecord
    public private(set) var game: ChessGame
    public private(set) var phase: Phase = .playerToMove {
        didSet {
            if phase != .coachInterrupts { opponentPause = nil }
            updateClock()
        }
    }
    /// So lange lässt der Gegner Zeit, auf den Live-Coach zu reagieren. `nil`, wenn er nicht oder ohne Frist wartet.
    public private(set) var opponentPause: Range<ContinuousClock.Instant>?
    public private(set) var clock: GameClock
    /// Von Hand angehalten. Der nächste Zug lässt die Uhr weiterlaufen.
    public private(set) var isClockHeld = false
    public private(set) var talk: CoachTalk? { didSet { if talk != oldValue { board?.advise(talk?.solution) } } }
    /// Der letzte Tipp kam nicht zustande, weil die Engine nicht geantwortet hat.
    public private(set) var hintFailed = false

    /// Verbindung zu Lichess, nur bei Online-Partien.
    public let online: OnlinePlay?
    /// Die Partie zählt nicht und muss nicht aufgehoben werden.
    @ObservationIgnored public var onAbort: (() -> Void)?

    public nonisolated let id: UUID
    public var playerSide: Side { record.playerSide }
    /// Zwei Menschen am selben Brett. Kann sich durch eine Übergabe mitten in der Partie ändern.
    public var isTwoPlayer: Bool { record.isTwoPlayer }
    public var canTakeBack: Bool { online == nil && phase != .settingUp && !game.isOver && game.moves.contains { record.isHuman($0.side) } }
    public var canHandOver: Bool { online == nil && phase != .settingUp && !game.isOver }

    /// Solange nicht beide gezogen haben, lässt sich eine Online-Partie folgenlos abbrechen.
    public var canAbort: Bool { online != nil && phase != .connecting && !isEnded && game.moves.count < 2 }
    /// Zu Ende gespielt oder abgebrochen.
    public var isEnded: Bool { game.isOver || phase == .aborted }

    public func name(of side: Side) -> String { record.name(of: side) }

    private let opponent: any MoveProvider
    private let analyzer: (any PositionAnalyzer)?
    /// Hilft nur dort nach, wo `LocalCoach` nichts Konkretes weiß.
    private let coach: (any ChessCoach)?
    private let isLiveCoachOn: @MainActor (GameRecord, Side) -> Bool
    private let nudgePatience: Duration
    private let coachPatience: Duration
    private let board: BoardHub?
    private let thinkTime: ThinkTime
    private let onChange: @MainActor (GameChange) -> Void
    @ObservationIgnored private var thinking: Task<Void, Never>?
    @ObservationIgnored private var talking: Task<Void, Never>?
    @ObservationIgnored private var isRefining = false
    @ObservationIgnored private var knownOutage: CoachError?
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var evaluations: [(position: EnginePosition, task: Task<PositionEvaluation?, Never>)] = []
    @ObservationIgnored private var mistake: (facts: MoveFacts, isConcrete: Bool)?
    /// Züge, zu denen der Coach schon etwas gesagt hat. Wer sie trotzdem spielt, hat sich entschieden.
    @ObservationIgnored private var excused: Set<EnginePosition> = []

    /// Wirft, wenn die gespeicherte Zugfolge nicht spielbar ist.
    /// `isLiveCoachOn`: ob der Live-Coach dieser Seite hilft, zu zweit vielleicht nur einer.
    /// `nudgePatience`: So lange wartet der Gegner auf eine Reaktion zum Live-Coach.
    /// `online`: Verbindung für eine Partie über Lichess. Computerhilfe ist dort verboten, deshalb bleiben `analyzer` und `coach` dann ungenutzt.
    /// `coachPatience`: So lange darf die Formulierung durch das LLM höchstens aufhalten.
    public init(record: GameRecord, opponent: any MoveProvider, analyzer: (any PositionAnalyzer)? = nil,
                coach: (any ChessCoach)? = nil, isLiveCoachOn: @escaping @MainActor (GameRecord, Side) -> Bool = { _, _ in false }, board: BoardHub? = nil,
                online: OnlinePlay? = nil, thinkTime: ThinkTime = .none, nudgePatience: Duration = .seconds(7), coachPatience: Duration = .seconds(5),
                onChange: @escaping @MainActor (GameChange) -> Void = { _ in }) throws {
        self.record = record
        id = record.id
        game = try record.game()
        clock = record.clock ?? GameClock()
        self.opponent = opponent
        self.online = online
        let isOnline = record.online != nil
        self.analyzer = isOnline ? nil : analyzer
        self.coach = isOnline ? nil : coach
        self.isLiveCoachOn = isLiveCoachOn
        self.nudgePatience = nudgePatience
        self.coachPatience = coachPatience
        self.board = board
        self.thinkTime = thinkTime
        self.onChange = onChange
    }

    public var hasCoach: Bool { analyzer != nil }

    /// Beginnt oder setzt fort. Zieht die Engine zuerst, denkt sie sofort los.
    public func start() {
        if let online {
            online.onSnapshot = { [weak self] in self?.adopt($0) }
            // Gleich anlegen, damit sich die Partie nach einem Abbruch der App wiederfindet.
            change { _ in }
        }
        // Online ist ein Zug bei Lichess schon gesendet, zurück geht er nur, wenn der Gegner zustimmt.
        let onTakeBack = online == nil ? { [weak self] () -> Void in self?.takeBack() } : nil
        board?.attach(game, playerSide: boardSide, onSetup: { [weak self] in self?.setUpBoard($0) }, onTakeBack: onTakeBack) { [weak self] move in
            self?.play(move)
        }
        if phase != .settingUp { advance() }
        online?.connect()
    }

    private func setUpBoard(_ isNeeded: Bool) {
        guard isNeeded else { return finishSetup() }
        // Online läuft die Uhr weiter, deshalb hält das Aufbauen dort niemanden auf.
        guard online == nil, !isEnded, phase != .settingUp else { return }
        thinking?.cancel()
        endTalk()
        phase = .settingUp
    }

    /// Weiter, sobald das Brett stimmt oder getrennt ist, oder auf Wunsch auf dem Bildschirm.
    public func finishSetup() {
        guard phase == .settingUp else { return }
        advance()
    }

    /// Hält Engine und Brett an, die Partie bleibt gespeichert.
    public func pause() {
        thinking?.cancel()
        endTalk()
        evaluations.forEach { $0.task.cancel() }
        evaluations = []
        board?.detach()
        online?.disconnect()
        stopClock()
        guard !isEnded, !game.moves.isEmpty else { return }
        change { [clock] in $0.clock = clock }
    }

    @discardableResult
    public func play(_ move: ChessMove) -> Bool {
        let before = game
        guard phase == .playerToMove, record.isHuman(game.sideToMove), (try? game.play(move)) != nil else { return false }
        endTalk()
        if let online { online.send(move, ply: before.moves.count) } else { finishClockMove() }
        changed(since: before)
        return true
    }

    public func takeBack() {
        guard canTakeBack else { return }
        thinking?.cancel()
        // Bis wieder ein Mensch am Zug ist: zu zweit ein Halbzug, gegen den Computer auch dessen Antwort.
        repeat { game.undo() } while !record.isHuman(game.sideToMove)
        endTalk()
        changed()
    }

    /// Ohne Angabe gibt `playerSide` auf.
    public func resign(_ side: Side? = nil) {
        if let online { return online.resign() }
        let side = side ?? playerSide
        guard !game.isOver, record.isHuman(side) else { return }
        thinking?.cancel()
        game.resign(side)
        endTalk()
        changed()
    }

    /// Remis können nur zwei Menschen vereinbaren.
    public func agreeDraw() {
        guard !game.isOver, isTwoPlayer else { return }
        game.agreeDraw()
        endTalk()
        changed()
    }

    // MARK: - Übergabe

    /// Ein Mensch spielt für den Computer weiter.
    public func letHumanTakeOver() {
        guard canHandOver, !isTwoPlayer else { return }
        change { $0.letHumanTakeOver() }
        handedOver()
    }

    /// Der Computer spielt für einen von zwei Menschen weiter.
    public func letComputerTakeOver(_ side: Side, as computer: OpponentConfig) {
        guard canHandOver, isTwoPlayer else { return }
        change { $0.letComputerTakeOver(side, as: computer) }
        handedOver()
    }

    private func handedOver() {
        endTalk()
        advance()
        board?.update(game, playerSide: boardSide)
    }

    /// Wessen Züge das Brett meldet, `nil` für beide Seiten.
    private var boardSide: Side? { isTwoPlayer ? nil : playerSide }

    public func retryOpponent() {
        guard case .opponentFailed = phase else { return }
        advance()
    }

    // MARK: - Online

    /// Lichess hat recht: Züge, Uhr und Ergebnis folgen dem Stand von dort.
    private func adopt(_ snapshot: OnlinePlay.Snapshot) {
        guard phase != .aborted else { return }
        let old = game.moves.map(\.move), new = snapshot.moves
        let common = zip(old, new).prefix { $0 == $1 }.count
        game.settle(nil)
        game.undo(old.count - common)
        for move in new.dropFirst(common) { guard (try? game.play(move)) != nil else { break } }
        let outcome = snapshot.state.outcome(of: game)
        game.settle(outcome)
        clock = snapshot.control.map {
            GameClock(control: $0, whiteLeft: .milliseconds(snapshot.state.whiteTime), blackLeft: .milliseconds(snapshot.state.blackTime))
        } ?? GameClock()
        if snapshot.state.isAborted {
            phase = .aborted
            board?.detach()
            onAbort?()
        } else if old != new || record.outcome != game.outcome || phase == .connecting {
            changed()
        }
        updateClock()
    }

    // MARK: - Uhr

    public func holdClock() {
        guard online == nil else { return }
        isClockHeld = true
        updateClock()
    }

    public func releaseClock() {
        isClockHeld = false
        updateClock()
    }

    /// Solange die App nicht zu sehen ist, läuft keine Zeit ab.
    public func setInBackground(_ isInBackground: Bool) {
        if let online {
            // Bei Lichess läuft sie trotzdem. Nach der Rückkehr zählt der Stand von dort.
            if self.isInBackground, !isInBackground { online.connect() }
            self.isInBackground = isInBackground
            return
        }
        self.isInBackground = isInBackground
        updateClock()
    }

    /// Es läuft die Zeit der Seite, die gerade ziehen kann. Vor dem ersten Zug steht die Uhr, da sitzt noch nicht jeder.
    private var clockSide: Side? {
        // Lichess lässt die Uhr laufen, sobald beide einmal gezogen haben.
        if let online { return online.isSynced && !isEnded && game.moves.count >= 2 ? game.sideToMove : nil }
        guard !isClockHeld, !isInBackground, !game.moves.isEmpty, !game.isOver else { return nil }
        return switch phase {
        case .playerToMove, .opponentThinking: game.sideToMove
        case .settingUp, .connecting, .coachInterrupts, .opponentFailed, .over, .aborted: nil
        }
    }

    private func updateClock() {
        guard clock.running != clockSide else { return }
        clock.run(clockSide, now: .now)
        expiry?.cancel()
        // Über die Zeit entscheidet online Lichess.
        guard online == nil, let deadline = clock.deadline else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            if !Task.isCancelled { self?.checkTime() }
        }
    }

    private func finishClockMove() {
        guard let side = game.lastMove?.side else { return }
        isClockHeld = false
        clock.finishMove(side)
    }

    private func stopClock() {
        expiry?.cancel()
        clock.run(nil, now: .now)
    }

    private func checkTime() {
        guard let side = clock.running, clock.hasExpired(side, now: .now) else { return }
        thinking?.cancel()
        stopClock()
        game.loseOnTime(side)
        endTalk()
        changed()
    }

    // MARK: - Coach

    public func requestHint() {
        guard analyzer != nil, phase == .playerToMove else { return }
        endTalk()
        let game = game, side = game.sideToMove, elo = record.referenceElo
        talk = CoachTalk(kind: .hint, side: side, ply: game.moves.count, teaser: nil, isOpen: true, messages: [], isWaiting: true, upcoming: [])
        talking = Task { [weak self] in
            guard let evaluation = await self?.evaluation(of: game), !Task.isCancelled else {
                if !Task.isCancelled { self?.failHint() }
                return
            }
            let local = LocalCoach.hints(for: game, evaluation: evaluation)
            // Die Frage ist sofort da. Während der Spieler darüber nachdenkt, entsteht der Rest.
            self?.talk?.upcoming = [local.set.question, local.set.idea, local.set.solution]
            self?.talk?.reveal()
            guard !local.isConcrete, let coach = self?.coach else { return }
            self?.isRefining = true
            do {
                let refined = try await coach.hints(following: local.set.question, for: game, evaluation: evaluation, player: side, playerElo: elo)
                guard !Task.isCancelled else { return }
                self?.talk?.upcoming = [refined.idea, refined.solution]
            } catch {
                guard !Task.isCancelled else { return }
                self?.explainOutage(error)
            }
            self?.finishRefining()
        }
    }

    /// Klappt die nächste, meist schon vorgeladene Nachricht auf.
    public func showNext() {
        guard let talk, talk.next != nil else { return }
        guard talk.kind == .hint, isRefining else {
            // Der bessere Zug steht fest; eine noch ausstehende Erklärung davor wäre jetzt fehl am Platz.
            talking?.cancel()
            self.talk?.reveal()
            return
        }
        guard !talk.isWaiting else { return }
        self.talk?.isWaiting = true
        let request = talking
        talking = Task { [weak self, coachPatience] in
            await withTaskCancellationHandler {
                try? await Task.sleep(for: coachPatience)
            } onCancel: { request?.cancel() }
            guard !Task.isCancelled, let self, self.isRefining else { return }
            request?.cancel()
            self.finishRefining()
        }
    }

    /// Öffnet die Meldung des Live-Coachs. Der Gegner wartet, bis sie geschlossen ist.
    public func openTalk() {
        guard let talk, !talk.isOpen else { return }
        if phase == .coachInterrupts {
            thinking?.cancel()
            opponentPause = nil
        }
        self.talk?.isOpen = true
        self.talk?.reveal()
        guard let mistake, !mistake.isConcrete, let coach else { return }
        self.talk?.isWaiting = true
        let facts = mistake.facts, elo = record.referenceElo
        talking = Task { [weak self] in
            do {
                let message = try await coach.explain(facts, playerElo: elo)
                guard !Task.isCancelled else { return }
                self?.talk?.messages.append(message)
            } catch {
                guard !Task.isCancelled else { return }
                self?.explainOutage(error)
            }
            self?.talk?.isWaiting = false
        }
    }

    public func closeTalk() {
        endTalk()
        if phase == .coachInterrupts { letOpponentMove() }
    }

    /// Stellung und Zeichnung, von denen der Coach gerade spricht. `nil`, sobald die Partie weitergegangen ist.
    public var coachBoard: (placement: Placement, annotation: BoardAnnotation)? {
        guard let talk, talk.isOpen, talk.ply == game.moves.count else { return nil }
        let annotation = talk.messages.last { $0.annotation != .none }?.annotation ?? .none
        // Der bessere Zug lässt sich nur dort zeigen, wo er möglich war.
        let isEarlier = talk.kind == .mistake && talk.upcoming.isEmpty
        return (isEarlier ? Placement(fen: game.fen(atPly: talk.ply - 1)) ?? game.placement : game.placement, annotation)
    }

    private func finishRefining() {
        isRefining = false
        if talk?.isWaiting == true { talk?.reveal() }
    }

    /// Einmal je Partie und Grund genügt, sonst stünde der Satz unter jedem Tipp.
    private func explainOutage(_ error: any Error) {
        guard let error = error as? CoachError, error.isOutage, error != knownOutage else { return }
        knownOutage = error
        talk?.outage = error
    }

    private func failHint() {
        talk = nil
        hintFailed = true
    }

    private func endTalk() {
        talking?.cancel()
        isRefining = false
        talk = nil
        mistake = nil
        hintFailed = false
    }

    /// Jede Stellung wird höchstens einmal geprüft: für den Tipp, für den Live-Coach und nach dem Zurücknehmen.
    private func evaluation(of game: ChessGame) async -> PositionEvaluation? {
        guard let analyzer else { return nil }
        let position = EnginePosition(game)
        if let known = evaluations.first(where: { $0.position == position }) { return await known.task.value }
        let task = Task { try? await analyzer.evaluate(position, limit: GameReviewer.defaultLimit, multiPV: 3) }
        evaluations.append((position, task))
        if evaluations.count > 4 { evaluations.removeFirst().task.cancel() }
        let result = await task.value
        if result == nil { evaluations.removeAll { $0.position == position } }
        return result
    }

    /// Prüft den Zug zwischen beiden Stellungen. `nil`, wenn es nichts zu sagen gibt.
    private func findMistake(from before: ChessGame, to after: ChessGame) async -> (facts: MoveFacts, talk: LocalCoach.MistakeTalk)? {
        guard let move = after.lastMove?.move, !excused.contains(EnginePosition(after)),
              let prior = await evaluation(of: before), let best = prior.best, best.pv.first != move.uci else { return nil }
        let score: Score, reply: [String]
        if let line = prior.lines.first(where: { $0.pv.first == move.uci }) {
            // Der Zug war unter den geprüften Varianten, eine zweite Suche ist unnötig.
            (score, reply) = (line.score, Array(line.pv.dropFirst()))
        } else {
            guard !Task.isCancelled, let answer = await evaluation(of: after)?.best else { return nil }
            (score, reply) = (answer.score.negated, answer.pv)
        }
        guard let facts = MoveFacts(before: before, move: move, scoreBefore: best.score, scoreAfter: score,
                                    best: best.pv.compactMap(ChessMove.init(uci:)), reply: reply.compactMap(ChessMove.init(uci:))),
              facts.deservesNudge else { return nil }
        return (facts, LocalCoach.mistake(facts))
    }

    private func announce(_ facts: MoveFacts, _ found: LocalCoach.MistakeTalk) {
        excused.insert(EnginePosition(game))
        mistake = (facts, found.isConcrete)
        talk = CoachTalk(kind: .mistake, side: facts.side, ply: game.moves.count, teaser: found.teaser, isOpen: false, messages: [],
                         isWaiting: false, upcoming: [found.problem, found.better])
    }

    /// Zu zweit hält der Coach niemanden auf. Zieht der andere schneller, fällt die Meldung weg.
    private func comment(since before: ChessGame) {
        talking = Task { [weak self, game] in
            guard let mistake = await self?.findMistake(from: before, to: game), !Task.isCancelled else { return }
            self?.announce(mistake.facts, mistake.talk)
        }
    }

    private func interrupt(_ facts: MoveFacts, _ found: LocalCoach.MistakeTalk) {
        phase = .coachInterrupts
        let now = ContinuousClock.now
        opponentPause = now..<now + nudgePatience
        announce(facts, found)
        // Wer nicht reagiert, spielt einfach weiter.
        thinking = Task { [weak self, nudgePatience] in
            try? await Task.sleep(for: nudgePatience)
            if !Task.isCancelled { self?.letOpponentMove() }
        }
    }

    // MARK: - Ablauf

    private func change(_ edit: @escaping (inout GameRecord) -> Void) { onChange(.applying(to: &record, edit)) }

    /// `before`: Stellung vor dem Zug eines Menschen, den der Live-Coach prüfen soll.
    private func changed(since before: ChessGame? = nil) {
        let moves = game.moves.map(\.move), outcome = game.outcome, clock = clock.stopped(now: .now), now = Date()
        change {
            $0.moves = moves
            $0.lastMoveAt = now
            $0.outcome = outcome
            $0.clock = clock
            $0.tidyHandovers()
        }
        advance(since: before)
        // Zuletzt, denn zu zweit kann das Brett hier schon den nächsten Zug melden.
        board?.update(game, playerSide: boardSide)
    }

    private func advance(since before: ChessGame? = nil) {
        thinking?.cancel()
        if let outcome = game.outcome {
            phase = .over(outcome)
            return
        }
        if let online, !online.isSynced {
            phase = .connecting
            return
        }
        guard !record.isHuman(game.sideToMove) else {
            phase = .playerToMove
            // Während der Spieler überlegt, entsteht die Grundlage für Live-Coach und Tipp.
            if isLiveCoachOn(record, game.sideToMove) { Task { [game] in _ = await evaluation(of: game) } }
            if let before, isLiveCoachOn(record, before.sideToMove) { comment(since: before) }
            return
        }
        phase = .opponentThinking
        guard online == nil else { return }
        let pause = thinkTime.duration(for: game, remaining: clock.control == nil ? nil : clock.reading(game.sideToMove, now: .now))
        let earliest = ContinuousClock.now + pause
        guard let before, isLiveCoachOn(record, before.sideToMove) else { return letOpponentMove(notBefore: earliest) }
        thinking = Task { [weak self, game] in
            let mistake = await self?.findMistake(from: before, to: game)
            guard !Task.isCancelled, let self else { return }
            if let mistake { self.interrupt(mistake.facts, mistake.talk) } else { self.letOpponentMove(notBefore: earliest) }
        }
    }

    private func letOpponentMove(notBefore earliest: ContinuousClock.Instant = .now) {
        guard let config = record.opponent else { return }
        phase = .opponentThinking
        let position = EnginePosition(game), opponent = opponent
        thinking = Task { [weak self] in
            do {
                // Sofortige Antworten wirken gehetzt und überholen am Brett die Hand des Nutzers.
                async let minimum: Void = Task.sleep(until: earliest, clock: .continuous)
                let move = try await opponent.move(for: position, opponent: config)
                try await minimum
                try Task.checkCancellation()
                self?.receive(move, for: position)
            } catch {
                guard !Task.isCancelled else { return }
                self?.phase = .opponentFailed(Self.describe(error))
            }
        }
    }

    private func receive(_ move: ChessMove, for position: EnginePosition) {
        // Zwischenzeitlich zurückgenommen oder beendet: Antwort verfällt.
        guard phase == .opponentThinking, EnginePosition(game) == position else { return }
        guard (try? game.play(move)) != nil else {
            phase = .opponentFailed("Die Engine hat einen ungültigen Zug geliefert.")
            return
        }
        finishClockMove()
        changed()
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case EngineError.notAvailable(let what): "\(what) ist nicht geladen."
        default: "Die Engine antwortet nicht."
        }
    }
}
