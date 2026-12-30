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
    }

    private(set) var talk: CoachTalk? { didSet { if talk != oldValue { onAdvice?(talk?.solution) } } }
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
    @ObservationIgnored private var talking: Task<Void, Never>?
    @ObservationIgnored private var isRefining = false
    @ObservationIgnored private var knownOutage: CoachError?
    @ObservationIgnored private var evaluations: [(position: EnginePosition, task: Task<PositionEvaluation?, Never>)] = []
    @ObservationIgnored private var mistake: Mistake?
    /// Züge, zu denen der Coach schon etwas gesagt hat. Wer sie trotzdem spielt, hat sich entschieden.
    @ObservationIgnored private var excused: Set<EnginePosition> = []

    /// Mit allen Knoten kommt Stockfish überall auf Tiefe 12 und mehr. Darunter hat die Notbremse die Suche abgewürgt, weil das Gerät
    /// ausgelastet war, und der „beste“ Zug ist geraten. Dann lieber einmal länger rechnen als etwas Falsches sagen.
    private static let reliableDepth = 6
    private static let patientLimit = SearchLimit(moveTimeMilliseconds: 5000, nodes: GameReviewer.defaultLimit.nodes)

    init(analyzer: any PositionAnalyzer, model: (any ChessCoach)?, patience: Duration) {
        self.analyzer = analyzer
        self.model = model
        self.patience = patience
    }

    // MARK: - Gespräch

    func hint(for game: ChessGame, elo: Int) {
        end()
        let side = game.sideToMove
        talk = CoachTalk(kind: .hint, side: side, ply: game.moves.count, teaser: nil, isOpen: true, messages: [], isWaiting: true, upcoming: [])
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
        guard talk.kind == .hint, isRefining else {
            // Der bessere Zug steht fest; eine noch ausstehende Erklärung davor wäre jetzt fehl am Platz.
            talking?.cancel()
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
        guard let talk, !talk.isOpen else { return }
        self.talk?.isOpen = true
        self.talk?.reveal()
        guard let mistake, !mistake.talk.isConcrete, let model else { return }
        self.talk?.isWaiting = true
        talking = Task { [weak self] in
            do {
                let message = try await model.explain(mistake.facts, playerElo: elo)
                guard !Task.isCancelled else { return }
                self?.talk?.messages.append(message)
            } catch {
                guard !Task.isCancelled else { return }
                self?.explainOutage(error)
            }
            self?.talk?.isWaiting = false
        }
    }

    func end() {
        talking?.cancel()
        isRefining = false
        talk = nil
        mistake = nil
        hintFailed = false
    }

    /// Beendet auch das Rechnen im Hintergrund.
    func stop() {
        end()
        evaluations.forEach { $0.task.cancel() }
        evaluations = []
    }

    /// Stellung und Zeichnung, von denen der Coach gerade spricht. `nil`, sobald die Partie weitergegangen ist.
    func board(for game: ChessGame) -> (placement: Placement, annotation: BoardAnnotation)? {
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

    // MARK: - Schwache Züge

    /// Rechnet vor, während der Spieler überlegt.
    func prepare(_ game: ChessGame) { Task { _ = await evaluation(of: game) } }

    /// Prüft den Zug zwischen beiden Stellungen. `nil`, wenn es nichts zu sagen gibt.
    func findMistake(from before: ChessGame, to after: ChessGame) async -> Mistake? {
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
        return Mistake(facts: facts, talk: LocalCoach.mistake(facts))
    }

    /// Meldet sich zugeklappt zum letzten Zug von `game`.
    func announce(_ found: Mistake, in game: ChessGame) {
        excused.insert(EnginePosition(game))
        mistake = found
        talk = CoachTalk(kind: .mistake, side: found.facts.side, ply: game.moves.count, teaser: found.talk.teaser, isOpen: false, messages: [],
                         isWaiting: false, upcoming: [found.talk.problem, found.talk.better])
        if let talk { onHelp?(talk, game) }
    }

    /// Prüft und meldet sich von selbst, ohne jemanden aufzuhalten. Geht die Partie vorher weiter, fällt die Meldung weg,
    /// ebenso, wenn sie nach der Suche nicht mehr gewünscht ist.
    func comment(from before: ChessGame, to after: ChessGame, isWanted: @escaping @MainActor () -> Bool) {
        talking = Task { [weak self] in
            guard let mistake = await self?.findMistake(from: before, to: after), !Task.isCancelled, isWanted() else { return }
            self?.announce(mistake, in: after)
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
        if evaluations.count > 4 { evaluations.removeFirst().task.cancel() }
        let result = await task.value
        if result == nil { evaluations.removeAll { $0.position == position } }
        return result
    }
}
