import Analysis
import ChessDomain
import Coach
import EngineKit
import Observation

/// Auswertung einer beendeten Partie: erst Stockfish, dann auf Wunsch der Coach.
@MainActor @Observable
public final class ReviewSession {
    public enum State: Equatable, Sendable {
        case idle
        case running(Double)
        case done
        case failed
    }

    public enum ReportState: Equatable, Sendable { case idle, loading, done, failed(CoachError) }

    public struct Answer: Identifiable, Equatable, Sendable {
        public let id: Int
        public let ply: Int
        public let question: String
        public var message: CoachMessage?
        public var error: CoachError?
    }

    public private(set) var record: GameRecord
    public private(set) var game: ChessGame
    /// Aus wessen Sicht Fazit, Highlights und Coach sprechen. Zu zweit umschaltbar.
    public private(set) var side: Side
    public private(set) var state: State
    public private(set) var reportState: ReportState
    public private(set) var answers: [Answer] = []
    /// Wo der Nutzer in der Partie steht. Beide Analysen benutzen denselben Weg.
    public var tour: ReviewTour
    public private(set) var highlights: [Highlight]
    /// Texte ohne Claude, auch ohne Schlüssel und ohne Netz. Kurz `nil`, solange sie im Hintergrund entstehen.
    public private(set) var localReport: CoachReport?

    /// Gezeigte Stellung: Anzahl gespielter Halbzüge.
    public var ply: Int { tour.ply }

    /// Rückfragen beantwortet nur Claude.
    public var canAsk: Bool { coach != nil }
    public var report: CoachReport? { claudeReport ?? localReport }
    public private(set) var verdict: Verdict?
    public var summary: String? { claudeReport?.summary ?? verdict?.text }
    /// Ein Bericht in überholter Sprache zählt als nicht vorhanden und wird bei Bedarf neu geschrieben.
    public var claudeReport: CoachReport? { record[reportFor: side].flatMap { $0.isUpToDate ? $0 : nil } }
    public var isAnswering: Bool { answers.last.map { $0.message == nil && $0.error == nil } ?? false }

    private let isDecidedOnBoard: Bool
    private let reviewer: GameReviewer
    private let coach: (any ChessCoach)?
    private let onChange: @MainActor (GameChange) -> Void
    @ObservationIgnored private var comments: [Int: CoachMessage] = [:]
    @ObservationIgnored private var advice: [Int: String] = [:]
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Coach-Texte und Rückfragen aus der gezeigten Sicht.
    @ObservationIgnored private var reportTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var localReportTask: Task<Void, Never>?

    public init(record: GameRecord, reviewer: GameReviewer, coach: (any ChessCoach)?,
                onChange: @escaping @MainActor (GameChange) -> Void = { _ in }) throws {
        let game = try record.game()
        var record = record
        if let review = record.review {
            for side in Side.allCases { record[reportFor: side] = record[reportFor: side]?.withoutBetterMoves(review, in: game) }
        }
        self.record = record
        self.game = game
        isDecidedOnBoard = (try? ChessGame(startFEN: record.startFEN, moves: record.moves).isOver) ?? false
        side = record.playerSide
        tour = ReviewTour(moveCount: record.moves.count, highlights: [])
        highlights = []
        state = record.review == nil ? .idle : .done
        reportState = record.report?.isUpToDate == true ? .done : .idle
        self.reviewer = reviewer
        self.coach = coach
        self.onChange = onChange
        prepareTour()
    }

    /// Zeigt dieselbe Partie aus Sicht des anderen. Gerechnet wird nichts neu, Claude nur gefragt, wenn der Coach geöffnet wird.
    public func look(from side: Side) {
        guard record.isHuman(side), side != self.side else { return }
        self.side = side
        comments = [:]
        advice = [:]
        answers = []
        localReport = nil
        // Was noch unterwegs ist, gilt der anderen Sicht. Eine laufende Auswertung gehört beiden und läuft weiter.
        reportTasks.forEach { $0.cancel() }
        reportTasks = []
        reportState = claudeReport == nil ? .idle : .done
        prepareTour()
    }

    /// Aus dem Brettspeicher kommt eine Partie oft ohne Ergebnis. Wer es nachträgt, bekommt das passende Fazit.
    /// Ein Matt auf dem Brett lässt sich nicht überschreiben.
    public var canEnterOutcome: Bool { record.isImported && !isDecidedOnBoard }

    public func enter(_ outcome: GameOutcome) {
        guard canEnterOutcome else { return }
        change { $0.outcome = outcome }
        game.restore(outcome: outcome)
        prepareTour()
    }

    private func change(_ edit: @escaping (inout GameRecord) -> Void) { onChange(.applying(to: &record, edit)) }

    private func prepareTour() {
        guard let review = record.review else { return }
        highlights = review.highlights(for: side)
        verdict = review.verdict(for: side, in: game)
        tour = ReviewTour(moveCount: game.moves.count, highlights: highlights.map(\.ply), highlightsOnly: tour.highlightsOnly)
        // Die Motivsuche spielt viele Varianten durch und würde den Hauptthread spürbar aufhalten.
        let game = game, side = side
        let work = Task.detached(priority: .userInitiated) { LocalCoach.report(for: game, review: review, player: side) }
        // Ein älterer Durchlauf kann später fertig werden und brächte den alten Text zurück.
        localReportTask?.cancel()
        localReportTask = Task { [weak self] in
            let report = await work.value
            if !Task.isCancelled { self?.localReport = report }
        }
    }

    /// Zug, der zur gezeigten Stellung geführt hat.
    public var shownMove: ReviewedMove? { move(at: ply) }

    private func move(at ply: Int) -> ReviewedMove? {
        guard ply > 0, let moves = record.review?.moves, moves.indices.contains(ply - 1) else { return nil }
        return moves[ply - 1]
    }

    public var shownHighlight: Highlight? { highlights.first { $0.ply == ply - 1 } }

    /// Überschrift und Text des Coachs zum gezeigten Zug. Claude schreibt nur zu den Highlights.
    public var shownMoment: CoachMoment? {
        guard let move = shownMove, let review = record.review else { return nil }
        if let moment = report?.moments.first(where: { $0.ply == move.ply }) { return moment }
        return CoachMoment(ply: move.ply, title: "", message: comment(on: move.ply, review))
    }

    private func comment(on ply: Int, _ review: GameReview) -> CoachMessage {
        if let known = comments[ply] { return known }
        let comment = LocalCoach.comment(on: ply, of: review, in: game, player: side)
        comments[ply] = comment
        return comment
    }

    /// Der bessere Zug zur gezeigten Stellung, wenn es einen nennenswert besseren gab.
    public var betterMove: MoveWording? {
        betterMove(at: ply).flatMap { MoveWording($0, fen: game.fen(atPly: ply - 1)) }
    }

    /// Mit eigener Stellung statt der gezeigten: Was gerade ausblendet, gehört noch zur vorigen.
    public func betterMove(at ply: Int) -> ChessMove? {
        guard let move = move(at: ply), let best = move.bestMove, best != move.move,
              move.winLoss >= 5 || highlights.contains(where: { $0.ply == move.ply }) else { return nil }
        return best
    }

    /// Was besser gewesen wäre und warum, in ganzen Sätzen.
    public var betterAdvice: String? {
        guard betterMove != nil, let review = record.review else { return nil }
        if let known = advice[ply] { return known }
        let text = LocalCoach.betterAdvice(on: ply - 1, of: review, in: game, player: side)
        advice[ply] = text
        return text
    }

    public func positionAfterBetterMove(at ply: Int) -> Placement? {
        guard let best = betterMove(at: ply), var position = ChessGame(fen: game.fen(atPly: ply - 1)),
              (try? position.play(best)) != nil else { return nil }
        return position.placement
    }

    public func startReview() {
        guard state == .idle || state == .failed else { return }
        state = .running(0)
        let game = game, reviewer = reviewer, elo = record.referenceElo
        let (steps, progress) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        tasks.append(Task { [weak self] in
            for await value in steps {
                if case .running = self?.state { self?.state = .running(value) }
            }
        })
        tasks.append(Task { [weak self] in
            defer { progress.finish() }
            do {
                let review = try await reviewer.review(game, playerElo: elo) { progress.yield($0) }
                guard let self, !Task.isCancelled else { return }
                self.change { $0.review = review }
                self.prepareTour()
                self.state = .done
            } catch {
                self?.state = Task.isCancelled ? .idle : .failed
            }
        })
    }

    /// Lässt Claude die Highlights ausformulieren. Eine schon besprochene Partie kostet keine neue Anfrage.
    public func requestReport() {
        guard let coach, let review = record.review, claudeReport == nil, !highlights.isEmpty, reportState != .loading else { return }
        reportState = .loading
        let game = game, side = side, elo = record.referenceElo
        reportTasks.append(Task { [weak self] in
            do {
                let report = try await coach.report(for: game, review: review, player: side, playerElo: elo)
                guard let self, !Task.isCancelled else { return }
                self.change { $0[reportFor: side] = report }
                self.reportState = .done
            } catch {
                guard !Task.isCancelled else { return }
                self?.reportState = .failed(error as? CoachError ?? .unusableAnswer)
            }
        })
    }

    /// Frage zur gerade gezeigten Stellung.
    public func ask(_ question: String) {
        guard let coach, !isAnswering, let position = try? ChessGame(startFEN: game.startFEN, moves: Array(record.moves.prefix(ply))) else { return }
        let id = answers.count
        let history = answers.filter { $0.ply == ply }.compactMap { answer in
            answer.message.map { CoachExchange(question: answer.question, answer: $0.text) }
        }
        answers.append(Answer(id: id, ply: ply, question: question))
        let side = side, elo = record.referenceElo
        reportTasks.append(Task { [weak self] in
            do {
                let message = try await coach.answer(question, about: position, player: side, playerElo: elo, history: history)
                if !Task.isCancelled { self?.answers[id].message = message }
            } catch {
                if !Task.isCancelled { self?.answers[id].error = error as? CoachError ?? .unusableAnswer }
            }
        })
    }

    public func cancel() {
        (tasks + reportTasks).forEach { $0.cancel() }
        (tasks, reportTasks) = ([], [])
        localReportTask?.cancel()
        if reportState == .loading { reportState = .idle }
    }
}
