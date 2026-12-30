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
        let facts: MoveFacts
        let talk: LocalCoach.MistakeTalk
        /// Stellung vor dem Zug. Nur dorthin zurückgenommen, geht das Gespräch weiter.
        let before: EnginePosition
    }

    /// Das Gespräch zu einer Meldung, auch noch nach dem Zuklappen: Der Coach bezieht sich auf das, was schon gesagt ist.
    private struct Conversation {
        enum Stage { case unopened, talking, retrying, playedOn, reacted }

        let mistake: Mistake
        /// Halbzüge der Partie nach dem Zug, um den es zuletzt ging.
        var ply: Int
        var stage = Stage.unopened
        var script: ConversationScript
        var memory: TalkMemory
        /// Was der Gegner aus dem Zug macht, steht schon da: Er hat geantwortet oder das Modell hat es erklärt.
        var knowsReply = false
        /// Ob der bessere Zug das Schlagen aushält, rechnet die Engine noch.
        var isDoubtOpen: Bool
    }

    private(set) var talk: CoachTalk? { didSet { if talk != oldValue { onAdvice?(talk?.solution) } } }
    private(set) var remark: CoachRemark?
    /// Der letzte Tipp kam nicht zustande, weil die Engine nicht geantwortet hat.
    private(set) var hintFailed = false
    /// Der Zug, den der Coach gerade empfiehlt.
    @ObservationIgnored var onAdvice: ((ChessMove?) -> Void)?
    /// Zu dieser Stellung hat er gerade etwas gesagt, auf Wunsch oder von selbst.
    @ObservationIgnored var onHelp: ((CoachTalk, ChessGame) -> Void)?

    private let analyzer: any PositionAnalyzer
    /// Hilft nur dort nach, wo `LocalCoach` nichts Konkretes weiß.
    private let model: (any ChessCoach)?
    /// So lange darf die Formulierung durch das LLM höchstens aufhalten.
    private let patience: Duration
    /// Schreibt das Gespräch anstelle von `LocalCoach`.
    private let writer: (any ConversationWriter)?
    /// So lange wartet der Spieler nach dem Tippen höchstens auf den `writer`.
    private let writerPatience: Duration
    @ObservationIgnored private var talking: Task<Void, Never>?
    @ObservationIgnored private var conversation: Conversation?
    @ObservationIgnored private var writing: Task<Void, Never>?
    /// Geht weiter, sobald die Texte da sind oder niemand mehr darauf warten will.
    @ObservationIgnored private var onWritten: (() -> Void)?
    /// Dasselbe wie `writing`, solange ein `writer` schreibt, sonst nur die Suche zum Einwand.
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var concluding: Task<Void, Never>?
    @ObservationIgnored private var isRefining = false
    @ObservationIgnored private var knownOutage: CoachError?
    @ObservationIgnored private var evaluations: [(position: EnginePosition, task: Task<PositionEvaluation?, Never>)] = []
    /// Züge, zu denen der Coach schon etwas gesagt hat. Wer sie trotzdem spielt, hat sich entschieden.
    @ObservationIgnored private var excused: Set<EnginePosition> = []

    /// Mit allen Knoten kommt Stockfish überall auf Tiefe 12 und mehr. Darunter hat die Notbremse die Suche abgewürgt, weil das Gerät
    /// ausgelastet war, und der „beste“ Zug ist geraten. Dann lieber einmal länger rechnen als etwas Falsches sagen.
    private static let reliableDepth = 6
    private static let patientLimit = SearchLimit(moveTimeMilliseconds: 5000, nodes: GameReviewer.defaultLimit.nodes)

    init(analyzer: any PositionAnalyzer, model: (any ChessCoach)?, patience: Duration,
         writer: (any ConversationWriter)? = nil, writerPatience: Duration = .seconds(2)) {
        self.analyzer = analyzer
        self.model = model
        self.patience = patience
        self.writer = writer
        self.writerPatience = writerPatience
    }

    // MARK: - Gespräch

    func hint(for game: ChessGame, elo: Int) {
        end()
        // Mit dem Tipp beginnt etwas Neues, das alte Gespräch noch abzurunden würde nur stören.
        conversation = nil
        let side = game.sideToMove
        talk = CoachTalk(kind: .hint, side: side, ply: game.moves.count, teaser: nil, isOpen: true, isWaiting: true)
        talking = Task { [weak self] in
            guard let found = await self?.evaluation(of: game), !Task.isCancelled else {
                if !Task.isCancelled { self?.failHint() }
                return
            }
            let evaluation = LocalCoach.advisable(found, in: game)
            let local = LocalCoach.hints(for: game, evaluation: evaluation)
            // Die Frage ist sofort da. Während der Spieler darüber nachdenkt, entsteht der Rest.
            self?.talk?.upcoming = [local.set.question, local.set.idea, local.set.solution]
            self?.talk?.reveal()
            if let self, let talk = self.talk { self.onHelp?(talk, game) }
            guard !local.isConcrete, let model = self?.model else { return }
            self?.isRefining = true
            do {
                let refined = try await model.hints(following: local.set.question, for: game, evaluation: evaluation, player: side, playerElo: elo)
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
    func showNext() {
        guard let talk, talk.next != nil else { return }
        guard talk.kind == .hint else { return ask(.better) }
        guard isRefining else {
            self.talk?.reveal()
            return
        }
        guard !talk.isWaiting else { return }
        self.talk?.isWaiting = true
        let request = talking
        talking = Task { [weak self, patience] in
            await withTaskCancellationHandler {
                try? await Task.sleep(for: patience)
            } onCancel: { request?.cancel() }
            guard !Task.isCancelled, let self, self.isRefining else { return }
            request?.cancel()
            self.finishRefining()
        }
    }

    /// Klappt die Bemerkung zum letzten Zug auf.
    func open(elo: Int) {
        guard let talk, !talk.isOpen, conversation != nil else { return }
        self.talk?.isOpen = true
        conversation?.stage = .talking
        whenWritten { [weak self] in
            guard let self, let conversation else { return }
            say(conversation.script.problem, answering: nil)
            if writer == nil, !conversation.mistake.talk.isConcrete, let model { explain(conversation.mistake.facts, by: model, elo: elo) }
        }
    }

    /// Ohne klares Motiv erklärt das Modell den Zug, zusätzlich zum lokalen Satz.
    private func explain(_ facts: MoveFacts, by model: any ChessCoach, elo: Int) {
        talk?.isWaiting = true
        talking = Task { [weak self] in
            do {
                let message = try await model.explain(facts, playerElo: elo)
                guard !Task.isCancelled else { return }
                self?.talk?.turns.append(.init(message: message))
                self?.conversation?.memory.said.append(message.text)
                self?.conversation?.knowsReply = true
            } catch {
                guard !Task.isCancelled else { return }
                self?.explainOutage(error)
            }
            self?.talk?.isWaiting = false
            self?.offerQuestions()
        }
    }

    /// Stellt eine der angebotenen Fragen.
    func ask(_ kind: TalkQuestion) {
        guard let talk, talk.asking == nil, let question = talk.questions.first(where: { $0.kind == kind }) else { return }
        // Eine noch ausstehende Erklärung des Zugs käme jetzt zu spät.
        talking?.cancel()
        self.talk?.asking = question
        self.talk?.questions = []
        whenWritten { [weak self] in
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
        return conversation.script.answers[question]?.adding(to: conversation.memory.said)
    }

    private func offerQuestions() {
        guard let conversation, let talk, talk.kind == .mistake, talk.isOpen, !talk.turns.isEmpty, talk.asking == nil else { return }
        let last = conversation.memory.asked.last
        // Sonst stünde kurz eine Frage da, die gleich einer anderen weicht.
        if last == .better, conversation.isDoubtOpen { return }
        let open = TalkQuestion.following(last).filter { answer(to: $0) != nil }
        // Nach dem besseren Zug kommt nur eine Frage in Betracht: Der Einwand geht dem Ausblick vor.
        self.talk?.questions = open.prefix(last == nil ? 2 : 1).map { .init(kind: $0, text: conversation.memory.situation.text(of: $0, after: last)) }
    }

    // MARK: - Texte vom Modell

    /// Rechnet den Einwand durch und lässt das Gespräch schreiben, während der Spieler die Meldung liest.
    private func write() {
        guard let situation = conversation?.memory.situation else { return }
        let isWritten = writer != nil
        let objection = Task { [weak self] in await self?.objection(for: situation) }
        let request = Task { [weak self, writer] in
            var situation = situation
            situation.objection = await objection.value
            guard !Task.isCancelled else { return }
            self?.conversation?.memory.situation = situation
            self?.conversation?.script = LocalCoach.script(for: situation)
            self?.conversation?.isDoubtOpen = false
            guard let writer else {
                self?.offerQuestions()
                return
            }
            do {
                let script = try await writer.script(for: situation)
                if !Task.isCancelled { self?.finishWriting(script) }
            } catch {
                guard !Task.isCancelled else { return }
                self?.explainOutage(error)
                self?.finishWriting(nil)
            }
        }
        writing = isWritten ? request : nil
        preparing = request
    }

    private func objection(for situation: TalkSituation) async -> Objection? {
        guard let (reply, after) = situation.naiveReply, let best = await evaluation(of: after)?.best else { return nil }
        return Objection(reply: reply, after: after, score: best.score, line: best.pv.compactMap(ChessMove.init(uci:)))
    }

    private func whenWritten(_ next: @escaping () -> Void) {
        guard writing != nil else { return next() }
        talk?.isWaiting = true
        onWritten = next
        talking = Task { [weak self, writerPatience] in
            try? await Task.sleep(for: writerPatience)
            if !Task.isCancelled { self?.finishWriting(nil) }
        }
    }

    private func finishWriting(_ script: ConversationScript?) {
        guard writing != nil else { return }
        writing?.cancel()
        writing = nil
        if let script {
            conversation?.script.problem = script.problem
            conversation?.script.answers.merge(script.answers) { _, new in new }
        }
        guard let next = onWritten else { return offerQuestions() }
        onWritten = nil
        talking?.cancel()
        talk?.isWaiting = false
        next()
    }

    func end() {
        talking?.cancel()
        preparing?.cancel()
        concluding?.cancel()
        writing = nil
        onWritten = nil
        isRefining = false
        talk = nil
        remark = nil
        hintFailed = false
    }

    // MARK: - Nach dem Gespräch

    /// Der Spieler klappt die Meldung zu und bleibt bei seinem Zug.
    func close(in game: ChessGame) {
        let isCurrent = conversation?.stage == .talking && conversation?.ply == game.moves.count
        go(on: isCurrent, .playedOn)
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
        guard conversation?.stage == .retrying, let first = conversation?.mistake.facts else { return }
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
        remark = CoachRemark(side: facts.side, messages: [message])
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
            remark = CoachRemark(side: memory.situation.facts.side, messages: (remark?.messages ?? []) + [message])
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
        guard let talk, talk.isOpen, talk.ply == game.moves.count else { return nil }
        let turn = talk.turns.last { $0.message.annotation != .none }
        return (turn?.placement ?? game.placement, turn?.message.annotation ?? .none)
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

    // MARK: - Schwache Züge

    /// Rechnet vor, während der Spieler überlegt.
    func prepare(_ game: ChessGame) { Task { _ = await evaluation(of: game) } }

    /// Prüft den Zug zwischen beiden Stellungen. `nil`, wenn der Spieler ihn nicht überdenken muss; hat er davor zurückgenommen, reagiert der Coach darauf.
    func check(from before: ChessGame, to after: ChessGame) async -> Mistake? {
        let isRetry = conversation?.stage == .retrying, isExcused = excused.contains(EnginePosition(after))
        guard isRetry || !isExcused, let facts = await assess(from: before, to: after), !Task.isCancelled else { return nil }
        if !isExcused, facts.deservesNudge { return Mistake(facts: facts, talk: LocalCoach.mistake(facts), before: EnginePosition(before)) }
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

    /// Meldet sich zugeklappt zum letzten Zug von `game`. `isShared`: Zu zweit liest der Gegner mit.
    func announce(_ found: Mistake, in game: ChessGame, isShared: Bool) {
        excused.insert(EnginePosition(game))
        let situation = TalkSituation(found.facts, isShared: isShared)
        conversation = Conversation(mistake: found, ply: game.moves.count, script: LocalCoach.script(for: situation), memory: TalkMemory(situation),
                                    isDoubtOpen: situation.naiveReply != nil)
        talk = CoachTalk(kind: .mistake, side: found.facts.side, ply: game.moves.count, teaser: found.talk.teaser, isOpen: false, isWaiting: false)
        if let talk { onHelp?(talk, game) }
        write()
    }

    /// Prüft und meldet sich von selbst, ohne jemanden aufzuhalten. Geht die Partie vorher weiter, fällt die Meldung weg,
    /// ebenso, wenn sie nach der Suche nicht mehr gewünscht ist.
    func comment(from before: ChessGame, to after: ChessGame, isWanted: @escaping @MainActor () -> Bool) {
        talking = Task { [weak self] in
            guard let mistake = await self?.check(from: before, to: after), !Task.isCancelled, isWanted() else { return }
            self?.announce(mistake, in: after, isShared: true)
        }
    }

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
