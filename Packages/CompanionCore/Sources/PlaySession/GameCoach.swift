import Analysis
import ChessDomain
import Coach
import EngineKit
import Foundation
import Observation

/// Das Gespräch mit dem Coach während der Partie: Tipp auf Wunsch und Bemerkung zu einem schwachen Zug.
/// Kennt nur Stellungen. Wann er sich melden darf und wer solange wartet, entscheidet `GameSession`.
@MainActor @Observable
final class GameCoach {
    struct Mistake {
        let situation: TalkSituation
        /// Stellung vor dem Zug. Nur dorthin zurückgenommen, geht das Gespräch weiter.
        let before: EnginePosition
    }

    /// Das Gespräch zu einer Meldung, auch noch nach dem Zuklappen: Der Coach bezieht sich auf das, was schon gesagt ist.
    private struct Conversation {
        enum Stage { case unopened, talking, retrying, playedOn, reacted }

        let mistake: Mistake
        /// Stellung nach dem Zug, um den es geht.
        let placement: Placement
        /// Halbzüge der Partie nach dem Zug, um den es zuletzt ging.
        var ply: Int
        var stage = Stage.unopened
        /// `nil`, bis nachgerechnet ist.
        var script: ConversationScript?
        var memory: TalkMemory
        /// Was der Gegner aus dem Zug macht, steht schon da: Er hat geantwortet oder das Modell hat es erklärt.
        var knowsReply = false
    }

    private(set) var talk: CoachTalk? { didSet { if talk != oldValue { onAdvice?(talk?.solution) } } }
    private(set) var remark: CoachRemark?
    /// Prüft den Zug nach dem Zurücknehmen, gleich kommt meist eine Bemerkung.
    private(set) var isReacting = false
    /// Der letzte Tipp kam nicht zustande, weil die Engine nicht geantwortet hat.
    private(set) var hintFailed = false
    /// Fragt, ob die Meldungen stören, siehe `NudgeHabit`.
    private(set) var offersSilence = false
    /// Der Zug, den der Coach gerade empfiehlt.
    @ObservationIgnored var onAdvice: ((ChessMove?) -> Void)?
    /// Zu dieser Stellung hat er gerade etwas gesagt, auf Wunsch oder von selbst.
    @ObservationIgnored var onHelp: ((CoachTalk, ChessGame) -> Void)?
    /// Ob in dieser Partie alle Fragen zu einer Meldung offen sind, siehe `CoachAllowance`.
    @ObservationIgnored var asksFreely: () -> Bool = { true }
    /// Der Spieler hat zu einer Meldung etwas gefragt.
    @ObservationIgnored var onQuestion: (() -> Void)?

    private let analyzer: any PositionAnalyzer
    /// Formuliert, was `LocalCoach` weiß, mit einem Sprachmodell.
    private let writer: (any ConversationWriter)?
    /// So lange wartet der Spieler nach dem Tippen höchstens auf Nachrechnung und Modell.
    private let patience: Duration
    @ObservationIgnored private var talking: Task<Void, Never>?
    @ObservationIgnored private var conversation: Conversation?
    /// Rechnet nach, was der Coach gleich behauptet.
    @ObservationIgnored private var studying: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Void, Never>?
    /// Antwort auf „Und wenn er zurückschlägt?“ nach einem Tipp.
    @ObservationIgnored private var doubt: (question: CoachTalk.Question, answer: CoachAnswer)?
    /// Geht weiter, sobald da ist, was der Spieler braucht, oder er lange genug gewartet hat.
    @ObservationIgnored private var waiting: (need: Need, next: () -> Void, timer: Task<Void, Never>)?
    @ObservationIgnored private var concluding: Task<Void, Never>?
    @ObservationIgnored private var knownOutage: CoachError?
    @ObservationIgnored private var evaluations: [(position: EnginePosition, task: Task<PositionEvaluation?, Never>)] = []
    /// Züge, zu denen der Coach schon etwas gesagt hat. Wer sie trotzdem spielt, hat sich entschieden.
    @ObservationIgnored private var excused: Set<EnginePosition> = []

    /// Mit allen Knoten kommt Stockfish überall auf Tiefe 12 und mehr. Darunter hat die Notbremse die Suche abgewürgt, weil das Gerät
    /// ausgelastet war, und der „beste“ Zug ist geraten. Dann lieber einmal länger rechnen als etwas Falsches sagen.
    private static let reliableDepth = 6
    private static let patientLimit = SearchLimit(moveTimeMilliseconds: 5000, nodes: GameReviewer.defaultLimit.nodes)

    init(analyzer: any PositionAnalyzer, writer: (any ConversationWriter)?, patience: Duration) {
        self.analyzer = analyzer
        self.writer = writer
        self.patience = patience
    }

    // MARK: - Gespräch

    /// `isShared`: Zu zweit liest der Gegner mit.
    func hint(for game: ChessGame, elo: Int, isShared: Bool) {
        end()
        // Mit dem Tipp beginnt etwas Neues, das alte Gespräch noch abzurunden würde nur stören.
        conversation = nil
        let side = game.sideToMove
        talk = CoachTalk(kind: .hint, side: side, ply: game.moves.count, teaser: nil, isOpen: true, isWaiting: true)
        studying = Task { [weak self, analyzer] in
            guard let found = await self?.evaluation(of: game), !Task.isCancelled else {
                if !Task.isCancelled { self?.failHint() }
                return
            }
            let evaluation = LocalCoach.advisable(found, in: game)
            // Die Frage ist sofort da. Während der Spieler darüber nachdenkt, entsteht der Rest.
            self?.prepare(HintScript(set: LocalCoach.hints(for: game, evaluation: evaluation).set), nil, in: game)
            self?.reveal()
            if let self, let talk = self.talk { self.onHelp?(talk, game) }
            // Rechnet nach, ob der Zug hält, und was wäre, wenn der Gegner die Figur schlägt.
            let study = await Study.of(evaluation, in: game, engine: analyzer)
            guard !Task.isCancelled, let self else { return }
            var script: HintScript?
            if let study {
                let found = LocalCoach.hints(for: game, evaluation: evaluation, study: study)
                script = HintScript(set: found.set, objection: isShared ? nil : found.objection)
                script.map { self.prepare($0, study, in: game) }
            }
            studying = nil
            if let script, let study {
                write { [weak self, writer] in
                    guard let written = try await writer?.hints(for: game, evaluation: study.checked(evaluation), study: study, from: script, playerElo: elo) else { return }
                    if !Task.isCancelled { self?.prepare(written, study, in: game) }
                }
            }
            goOn()
        }
    }

    /// Legt die Stufen bereit, die noch nicht aufgedeckt sind.
    private func prepare(_ script: HintScript, _ study: Study?, in game: ChessGame) {
        guard let talk else { return }
        let shown = talk.turns.count { $0.question == nil }
        self.talk?.upcoming = Array([script.set.question, script.set.idea, script.set.solution].dropFirst(shown))
        if let objection = script.objection, let move = study?.move, let board = study?.retaliated(in: game) {
            doubt = (.init(kind: .objection, text: TalkQuestion.objection(to: move, in: game)), CoachAnswer(objection, on: board))
        }
    }

    /// Deckt die nächste Stufe des Tipps auf. Steht der Zug da, darf man an ihm zweifeln.
    private func reveal() {
        talk?.reveal()
        if let doubt, let talk, talk.kind == .hint, talk.upcoming.isEmpty { self.talk?.questions = [doubt.question] }
    }

    /// Klappt die nächste, meist schon vorgeladene Stufe des Tipps auf.
    func showNext() {
        guard let talk, talk.next != nil, !talk.isWaiting else { return }
        when(.texts) { [weak self] in self?.reveal() }
    }

    /// Klappt die Bemerkung zum letzten Zug auf. `looksBack`: Inzwischen hat der Gegner gezogen.
    func open(elo: Int, looksBack: Bool) {
        guard let talk, !talk.isOpen, conversation != nil else { return }
        self.talk?.isOpen = true
        self.talk?.looksBack = looksBack
        conversation?.stage = .talking
        when(.study) { [weak self] in
            guard let self, let conversation else { return }
            // Dauert das Nachrechnen zu lange, gilt, was die Prüfung des Zugs ergeben hat.
            let script = conversation.script ?? LocalCoach.script(for: conversation.memory.situation)
            self.conversation?.script = script
            say(script.problem, answering: nil)
            rewrite(script, for: conversation.memory.situation, elo: elo)
        }
    }

    /// Erst jetzt, weil viele Meldungen ungelesen bleiben. Was dasteht, ändert sich nicht mehr, nur die Antworten auf die nächsten Fragen.
    private func rewrite(_ script: ConversationScript, for situation: TalkSituation, elo: Int) {
        let isVague = !situation.talk.isConcrete
        write { [weak self, writer] in
            guard let written = try await writer?.script(for: situation, from: script, playerElo: elo), !Task.isCancelled, let self else { return }
            conversation?.script = written
            // Wer schon weitergefragt hat, will die Ursache nicht mehr genauer wissen.
            guard let explanation = written.explanation, conversation?.memory.asked.isEmpty == true, talk?.asking == nil else { return }
            talk?.turns.append(.init(message: explanation))
            conversation?.memory.said.append(explanation.text)
            conversation?.knowsReply = true
        }
        // Zur allgemeinen Ursache kommt gleich noch eine genauere.
        if isVague, writing != nil { talk?.isWaiting = true }
    }

    /// Stellt eine der angebotenen Fragen.
    func ask(_ kind: TalkQuestion) {
        guard let talk, talk.asking == nil, let question = talk.questions.first(where: { $0.kind == kind }) else { return }
        self.talk?.questions = []
        self.talk?.lockedQuestion = nil
        if let doubt, talk.kind == .hint {
            self.talk?.turns.append(.init(question: question, message: doubt.answer.message, placement: doubt.answer.placement))
            return
        }
        self.talk?.asking = question
        onQuestion?()
        when(.texts) { [weak self] in
            guard let self else { return }
            conversation?.memory.asked.append(kind)
            if let answer = answer(to: kind) { say(answer, answering: question) }
            self.talk?.asking = nil
            offerQuestions()
        }
    }

    private func say(_ answer: CoachAnswer, answering question: CoachTalk.Question?) {
        talk?.turns.append(.init(question: question, message: answer.message, placement: answer.placement))
        talk?.isWaiting = false
        conversation?.memory.said.append(answer.message.text)
        offerQuestions()
    }

    /// `nil`, wenn die Frage nicht passt oder die Antwort nichts Neues sagt.
    private func answer(to question: TalkQuestion) -> CoachAnswer? {
        guard let conversation, conversation.memory.situation.allows(question, knowsReply: conversation.knowsReply) else { return nil }
        return conversation.script?.answers[question]?.adding(to: conversation.memory.said)
    }

    func offerQuestions() {
        guard let conversation, let talk, talk.kind == .mistake, talk.isOpen, !talk.turns.isEmpty, talk.asking == nil else { return }
        let asked = conversation.memory.asked, last = asked.last
        let open = TalkQuestion.following(last).filter { answer(to: $0) != nil }
        // Nach dem besseren Zug kommt nur eine Frage in Betracht: Der Einwand geht dem Ausblick vor.
        let next = open.prefix(last == nil ? 2 : 1).map { CoachTalk.Question(kind: $0, text: conversation.memory.situation.text(of: $0, after: last)) }
        let isLocked = { [isUnlimited = asksFreely()] (question: CoachTalk.Question) in !isUnlimited && !CoachAllowance.isFree(question.kind, after: asked) }
        self.talk?.questions = next.filter { !isLocked($0) }
        self.talk?.lockedQuestion = next.first(where: isLocked)
    }

    // MARK: - Texte vorbereiten

    /// Was fertig sein muss, damit es weitergeht.
    private enum Need { case study, texts }

    private func isMissing(_ need: Need) -> Bool { studying != nil || need == .texts && writing != nil }

    private func when(_ need: Need, _ next: @escaping () -> Void) {
        guard isMissing(need) else { return next() }
        talk?.isWaiting = true
        waiting = (need, next, Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled, let self else { return }
            // Ein Zug, der erst danach errechnet wird, könnte dem widersprechen, was gleich dasteht.
            // Was das Modell schreibt, handelt immer vom selben Zug und gilt dann für die nächste Frage.
            studying?.cancel()
            studying = nil
            resume()
        })
    }

    /// Nach jedem Schritt der Vorbereitung.
    private func goOn() {
        if let waiting, !isMissing(waiting.need) { resume() }
    }

    private func resume() {
        guard let waiting else { return }
        self.waiting = nil
        waiting.timer.cancel()
        talk?.isWaiting = false
        waiting.next()
    }

    /// Fragt das Modell. Fällt es aus, bleibt es bei den Texten von `LocalCoach`.
    private func write(_ request: @escaping @MainActor () async throws -> Void) {
        guard writer != nil else { return }
        writing = Task { [weak self] in
            do {
                try await request()
            } catch {
                if !Task.isCancelled { self?.explainOutage(error) }
            }
            guard !Task.isCancelled, let self else { return }
            writing = nil
            if waiting == nil { talk?.isWaiting = false }
            goOn()
            offerQuestions()
        }
    }

    /// Rechnet nach, während der Spieler die Meldung liest.
    private func study() {
        guard let first = conversation?.memory.situation else { return }
        studying = Task { [weak self, analyzer] in
            let (situation, script) = await Self.study(first, engine: analyzer)
            guard !Task.isCancelled, let self else { return }
            conversation?.memory.situation = situation
            conversation?.script = script
            studying = nil
            goOn()
        }
    }

    // Abseits der Oberfläche: Für die Texte spielt der Coach etliche Varianten durch.

    private nonisolated static func situation(_ facts: MoveFacts, isShared: Bool) async -> TalkSituation { TalkSituation(facts, isShared: isShared) }

    private nonisolated static func study(_ first: TalkSituation, engine: any PositionAnalyzer) async -> (TalkSituation, ConversationScript) {
        let situation = await TalkSituation(first.facts, isShared: first.isShared, study: Study.of(first.facts, engine: engine))
        return (situation, LocalCoach.script(for: situation))
    }

    func end() {
        [talking, studying, writing, waiting?.timer, concluding].forEach { $0?.cancel() }
        studying = nil
        writing = nil
        waiting = nil
        doubt = nil
        talk = nil
        remark = nil
        hintFailed = false
        offersSilence = false
    }

    func offerSilence(_ isOffered: Bool) { offersSilence = isOffered }

    // MARK: - Nach dem Gespräch

    /// Der Spieler klappt die Meldung zu und bleibt bei seinem Zug.
    func close(in game: ChessGame) {
        let isCurrent = conversation?.stage == .talking && conversation?.ply == game.moves.count
        go(on: isCurrent, .playedOn)
    }

    /// Der Spieler schließt die Bemerkung danach. Damit ist die Sache erledigt, auch ein zweiter Satz käme ungebeten.
    func closeRemark() {
        guard remark != nil else { return }
        concluding?.cancel()
        conversation = nil
        remark = nil
    }

    /// `game`: Stand nach dem Zurücknehmen.
    func tookBack(to game: ChessGame) {
        let isOpened = conversation?.stage == .talking || conversation?.stage == .playedOn || conversation?.stage == .retrying
        go(on: isOpened && isBeforeMistake(game), .retrying)
    }

    /// Ein Mensch hat in `game` gezogen.
    func played(from game: ChessGame) { go(on: conversation?.stage == .retrying && isBeforeMistake(game), .retrying) }

    /// Räumt den Bildschirm auf. Nur wenn das Gespräch weitergeht, kommt der Coach noch einmal darauf zurück.
    private func go(on continues: Bool, _ stage: Conversation.Stage) {
        if continues { conversation?.stage = stage } else { conversation = nil }
        end()
    }

    private func isBeforeMistake(_ game: ChessGame) -> Bool { conversation?.mistake.before == EnginePosition(game) }

    private func react(to facts: MoveFacts, in game: ChessGame) {
        guard conversation?.stage == .retrying, let first = conversation?.mistake.situation.facts else { return }
        conversation?.ply = game.moves.count
        // Doch derselbe Zug: Der Spieler hat sich entschieden.
        guard facts.move != first.move else {
            conversation?.stage = .playedOn
            return
        }
        conversation?.memory.retry = facts
        guard let memory = conversation?.memory, let message = LocalCoach.reaction(to: facts, after: memory) else {
            conversation = nil
            return
        }
        conversation?.stage = .reacted
        conversation?.memory.said.append(message.text)
        remark = CoachRemark(side: facts.side, messages: [message], isPraise: memory.isFoundAlone(facts.move))
    }

    /// Der Gegner hat geantwortet, der Spieler ist wieder am Zug.
    func opponentPlayed(in game: ChessGame) {
        guard let conversation, conversation.ply == game.moves.count - 1 else { return }
        guard conversation.stage == .playedOn || conversation.stage == .reacted else {
            self.conversation?.knowsReply = true
            offerQuestions()
            return
        }
        self.conversation = nil
        let memory = conversation.memory
        guard !memory.situation.isShared else { return }
        concluding = Task { [weak self] in
            guard let now = await self?.evaluation(of: game), !Task.isCancelled else { return }
            var threat: PositionEvaluation?
            if memory.retry == nil, let turned = LocalCoach.flipped(game) { threat = await self?.evaluation(of: turned) }
            guard !Task.isCancelled, let self, let message = LocalCoach.conclusion(memory, in: game, evaluation: now, threat: threat) else { return }
            remark = CoachRemark(side: memory.situation.facts.side, messages: (remark?.messages ?? []) + [message], isPraise: remark?.isPraise ?? false)
        }
    }

    /// Beendet auch das Rechnen im Hintergrund.
    func stop() {
        end()
        conversation = nil
        evaluations.forEach { $0.task.cancel() }
        evaluations = []
    }

    /// Stellung und Zeichnung, von denen der Coach gerade spricht. `nil`, sobald die Partie weitergegangen ist.
    func board(for game: ChessGame) -> (placement: Placement, annotation: BoardAnnotation)? {
        guard let talk, talk.isOpen, talk.looksBack || talk.ply == game.moves.count else { return nil }
        let turn = talk.turns.last { $0.message.annotation != .none }
        let own = talk.looksBack ? conversation?.placement : nil
        return (turn?.placement ?? own ?? game.placement, turn?.message.annotation ?? .none)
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

    // MARK: - Schwache Züge

    /// Rechnet vor, während der Spieler überlegt.
    func prepare(_ game: ChessGame) { Task { _ = await evaluation(of: game) } }

    /// Direkt mit dem Zug aufrufen, `check` beginnt erst einen Moment später. Bis dahin blitzte sonst auf, was der Bemerkung gleich weicht.
    func willCheck() { isReacting = conversation?.stage == .retrying }

    /// Prüft den Zug zwischen beiden Stellungen. `nil`, wenn der Spieler ihn nicht überdenken muss; hat er davor zurückgenommen, reagiert der Coach darauf.
    /// `isShared`: Zu zweit liest der Gegner mit.
    func check(from before: ChessGame, to after: ChessGame, isShared: Bool) async -> Mistake? {
        let isRetry = conversation?.stage == .retrying, isExcused = excused.contains(EnginePosition(after))
        defer { isReacting = false }
        guard isRetry || !isExcused, let facts = await assess(from: before, to: after), !Task.isCancelled else { return nil }
        if !isExcused, facts.deservesNudge { return await Mistake(situation: Self.situation(facts, isShared: isShared), before: EnginePosition(before)) }
        react(to: facts, in: after)
        return nil
    }

    private func assess(from before: ChessGame, to after: ChessGame) async -> MoveFacts? {
        guard let move = after.lastMove?.move, let prior = await evaluation(of: before), let best = prior.best else { return nil }
        let score: Score, reply: [String]
        if let line = prior.lines.first(where: { $0.pv.first == move.uci }) {
            // Der Zug war unter den geprüften Varianten, eine zweite Suche ist unnötig.
            (score, reply) = (line.score, Array(line.pv.dropFirst()))
        } else {
            guard !Task.isCancelled, let answer = await evaluation(of: after)?.best else { return nil }
            (score, reply) = (answer.score.negated, answer.pv)
        }
        return MoveFacts(before: before, move: move, scoreBefore: best.score, scoreAfter: score,
                         best: best.pv.compactMap(ChessMove.init(uci:)), reply: reply.compactMap(ChessMove.init(uci:)))
    }

    /// Meldet sich zugeklappt zum letzten Zug von `game`.
    func announce(_ found: Mistake, in game: ChessGame) {
        excused.insert(EnginePosition(game))
        conversation = Conversation(mistake: found, placement: game.placement, ply: game.moves.count, memory: TalkMemory(found.situation))
        talk = CoachTalk(kind: .mistake, side: found.situation.facts.side, ply: game.moves.count, teaser: found.situation.talk.teaser, isOpen: false, isWaiting: false)
        if let talk { onHelp?(talk, game) }
        study()
    }

    /// Prüft und meldet sich von selbst, ohne jemanden aufzuhalten. Geht die Partie vorher weiter, fällt die Meldung weg,
    /// ebenso, wenn sie nach der Suche nicht mehr gewünscht ist.
    func comment(from before: ChessGame, to after: ChessGame, isWanted: @escaping @MainActor () -> Bool) {
        willCheck()
        talking = Task { [weak self] in
            guard let mistake = await self?.check(from: before, to: after, isShared: true), !Task.isCancelled, isWanted() else { return }
            self?.announce(mistake, in: after)
        }
    }

    /// Aus Sicht der Seite am Zug.
    func score(of game: ChessGame) async -> Score? { await evaluation(of: game)?.best?.score }

    /// Jede Stellung wird höchstens einmal geprüft: für den Tipp, für den Live-Coach und nach dem Zurücknehmen.
    private func evaluation(of game: ChessGame) async -> PositionEvaluation? {
        let position = EnginePosition(game)
        if let known = evaluations.first(where: { $0.position == position }) { return await known.task.value }
        let task = Task { [analyzer] () -> PositionEvaluation? in
            guard let quick = try? await analyzer.evaluate(position, limit: GameReviewer.defaultLimit, multiPV: 3) else { return nil }
            guard let best = quick.best, !best.pv.isEmpty, best.depth < Self.reliableDepth, !Task.isCancelled else { return quick }
            return (try? await analyzer.evaluate(position, limit: Self.patientLimit, multiPV: 3)) ?? quick
        }
        evaluations.append((position, task))
        if evaluations.count > 8 { evaluations.removeFirst().task.cancel() }
        let result = await task.value
        if result == nil { evaluations.removeAll { $0.position == position } }
        return result
    }
}
