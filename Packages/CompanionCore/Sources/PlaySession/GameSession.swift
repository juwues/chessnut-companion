import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import Observation

/// Steuert eine Partie gegen eine Engine. Bildschirm und Brett sind gleichberechtigte Eingaben.
@MainActor @Observable
public final class GameSession: Identifiable {
    public enum Phase: Equatable, Sendable {
        /// Eine unterbrochene Partie geht erst weiter, wenn ihre Stellung auf dem Brett steht.
        case settingUp
        case playerToMove
        case opponentThinking
        /// Der Live-Coach hat etwas zum letzten Zug gesagt, der Gegner wartet kurz.
        case coachInterrupts
        case opponentFailed(String)
        case over(GameOutcome)
    }

    public private(set) var record: GameRecord
    public private(set) var game: ChessGame
    public private(set) var phase: Phase = .playerToMove { didSet { updateClock() } }
    public private(set) var clock: GameClock
    /// Von Hand angehalten. Der nächste Zug lässt die Uhr weiterlaufen.
    public private(set) var isClockHeld = false
    public private(set) var talk: CoachTalk?
    /// Der letzte Tipp kam nicht zustande, weil die Engine nicht geantwortet hat.
    public private(set) var hintFailed = false

    public nonisolated let id: UUID
    public var playerSide: Side { record.playerSide }
    public var canTakeBack: Bool { phase != .settingUp && game.moves.contains { $0.side == playerSide } }

    private let opponent: any MoveProvider
    private let analyzer: (any PositionAnalyzer)?
    /// Hilft nur dort nach, wo `LocalCoach` nichts Konkretes weiß.
    private let coach: (any ChessCoach)?
    private let isLiveCoachOn: @MainActor () -> Bool
    private let nudgePatience: Duration
    private let coachPatience: Duration
    private let board: BoardHub?
    private let thinkTime: ThinkTime
    private let onChange: @MainActor (GameRecord) -> Void
    @ObservationIgnored private var thinking: Task<Void, Never>?
    @ObservationIgnored private var talking: Task<Void, Never>?
    @ObservationIgnored private var isRefining = false
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var evaluations: [(position: EnginePosition, task: Task<PositionEvaluation?, Never>)] = []
    @ObservationIgnored private var mistake: (facts: MoveFacts, isConcrete: Bool)?
    /// Züge, zu denen der Coach schon etwas gesagt hat. Wer sie trotzdem spielt, hat sich entschieden.
    @ObservationIgnored private var excused: Set<EnginePosition> = []

    /// Wirft, wenn die gespeicherte Zugfolge nicht spielbar ist.
    /// `nudgePatience`: So lange wartet der Gegner auf eine Reaktion zum Live-Coach.
    /// `coachPatience`: So lange darf die Formulierung durch das LLM höchstens aufhalten.
    public init(record: GameRecord, opponent: any MoveProvider, analyzer: (any PositionAnalyzer)? = nil,
                coach: (any ChessCoach)? = nil, isLiveCoachOn: @escaping @MainActor () -> Bool = { false }, board: BoardHub? = nil,
                thinkTime: ThinkTime = .none, nudgePatience: Duration = .seconds(7), coachPatience: Duration = .seconds(5),
                onChange: @escaping @MainActor (GameRecord) -> Void = { _ in }) throws {
        self.record = record
        id = record.id
        game = try record.game()
        clock = record.clock ?? GameClock()
        self.opponent = opponent
        self.analyzer = analyzer
        self.coach = coach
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
        // Vor dem Verbinden festlegen: Die Meldung, dass alles passt, kann sofort kommen.
        if let board, board.state.isConnected, !game.moves.isEmpty, !game.isOver, !board.shows(game) { phase = .settingUp }
        board?.attach(game, playerSide: playerSide, onMatch: { [weak self] in self?.finishSetup() }) { [weak self] move in self?.play(move) }
        if phase != .settingUp { advance() }
    }

    /// Weiter, sobald das Brett stimmt, oder auf Wunsch ohne Brett auf dem Bildschirm.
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
        stopClock()
        guard !game.isOver, !game.moves.isEmpty else { return }
        record.clock = clock
        onChange(record)
    }

    @discardableResult
    public func play(_ move: ChessMove) -> Bool {
        let before = game
        guard phase == .playerToMove, game.sideToMove == playerSide, (try? game.play(move)) != nil else { return false }
        endTalk()
        finishClockMove()
        changed(since: before)
        return true
    }

    public func takeBack() {
        guard canTakeBack else { return }
        thinking?.cancel()
        // Bis der Nutzer wieder an derselben Stelle am Zug ist.
        repeat { game.undo() } while game.sideToMove != playerSide
        endTalk()
        changed()
    }

    public func resign() {
        guard !game.isOver else { return }
        thinking?.cancel()
        game.resign(playerSide)
        endTalk()
        changed()
    }

    public func retryOpponent() {
        guard case .opponentFailed = phase else { return }
        advance()
    }

    // MARK: - Uhr

    public func holdClock() {
        isClockHeld = true
        updateClock()
    }

    public func releaseClock() {
        isClockHeld = false
        updateClock()
    }

    /// Solange die App nicht zu sehen ist, läuft keine Zeit ab.
    public func setInBackground(_ isInBackground: Bool) {
        self.isInBackground = isInBackground
        updateClock()
    }

    /// Es läuft die Zeit der Seite, die gerade ziehen kann. Vor dem ersten Zug steht die Uhr, da sitzt noch nicht jeder.
    private var clockSide: Side? {
        guard !isClockHeld, !isInBackground, !game.moves.isEmpty, !game.isOver else { return nil }
        return switch phase {
        case .playerToMove, .opponentThinking: game.sideToMove
        case .settingUp, .coachInterrupts, .opponentFailed, .over: nil
        }
    }

    private func updateClock() {
        guard clock.running != clockSide else { return }
        clock.run(clockSide, now: .now)
        expiry?.cancel()
        guard let deadline = clock.deadline else { return }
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
        let game = game, side = playerSide, elo = record.opponent.referenceElo
        talk = CoachTalk(kind: .hint, ply: game.moves.count, teaser: nil, isOpen: true, messages: [], isWaiting: true, upcoming: [])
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
            let refined = try? await coach.hints(following: local.set.question, for: game, evaluation: evaluation, player: side, playerElo: elo)
            guard !Task.isCancelled, let self else { return }
            if let refined { self.talk?.upcoming = [refined.idea, refined.solution] }
            self.finishRefining()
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
        if phase == .coachInterrupts { thinking?.cancel() }
        self.talk?.isOpen = true
        self.talk?.reveal()
        guard let mistake, !mistake.isConcrete, let coach else { return }
        self.talk?.isWaiting = true
        let facts = mistake.facts, elo = record.opponent.referenceElo
        talking = Task { [weak self] in
            let message = try? await coach.explain(facts, playerElo: elo)
            guard !Task.isCancelled, let self else { return }
            if let message { self.talk?.messages.append(message) }
            self.talk?.isWaiting = false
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

    /// Prüft den letzten Zug. `nil`, wenn es nichts zu sagen gibt.
    private func findMistake(since before: ChessGame) async -> (facts: MoveFacts, talk: LocalCoach.MistakeTalk)? {
        let after = game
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

    private func interrupt(_ facts: MoveFacts, _ found: LocalCoach.MistakeTalk) {
        excused.insert(EnginePosition(game))
        mistake = (facts, found.isConcrete)
        phase = .coachInterrupts
        talk = CoachTalk(kind: .mistake, ply: game.moves.count, teaser: found.teaser, isOpen: false, messages: [], isWaiting: false,
                         upcoming: [found.problem, found.better])
        // Wer nicht reagiert, spielt einfach weiter.
        thinking = Task { [weak self, nudgePatience] in
            try? await Task.sleep(for: nudgePatience)
            if !Task.isCancelled { self?.letOpponentMove() }
        }
    }

    // MARK: - Ablauf

    /// `before`: Stellung vor einem Zug des Spielers, den der Live-Coach prüfen soll.
    private func changed(since before: ChessGame? = nil) {
        record.moves = game.moves.map(\.move)
        record.lastMoveAt = Date()
        record.outcome = game.outcome
        record.clock = clock.stopped(now: .now)
        onChange(record)
        board?.update(game, playerSide: playerSide)
        advance(since: before)
    }

    private func advance(since before: ChessGame? = nil) {
        thinking?.cancel()
        if let outcome = game.outcome {
            phase = .over(outcome)
            return
        }
        guard game.sideToMove != playerSide else {
            phase = .playerToMove
            // Während der Spieler überlegt, entsteht die Grundlage für Live-Coach und Tipp.
            if isLiveCoachOn() { Task { [game] in _ = await evaluation(of: game) } }
            return
        }
        phase = .opponentThinking
        let pause = thinkTime.duration(for: game, remaining: clock.control == nil ? nil : clock.reading(game.sideToMove, now: .now))
        let earliest = ContinuousClock.now + pause
        guard let before, isLiveCoachOn() else { return letOpponentMove(notBefore: earliest) }
        thinking = Task { [weak self] in
            let mistake = await self?.findMistake(since: before)
            guard !Task.isCancelled, let self else { return }
            if let mistake { self.interrupt(mistake.facts, mistake.talk) } else { self.letOpponentMove(notBefore: earliest) }
        }
    }

    private func letOpponentMove(notBefore earliest: ContinuousClock.Instant = .now) {
        phase = .opponentThinking
        let position = EnginePosition(game), config = record.opponent, opponent = opponent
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
