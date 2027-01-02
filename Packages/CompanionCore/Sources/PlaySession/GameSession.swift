import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import LichessKit
import Observation

/// Steuert eine Partie gegen eine Engine, zwischen zwei Menschen, an einem oder zwei iPhones, oder online über Lichess. Bildschirm und Brett sind gleichberechtigte Eingaben.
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
            updateEnding()
            updateClock()
        }
    }
    /// So lange lässt der Gegner Zeit, auf den Live-Coach zu reagieren. `nil`, wenn er nicht oder ohne Frist wartet.
    public private(set) var opponentPause: Range<ContinuousClock.Instant>?
    /// So lange lässt sich eine verpasste Meldung noch öffnen. `nil`, solange die Zeit nicht läuft, etwa weil der Gegnerzug noch auf dem Brett fehlt.
    public private(set) var missedTalkTime: Range<ContinuousClock.Instant>?
    public private(set) var clock: GameClock
    /// Von Hand angehalten. Der nächste Zug lässt die Uhr weiterlaufen.
    public private(set) var isClockHeld = false
    /// Eine Karte erklärt gerade etwas (`Explainer`). Solange steht die Uhr. Der eigene Zug beendet es.
    public var isExplaining = false {
        didSet {
            if isExplaining { hasExplained = true }
            updateClock()
        }
    }
    private(set) var hasExplained = false
    /// Der Bildschirm der Partie kommt gerade erst. Solange steht die Uhr, und der Gegner wartet.
    private var entrance: ContinuousClock.Instant? { didSet { updateClock() } }
    /// Wie weit das Ende der Partie gezeigt ist. `nil`, solange gespielt wird.
    public private(set) var ending: GameEnding.Step?
    /// Das Ergebnis steht auf dem Bildschirm. Entschieden ist die Partie schon vorher.
    public var showsResult: Bool { ending.map { $0 >= .result } ?? false }
    /// Der geschlagene König liegt auf dem Brett oder kippt gerade.
    public private(set) var fallenKing: Square?
    /// Der geschlagene König, sobald feststeht, dass er kippen wird.
    public private(set) var doomedKing: Square?
    /// Stellung, in der dem Computer gerade Remis angeboten ist.
    private var drawOffer: EnginePosition?
    /// Stellung, in der er es abgelehnt hat.
    private var refusedDraw: EnginePosition?
    public var isDrawOffered: Bool { drawOffer != nil }
    /// So viel Prozent Aussicht auf den Sieg gibt der Computer für ein Remis noch her, rund ein halber Bauer.
    private static let drawishChance = 55.0
    public var talk: CoachTalk? { coach?.talk }
    /// Was der Coach nach dem Gespräch noch sagt, während die Partie weiterläuft.
    public var remark: CoachRemark? { coach?.remark }
    /// Eine Bemerkung zum neuen Zug ist womöglich unterwegs. Was ihr Platz machen müsste, erscheint erst danach.
    public var isCoachReacting: Bool { coach?.isReacting ?? false }
    /// Der letzte Tipp kam nicht zustande, weil die Engine nicht geantwortet hat.
    public var hintFailed: Bool { coach?.hintFailed ?? false }
    /// Der Coach fragt gerade, ob die Meldungen stören. Die Partie geht weiter, nur die Uhr steht. Der eigene Zug beendet es.
    public var offersSilence: Bool { coach?.offersSilence ?? false }

    /// Das zweite iPhone ist zu dieser Partie eingeladen, aber noch nie dagewesen.
    public private(set) var isInviting = false
    /// Verbindung zum anderen Gerät, auch solange beide an diesem spielen.
    private var link: (any RemotePlay)?
    /// Dieselbe, aber nur, wenn dort jemand zieht.
    public var remote: (any RemotePlay)? { mode.isRemote ? link : nil }
    /// Verbindung zu Lichess, nur bei Online-Partien.
    public var online: OnlinePlay? { link as? OnlinePlay }
    /// Verbindung zum zweiten iPhone.
    public var nearby: NearbyPlay? { link as? NearbyPlay }
    /// Die Partie zählt nicht und muss nicht aufgehoben werden.
    @ObservationIgnored public var onAbort: (() -> Void)?
    /// Wo das Ende der Partie gerade zu sehen wäre.
    @ObservationIgnored public var endingPlace: () -> GameEnding.Place = { .unseen }

    public nonisolated let id: UUID
    public var playerSide: Side { record.playerSide }
    /// Zwei Menschen am selben Brett. Kann sich durch eine Übergabe mitten in der Partie ändern.
    public var isTwoPlayer: Bool { record.isTwoPlayer }
    /// An diesem Gerät hat jemand gewonnen, und das wird gefeiert. Zu zweit davor gilt das für jeden Sieg, sonst nur für deinen.
    public var isWonHere: Bool {
        guard case .over(let outcome) = phase, let winner = outcome.winner else { return false }
        return record.isHuman(winner)
    }
    public var canTakeBack: Bool { mode.allowsTakeBack && phase != .settingUp && !game.isOver && game.moves.contains { record.isHuman($0.side) } }
    public var canHandOver: Bool { mode.allowsHandover && phase != .settingUp && !game.isOver }

    /// Solange nicht beide gezogen haben, lässt sich eine Online-Partie folgenlos abbrechen.
    public var canAbort: Bool { mode.allowsAbort && phase != .connecting && !isEnded && game.moves.count < 2 }
    /// Zu Ende gespielt oder abgebrochen.
    public var isEnded: Bool { game.isOver || phase == .aborted }

    public func name(of side: Side) -> String { record.name(of: side) }

    private let opponent: any MoveProvider
    /// `nil`, wo Hilfe gerade verboten ist oder die Engine dafür fehlt.
    private var coach: GameCoach? { record.allowsHelp ? helper : nil }
    private let helper: GameCoach?
    private let isLiveCoachOn: @MainActor (GameRecord, Side) -> Bool
    private let onNudge: @MainActor (NudgeHabit.Reaction) -> Bool
    private let nudgePatience: Duration
    private let missedPatience: Duration
    let board: BoardHub?
    private let thinkTime: ThinkTime
    private let onChange: @MainActor (GameChange) -> Void
    // Je Aufgabe gibt es höchstens eine, die nächste löst sie ab. Bliebe die alte am Leben, griffe sie später in eine Partie ein, die längst weiter ist.
    /// Alles, was im nächsten Zug des Computers endet: Live-Coach fragen, auf den Spieler warten, Zug suchen.
    @ObservationIgnored private var thinking: Task<Void, Never>? { didSet { oldValue?.cancel() } }
    @ObservationIgnored private var isInBackground = false
    /// Vorher antwortet der Computer-Gegner nicht. Für Tests lesbar.
    @ObservationIgnored private(set) var earliestReply: ContinuousClock.Instant?
    @ObservationIgnored private var expiry: Task<Void, Never>? { didSet { oldValue?.cancel() } }
    @ObservationIgnored private var missing: Task<Void, Never>? { didSet { oldValue?.cancel() } }
    @ObservationIgnored private var finale: Task<Void, Never>? { didSet { oldValue?.cancel() } }
    @ObservationIgnored private var entering: Task<Void, Never>? { didSet { oldValue?.cancel() } }

    /// Wirft, wenn die gespeicherte Zugfolge nicht spielbar ist.
    /// `isLiveCoachOn`: ob der Live-Coach dieser Seite hilft, zu zweit vielleicht nur einer.
    /// `nudgePatience`: So lange wartet der Gegner auf eine Reaktion zum Live-Coach.
    /// `missedPatience`: So lange lässt sich die Meldung nach seinem Zug noch nachholen.
    /// `remote`: Verbindung zum Gegner am anderen Gerät. Wo Computerhilfe nicht erlaubt ist, bleiben `analyzer` und `writer` ungenutzt.
    /// `asksFreely`: ob es in dieser Partie zu Meldungen des Coachs beliebig viele Fragen gibt. `onQuestion`: Der Spieler hat eine gestellt.
    /// `onNudge`: Gegen den Computer hat der Spieler eine Meldung gelesen oder ungelesen geschlossen. Die Antwort sagt, ob der Coach jetzt fragt, ob sie stören.
    /// `writer`: formuliert die Texte des Coachs mit einem Sprachmodell. `coachPatience`: So lange darf er nach einer Frage höchstens auf sich warten lassen.
    public init(record: GameRecord, opponent: any MoveProvider, analyzer: (any PositionAnalyzer)? = nil,
                writer: (any ConversationWriter)? = nil, isLiveCoachOn: @escaping @MainActor (GameRecord, Side) -> Bool = { _, _ in false },
                asksFreely: @escaping @MainActor (GameRecord) -> Bool = { _ in true }, onQuestion: @escaping @MainActor (GameRecord) -> Void = { _ in },
                onNudge: @escaping @MainActor (NudgeHabit.Reaction) -> Bool = { _ in false }, board: BoardHub? = nil,
                remote: (any RemotePlay)? = nil, thinkTime: ThinkTime = .none, nudgePatience: Duration = .seconds(7), missedPatience: Duration = .seconds(20), coachPatience: Duration = .seconds(3),
                onChange: @escaping @MainActor (GameChange) -> Void = { _ in }) throws {
        self.record = record
        id = record.id
        game = try record.game()
        clock = record.clock ?? GameClock()
        self.opponent = opponent
        link = remote
        helper = record.mode == .online ? nil : analyzer.map { GameCoach(analyzer: $0, writer: writer, patience: coachPatience) }
        self.isLiveCoachOn = isLiveCoachOn
        self.onNudge = onNudge
        self.nudgePatience = nudgePatience
        self.missedPatience = missedPatience
        self.board = board
        self.thinkTime = thinkTime
        self.onChange = onChange
        helper?.onAdvice = { [weak board] in board?.advise($0) }
        helper?.onHelp = { [weak self] in
            self?.count($0, $1)
            // Am anderen Gerät hat der Gegner vielleicht schon gezogen, während der Coach noch prüfte.
            self?.offerMissedTalk()
        }
        helper?.asksFreely = { [weak self] in self.map { asksFreely($0.record) } ?? true }
        helper?.onQuestion = { [weak self] in if let self { onQuestion(self.record) } }
    }

    private var mode: GameMode { record.mode }
    var isAtBoard: Bool { board?.state.isConnected == true }
    public var hasCoach: Bool { coach != nil }

    /// Beginnt oder setzt fort. Zieht die Engine zuerst, denkt sie sofort los.
    /// `entrance`: So lange dauert es noch, bis der Bildschirm der Partie steht. Bis dahin zieht der Computer nicht, und die Uhr steht.
    public func start(after entrance: Duration = .zero) {
        if entrance > .zero {
            self.entrance = .now + entrance
            entering = Task { [weak self] in
                try? await Task.sleep(for: entrance)
                if !Task.isCancelled { self?.entrance = nil }
            }
        }
        if let link {
            follow(link)
            // Gleich anlegen, damit sich die Partie nach einem Abbruch der App wiederfindet.
            change { _ in }
        }
        attachBoard()
        if phase != .settingUp { advance() }
        link?.connect()
    }

    private func follow(_ link: any RemotePlay) {
        link.onSnapshot = { [weak self] in self?.adopt($0) }
        nearby?.onRelocate = { [weak self] in self?.relocated() }
        nearby?.onShared = { [weak self] in
            guard let self, let shared = self.nearby?.shared else { return }
            self.change { $0.nearby?.shared = shared }
        }
    }

    private func attachBoard() {
        // Wer zuschaut, führt am Brett nichts aus.
        guard mode != .watching else { board?.detach(); return }
        // Ein Zug, der schon beim Gegner ist, geht nur zurück, wenn er zustimmt.
        let onTakeBack = mode.allowsTakeBack ? { [weak self] () -> Void in self?.takeBack() } : nil
        board?.attach(game, playerSide: boardSide, onSetup: { [weak self] in self?.setUpBoard($0) }, onTakeBack: onTakeBack,
                      onConnection: { [weak self] in self?.updateClock() }) { [weak self] move in
            self?.play(move)
        }
    }

    private func setUpBoard(_ isNeeded: Bool) {
        guard isNeeded else { return finishSetup() }
        // Mit dem Gegner am anderen Gerät geht die Partie weiter, deshalb hält das Aufbauen dort niemanden auf.
        guard mode.isClockLocal, !isEnded, phase != .settingUp else { return }
        thinking?.cancel()
        coach?.end()
        phase = .settingUp
    }

    /// Weiter, sobald das Brett stimmt oder getrennt ist. Einen anderen Weg gibt es nicht: Bliebe es verbunden, leuchtete es weiter.
    private func finishSetup() {
        guard phase == .settingUp else { return }
        advance()
    }

    /// Hält Engine und Brett an, die Partie bleibt gespeichert.
    public func pause() {
        drawOffer = nil
        thinking?.cancel()
        missing?.cancel()
        finale?.cancel()
        coach?.stop()
        board?.detach()
        link?.disconnect()
        board?.isInBackground = false
        stopClock()
        guard !isEnded, !game.moves.isEmpty else { return }
        change { [clock] in $0.clock = clock }
    }

    @discardableResult
    public func play(_ move: ChessMove) -> Bool {
        // Die App war vielleicht angehalten, als die Zeit ablief.
        checkTime()
        let before = game
        guard phase == .playerToMove, record.isPlayedHere(game.sideToMove), (try? game.play(move)) != nil else { return false }
        coach?.played(from: before)
        if let remote { remote.send(move, ply: before.moves.count) } else { finishClockMove() }
        isExplaining = false
        entrance = nil
        changed(since: before)
        return true
    }

    /// Am anderen Gerät muss der Gegner erst zustimmen.
    public func takeBack() {
        if let remote {
            coach?.end()
            board?.lookBack(false)
            return remote.ask(for: .takeback)
        }
        checkTime()
        guard canTakeBack else { return }
        thinking?.cancel()
        // Bis wieder ein Mensch am Zug ist: zu zweit ein Halbzug, gegen den Computer auch dessen Antwort.
        repeat { game.undo() } while !record.isHuman(game.sideToMove)
        coach?.tookBack(to: game)
        changed()
    }

    /// Ohne Angabe gibt `playerSide` auf.
    public func resign(_ side: Side? = nil) {
        if let remote { return remote.resign() }
        let side = side ?? playerSide
        guard !game.isOver, record.isHuman(side) else { return }
        thinking?.cancel()
        game.resign(side)
        coach?.end()
        changed()
    }

    /// Zwei Menschen am selben Brett sind sich einig.
    public func agreeDraw() {
        guard !game.isOver, mode.allowsAgreedDraw else { return }
        settleOnDraw()
    }

    private func settleOnDraw() {
        game.agreeDraw()
        coach?.end()
        changed()
    }

    public enum DrawAnswer: Sendable { case accepted, declined, unanswered }

    /// Bietet dem Computer Remis an. Er nimmt an, solange er nicht besser steht. `nil`: Das Angebot gilt nicht mehr, etwa weil
    /// inzwischen gezogen wurde. `pause`: So lange überlegt er mindestens.
    public func offerDraw(pause: Duration = .zero) async -> DrawAnswer? {
        guard drawObstacle == nil, let coach else { return nil }
        let asked = game, position = EnginePosition(asked)
        drawOffer = position
        async let minimum: Void? = try? Task.sleep(for: pause)
        let score = await coach.score(of: asked)
        _ = await minimum
        guard drawOffer == position else { return nil }
        drawOffer = nil
        guard let score else { return .unanswered }
        guard 100 - WinProbability.percent(for: score) <= Self.drawishChance else {
            refusedDraw = position
            return .declined
        }
        settleOnDraw()
        return .accepted
    }

    /// Warum sich dem Computer gerade kein Remis anbieten lässt.
    enum DrawObstacle { case tooEarly, opponentsTurn, pending, refused }

    var drawObstacle: DrawObstacle? {
        // Am Anfang steht jede Partie gleich, da wäre das Remis geschenkt.
        if game.moves.count < 20 { return .tooEarly }
        if phase != .playerToMove { return .opponentsTurn }
        if drawOffer != nil { return .pending }
        return refusedDraw == EnginePosition(game) ? .refused : nil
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
        if record.nearby == nil, let nearby {
            nearby.disconnect()
            link = nil
        }
        coach?.end()
        advance()
        board?.update(game, playerSide: boardSide)
    }

    /// Wessen Züge das Brett meldet, `nil` für beide Seiten.
    private var boardSide: Side? { isTwoPlayer ? nil : playerSide }

    // MARK: - Umzug zwischen zwei iPhones

    /// Beide ziehen ab jetzt an diesem iPhone. Zurück geht es jederzeit mit `playApart`.
    public func playHere() { nearby?.moveHere() }

    /// Jeder zieht wieder am eigenen iPhone. Ist das andere nicht da, wartet dieses darauf.
    public func playApart() { nearby?.split() }

    /// Eine Partie, die an diesem iPhone begonnen hat, auf zwei verteilen. `side` bleibt hier. Bis das andere da ist, ändert sich nichts,
    /// und die Wahl lässt sich wiederholen.
    public func share(as side: Side, over makeLink: (GameRecord) -> NearbyPlay?) {
        if isInviting { stopGathering() }
        var shared = record
        shared.share(as: side)
        guard shared.nearby != nil, let play = makeLink(shared) else { return }
        isInviting = true
        change { $0.nearby = shared.nearby }
        link = play
        follow(play)
        play.split()
        play.connect()
    }

    /// Das Fenster zum Dazuholen ist zu. Kam niemand zu einer eben erst geteilten Partie, bleibt sie, was sie war.
    public func stopGathering() {
        guard let nearby, nearby.isGathering else { return }
        nearby.stopGathering()
        guard isInviting else { return }
        isInviting = false
        nearby.disconnect()
        link = nil
        change { $0.nearby = nil }
    }

    private func relocated() {
        guard let nearby else { return }
        isInviting = false
        helper?.end()
        change { [game = nearby.nearbyGame, ownName = nearby.ownName] in $0.move(to: game, ownName: ownName) }
        isClockHeld = false
        // Was am Brett gilt, hängt daran, wer hier zieht: beide Seiten, eine oder keine.
        phase = .playerToMove
        attachBoard()
        if phase != .settingUp { advance() }
        updateClock()
    }

    public func retryOpponent() {
        guard case .opponentFailed = phase else { return }
        advance()
    }

    // MARK: - Gegner am anderen Gerät

    /// Züge, Uhr und Ergebnis folgen dem Stand der Verbindung: Online hat Lichess recht, an zwei iPhones das einladende.
    private func adopt(_ snapshot: RemoteSnapshot) {
        guard phase != .aborted else { return }
        let old = game.moves.map(\.move), new = snapshot.moves
        let common = zip(old, new).prefix { $0 == $1 }.count
        game.settle(nil)
        game.undo(old.count - common)
        for move in new.dropFirst(common) { guard (try? game.play(move)) != nil else { break } }
        game.settle(snapshot.outcome(game))
        // Zurückgenommen oder zu Ende: Worüber der Coach gerade spricht, gibt es nicht mehr.
        if common < old.count || game.isOver { coach?.end() }
        if let clock = snapshot.clock { self.clock = clock }
        if snapshot.isAborted {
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
        guard mode.isClockLocal else { return }
        isClockHeld = true
        updateClock()
    }

    public func releaseClock() {
        isClockHeld = false
        updateClock()
    }

    /// Ist die App nicht zu sehen, geht es nur am Brett weiter. Ohne Brett kann niemand ziehen, dann läuft auch keine Zeit ab.
    public func setInBackground(_ isInBackground: Bool) {
        let hasChanged = isInBackground != self.isInBackground
        self.isInBackground = isInBackground
        board?.isInBackground = isInBackground
        // Bei Lichess läuft sie trotzdem. Nach der Rückkehr zählt der Stand von dort.
        if hasChanged { link?.setInBackground(isInBackground) }
        if remote == nil { updateClock() }
        // Hat iOS die Suche mittendrin angehalten, gilt sie danach als gescheitert.
        if hasChanged, !isInBackground { retryOpponent() }
        // Wer das iPhone erst jetzt in die Hand nimmt, soll die Meldung noch vorfinden.
        if hasChanged { offerMissedTalk() }
    }

    /// Es läuft die Zeit der Seite, die gerade ziehen kann. Vor dem ersten Zug steht die Uhr, da sitzt noch nicht jeder.
    private var clockSide: Side? {
        // Wie bei Lichess läuft sie, sobald beide einmal gezogen haben.
        if let remote { return remote.isTimeRunning && !isEnded && game.moves.count >= 2 ? game.sideToMove : nil }
        guard !isClockHeld, !isExplaining, !offersSilence, entrance == nil, talk?.looksBack != true, !isInBackground || board?.state.isConnected == true, !game.moves.isEmpty, !game.isOver else { return nil }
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
        guard mode.isClockLocal, let deadline = clock.deadline else { return }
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

    // MARK: - Ende

    private func updateEnding() {
        let outcome: GameOutcome?
        switch phase {
        case .over(let result): outcome = result
        case .aborted: outcome = nil
        default:
            finale?.cancel()
            (ending, fallenKing, doomedKing) = (nil, nil, nil)
            return
        }
        guard ending == nil else { return }
        var isMate = false, endsWithMove = false
        switch outcome {
        case .win(_, let reason): (isMate, endsWithMove) = (reason == .checkmate, reason == .checkmate)
        case .draw(let reason): endsWithMove = reason != .agreement && reason != .timeout
        case nil: break
        }
        show(GameEnding(at: endingPlace(), move: endsWithMove ? game.lastMove : nil, isMate: isMate, isWon: isWonHere).marks)
    }

    private func show(_ marks: [Mark<GameEnding.Step>]) {
        finale?.cancel()
        if marks.contains(where: { $0.step == .fall }) { doomedKing = game.checkedKing }
        guard let first = marks.first else { return }
        reach(first.step)
        guard marks.count > 1 else { return }
        let start = ContinuousClock.now
        finale = Task { [weak self] in
            for mark in marks.dropFirst() {
                guard (try? await Task.sleep(until: start + mark.time, clock: .continuous)) != nil else { return }
                self?.reach(mark.step)
            }
        }
    }

    private func reach(_ step: GameEnding.Step) {
        if step == .fall { fallenKing = doomedKing }
        ending = step
    }

    /// Wer das Ende nicht abwarten mag, sieht gleich das Ergebnis.
    public func skipEnding() {
        guard let ending, ending < .result else { return }
        fallenKing = doomedKing
        show(GameEnding.result(at: .zero))
    }

    private func stopClock() {
        expiry?.cancel()
        clock.run(nil, now: .now)
    }

    private func checkTime() {
        guard mode.isClockLocal, let side = clock.running, clock.hasExpired(side, now: .now) else { return }
        thinking?.cancel()
        stopClock()
        game.loseOnTime(side)
        coach?.end()
        changed()
    }

    // MARK: - Coach

    /// Steht die Lösung schon da, gibt es nichts mehr zu verraten.
    public var canRequestHint: Bool {
        guard phase == .playerToMove else { return false }
        if talk?.kind == .hint { return talk?.next != nil }
        return hintsLeft != 0 || record.helpUse?.contains(HelpUse(kind: .hint, side: game.sideToMove, fen: game.fen)) == true
    }

    /// Was von der Höchstzahl noch übrig ist, `nil` ohne eine. Zu zweit an einem Gerät gilt es für den, der am Zug ist.
    public var hintsLeft: Int? { hintsLeft(for: isTwoPlayer ? game.sideToMove : playerSide) }
    public func hintsLeft(for side: Side) -> Int? { helpLeft(.hint, for: side) }
    /// Ebenso für Meldungen des Live-Coachs.
    public func messagesLeft(for side: Side) -> Int? { helpLeft(.message, for: side) }

    private func helpLeft(_ kind: HelpUse.Kind, for side: Side) -> Int? {
        record.helpLimit.map { limit in max(0, limit - (record.helpUse ?? []).count { $0.kind == kind && $0.side == side }) }
    }

    private func count(_ talk: CoachTalk, _ game: ChessGame) {
        guard record.helpLimit != nil else { return }
        let use = HelpUse(kind: talk.kind == .hint ? .hint : .message, side: talk.side, fen: game.fen)
        change { $0.helpUse = ($0.helpUse ?? []).union([use]) }
    }

    private func isCoached(_ side: Side) -> Bool { isLiveCoachOn(record, side) && messagesLeft(for: side) != 0 }

    /// Noch einmal gefragt, verrät der Coach mehr, statt dieselbe Frage zu wiederholen.
    public func requestHint() {
        guard canRequestHint else { return }
        if talk?.kind == .hint { return showNext() }
        if talk?.kind == .mistake { closeTalk() }
        coach?.hint(for: game, elo: record.referenceElo, isShared: isTwoPlayer)
        updateClock()
    }

    public func showNext() { coach?.showNext() }

    /// Stellt eine der Fragen aus `talk.questions`.
    public func ask(_ question: TalkQuestion) { coach?.ask(question) }

    /// Aufrufen, wenn sich ändert, was `asksFreely` sagt: Das Gespräch geht mit den passenden Fragen weiter.
    public func questionsChanged() { coach?.offerQuestions() }

    /// Öffnet die Meldung des Live-Coachs. Der Gegner wartet, bis sie geschlossen ist.
    public func openTalk() {
        guard let talk, !talk.isOpen else { return }
        if mode == .computer { _ = onNudge(.read) }
        if phase == .coachInterrupts {
            thinking?.cancel()
            opponentPause = nil
        }
        let looksBack = isTalkMissed
        coach?.open(elo: record.referenceElo, looksBack: looksBack)
        offerMissedTalk()
        guard looksBack else { return }
        board?.lookBack(true)
        updateClock()
    }

    /// Der Gegner hat gezogen, bevor der Spieler die Meldung geöffnet hat.
    public var isTalkMissed: Bool {
        guard let talk, talk.kind == .mistake, !talk.isOpen, !isEnded else { return false }
        return talk.ply < game.moves.count
    }

    /// Der eigene Zug, um den es in einer verspätet geöffneten Meldung geht.
    public var lookedBackMove: PlayedMove? {
        guard let talk, talk.looksBack, game.moves.indices.contains(talk.ply - 1) else { return nil }
        return game.moves[talk.ply - 1]
    }

    /// Nach einer Weile geht sie von selbst, damit sie beim Überlegen nicht stört. Die Zeit läuft erst, wenn der Spieler
    /// den Gegnerzug nachgezogen hat und das iPhone vor sich hat.
    private func offerMissedTalk() {
        missing?.cancel()
        missedTalkTime = nil
        guard isTalkMissed, !isInBackground else { return }
        missing = Task { [weak self, board, missedPatience] in
            await board?.untilOpponentMoveIsPlayed()
            guard !Task.isCancelled else { return }
            let now = ContinuousClock.now
            self?.missedTalkTime = now..<now + missedPatience
            try? await Task.sleep(for: missedPatience)
            if !Task.isCancelled { self?.closeTalk() }
        }
    }

    func closeTalk() {
        let looksBack = talk?.looksBack == true
        coach?.close(in: game)
        offerMissedTalk()
        if looksBack {
            board?.lookBack(false)
            updateClock()
        }
        if phase == .coachInterrupts { letOpponentMove() }
    }

    /// Der Spieler schließt die Meldung oder das Gespräch selbst. Sonst heißt es `closeTalk`.
    public func dismissTalk() {
        let isUnread = talk?.kind == .mistake && talk?.isOpen == false
        closeTalk()
        // Zu zweit sagt es nichts darüber, was einer allein möchte.
        guard isUnread, mode == .computer, onNudge(.closed) else { return }
        coach?.offerSilence(true)
        updateClock()
    }

    /// Der Live-Coach bleibt, wie er ist.
    public func declineSilence() {
        coach?.offerSilence(false)
        updateClock()
    }

    public func closeRemark() { coach?.closeRemark() }

    /// Nach jeder Änderung der Einstellung aufrufen: Wer den Live-Coach ausschaltet, will auch die Meldung von eben nicht mehr sehen.
    /// Ein Tipp bleibt stehen, um den hat man gebeten.
    public func liveCoachChanged() {
        if offersSilence { declineSilence() }
        guard let talk, talk.kind == .mistake, !isLiveCoachOn(record, talk.side) else { return }
        closeTalk()
    }

    /// Stellung und Zeichnung, von denen der Coach gerade spricht. `nil`, sobald die Partie weitergegangen ist.
    public var coachBoard: (placement: Placement, annotation: BoardAnnotation)? { coach?.board(for: game) }

    private func interrupt(with mistake: GameCoach.Mistake) {
        phase = .coachInterrupts
        let now = ContinuousClock.now
        // iOS lässt der App im Hintergrund nur ein paar Sekunden, und darin muss auch der Gegner noch ziehen.
        let patience = isInBackground ? min(nudgePatience, .seconds(3)) : nudgePatience
        opponentPause = now..<now + patience
        coach?.announce(mistake, in: game)
        // Wer nicht reagiert, spielt einfach weiter.
        thinking = Task { [weak self] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled { self?.letOpponentMove() }
        }
    }

    // MARK: - Ablauf

    private func change(_ edit: @escaping (inout GameRecord) -> Void) { onChange(.applying(to: &record, edit)) }

    /// `before`: Stellung vor dem Zug eines Menschen, den der Live-Coach prüfen soll.
    private func changed(since before: ChessGame? = nil) {
        if mode == .shared { nearby?.follow(game) }
        drawOffer = nil
        let moves = game.moves.map(\.move), outcome = game.outcome, clock = clock.stopped(now: .now), now = Date(), takebacks = link?.takebacks ?? 0
        change {
            $0.moves = moves
            $0.lastMoveAt = now
            $0.outcome = outcome
            $0.clock = clock
            $0.nearby?.takebacks = takebacks
            $0.tidyHandovers()
        }
        advance(since: before)
        // Zuletzt, denn zu zweit kann das Brett hier schon den nächsten Zug melden.
        if mode != .watching { board?.update(game, playerSide: boardSide) }
        offerMissedTalk()
    }

    private func advance(since before: ChessGame? = nil) {
        thinking?.cancel()
        if let outcome = game.outcome {
            phase = .over(outcome)
            return
        }
        if let remote, !remote.isSynced {
            phase = .connecting
            return
        }
        guard !record.isPlayedHere(game.sideToMove) else {
            phase = .playerToMove
            // Während der Spieler überlegt, entsteht die Grundlage für Live-Coach und Tipp.
            if isCoached(game.sideToMove) { coach?.prepare(game) }
            comment(since: before)
            if mode == .computer, isCoached(game.sideToMove) { coach?.opponentPlayed(in: game) }
            return
        }
        phase = .opponentThinking
        // Am anderen Gerät zieht ein Mensch, sein Zug kommt über die Verbindung.
        guard mode == .computer else {
            comment(since: before)
            return
        }
        let pause = thinkTime.duration(for: game, of: record.opponent, remaining: clock.control == nil ? nil : clock.reading(game.sideToMove, now: .now))
        let earliest = max(.now, entrance ?? .now) + (isInBackground ? min(pause, .seconds(2)) : pause)
        earliestReply = earliest
        guard let before, isCoached(before.sideToMove) else { return letOpponentMove(notBefore: earliest) }
        coach?.willCheck()
        thinking = Task { [weak self, coach, game] in
            let mistake = await coach?.check(from: before, to: game, isShared: false)
            guard !Task.isCancelled, let self else { return }
            // Während der Suche kann der Spieler ihn ausgeschaltet haben.
            if let mistake, self.isLiveCoachOn(self.record, before.sideToMove) {
                self.interrupt(with: mistake)
            } else {
                self.letOpponentMove(notBefore: earliest)
            }
        }
    }

    /// Zwischen zwei Menschen hält der Live-Coach niemanden auf, an einem Gerät wie an zweien.
    private func comment(since before: ChessGame?) {
        guard let before, isCoached(before.sideToMove) else { return }
        coach?.comment(from: before, to: game) { [weak self] in self?.isCoached(before.sideToMove) ?? false }
    }

    private func letOpponentMove(notBefore earliest: ContinuousClock.Instant = .now) {
        // Der einzige Weg zu einem Zug des Computers. Für einen Menschen zieht er nie, egal wer hier anklopft.
        guard let config = record.opponent, !game.isOver, !record.isHuman(game.sideToMove) else { return }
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
