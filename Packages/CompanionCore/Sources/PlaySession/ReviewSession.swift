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

    /// Eine gestellte Frage. Ohne Text und ohne Fehler ist der Coach noch dabei.
    public struct Answer: Equatable, Sendable {
        public let ply: Int
        public let question: CoachQuestion
        public var message: CoachMessage?
        public var error: CoachError?
    }

    /// Was das Brett zu einem Zug zeigt.
    public enum Showing: Hashable, Sendable {
        case played, better
        /// Züge, die der Nutzer an derselben Stelle stattdessen ausprobiert.
        case line([ChessMove])

        public static func attempt(_ move: ChessMove) -> Showing { .line([move]) }
    }

    public private(set) var record: GameRecord
    public private(set) var game: ChessGame
    /// Aus wessen Sicht Highlights und Coach sprechen. Zu zweit umschaltbar.
    public private(set) var side: Side
    public private(set) var state: State
    public private(set) var reportState: ReportState
    /// In der Reihenfolge, in der gefragt wurde.
    public private(set) var answers: [Answer] = []
    /// Wo der Nutzer in der Partie steht. Beide Analysen benutzen denselben Weg.
    public var tour: ReviewTour
    public private(set) var highlights: [Highlight]
    /// Texte des eingebauten Coachs, auch ohne Zugang zur KI und ohne Netz. Kurz `nil`, solange sie im Hintergrund entstehen.
    public private(set) var localReport: CoachReport?

    /// Gezeigte Stellung: Anzahl gespielter Halbzüge.
    public var ply: Int { tour.ply }

    public var report: CoachReport? { modelReport ?? localReport }
    /// Zu zweit für beide dasselbe, mit Namen oder Farben statt „du“.
    public private(set) var verdict: Verdict?
    public var summary: String? { modelReport?.summary ?? verdict?.text }
    /// Vom Sprachmodell ausformuliert. Ein Bericht in überholter Sprache zählt als nicht vorhanden und wird bei Bedarf neu geschrieben.
    public var modelReport: CoachReport? { record[reportFor: side].flatMap { $0.isUpToDate ? $0 : nil } }

    private let isDecidedOnBoard: Bool
    let reviewer: GameReviewer
    private let coach: (any ChessCoach)?
    private let board: BoardHub?
    private let onChange: @MainActor (GameChange) -> Void
    @ObservationIgnored private var comments: [Int: CoachMessage] = [:]
    @ObservationIgnored private var advice: [Int: String] = [:]
    @ObservationIgnored private var replies: [Int: CoachMessage?] = [:]
    @ObservationIgnored private var exercises: [Int: Exercise] = [:]
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Coach-Texte und Antworten aus der gezeigten Sicht.
    @ObservationIgnored private var reportTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var localReportTask: Task<Void, Never>?

    public init(record: GameRecord, reviewer: GameReviewer, coach: (any ChessCoach)?, board: BoardHub? = nil,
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
        self.board = board
        self.onChange = onChange
        prepareTour()
    }

    /// Zeigt dieselbe Partie aus Sicht des anderen, an derselben Stelle. Gerechnet wird nichts neu, das Modell nur gefragt, wenn der Coach geöffnet wird.
    public func look(from side: Side) {
        guard record.isHuman(side), side != self.side else { return }
        self.side = side
        comments = [:]
        advice = [:]
        replies = [:]
        leaveBoard()
        exercises = [:]
        answers = []
        localReport = nil
        // Was noch unterwegs ist, gilt der anderen Sicht. Eine laufende Auswertung gehört beiden und läuft weiter.
        reportTasks.forEach { $0.cancel() }
        reportTasks = []
        reportState = modelReport == nil ? .idle : .done
        let ply = ply
        prepareTour()
        tour.show(ply: ply)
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
        verdict = record.isTwoPlayer ? review.verdict(in: game, name: record.name(of:)) : review.verdict(for: side, in: game)
        tour = ReviewTour(moveCount: game.moves.count, highlights: highlights.map(\.ply), selection: tour.selection)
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

    /// Was der Coach mit dieser Seite besprechen würde. `nil`, wenn ihm dort kein Zug aufgefallen ist: Dann bietet er auch kein Gespräch an.
    public func agenda(for side: Side) -> String? {
        record.review.flatMap { LocalCoach.agenda($0.highlights(for: side), errors: $0.stats(for: side).errors) }
    }

    /// Zug, der zur gezeigten Stellung geführt hat.
    public var shownMove: ReviewedMove? { move(at: ply) }

    func move(at ply: Int) -> ReviewedMove? {
        guard ply > 0, let moves = record.review?.moves, moves.indices.contains(ply - 1) else { return nil }
        return moves[ply - 1]
    }

    public var shownHighlight: Highlight? { highlights.first { $0.ply == ply - 1 } }

    /// Überschrift und Text des Coachs zum gezeigten Zug. Das Modell schreibt nur zu den Highlights.
    public var shownMoment: CoachMoment? {
        guard let move = shownMove, let review = record.review else { return nil }
        if let moment = report?.moments.first(where: { $0.ply == move.ply }) { return moment }
        return CoachMoment(ply: move.ply, title: "", message: comment(on: move.ply, review))
    }

    /// In ein bis zwei kurzen Sätzen, was der gezeigte Zug bewirkt. Immer aus der App, auch wenn das Modell mehr dazu geschrieben hat.
    public var shownNote: String? {
        guard let move = shownMove, let review = record.review else { return nil }
        return CoachText.opening(comment(on: move.ply, review).text)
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

    /// Wie es nach dem Zug am stärksten weiterginge. `nil`, wenn es dazu nichts Neues zu sagen gibt.
    public func reply(at ply: Int) -> CoachMessage? {
        guard ply > 0, let review = record.review else { return nil }
        if let known = replies[ply] { return known }
        let reply = LocalCoach.reply(on: ply - 1, of: review, in: game, player: side)
        replies[ply] = .some(reply)
        return reply
    }

    /// Stellung auf dem Brett. Ohne den besseren oder ausprobierte Züge bleibt es bei der gespielten.
    public func position(at ply: Int, _ showing: Showing = .played) -> ChessGame {
        let moves: [ChessMove] = switch showing {
        case .played: []
        case .better: betterMove(at: ply).map { [$0] } ?? []
        case .line(let moves): moves
        }
        if !moves.isEmpty, ply > 0, var position = ChessGame(fen: game.fen(atPly: ply - 1)), (try? moves.forEach { try position.play($0) }) != nil { return position }
        return ChessGame(fen: game.fen(atPly: ply)) ?? game
    }

    /// Fehler zum Selbstlösen (C15). Bei kleinen Verbesserungen gibt es keinen klaren Zug zu finden, dort wird nur erklärt.
    /// Merkt sich, wie weit der Nutzer ist, auch wenn er zurückblättert.
    public func exercise(at ply: Int) -> Exercise? {
        if let known = exercises[ply] { return known }
        guard let review = record.review, betterMove(at: ply) != nil,
              let highlight = highlights.first(where: { $0.ply == ply - 1 }), [.mistake, .missedChance].contains(highlight.kind) else { return nil }
        let new = Exercise(mistake: ply - 1, in: game, review: review, reviewer: reviewer, board: board)
        exercises[ply] = new
        return new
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

    /// Lässt das Modell die Highlights ausformulieren. Eine schon besprochene Partie kostet keine neue Anfrage.
    public func requestReport() {
        guard let coach, let review = record.review, modelReport == nil, !highlights.isEmpty, reportState != .loading else { return }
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

    /// Fragen, die zur Stellung nach `ply` Halbzügen etwas Neues bringen. Beantworten kann sie nur das Modell.
    public func questions(at ply: Int) -> [CoachQuestion] {
        guard coach != nil, let move = move(at: ply) else { return [] }
        let isOwnMistake = move.side == side && move.judgement != .best && move.judgement != .good
        // Was dem Gegner ein Fehler erlaubt, sagt schon der Text dazu.
        let first: CoachQuestion = isOwnMistake ? .warningSign : .opponentIdea
        // Nach dem letzten Zug gibt es kein „jetzt“ mehr.
        return ply < game.moves.count ? [first, .keyPoint] : isOwnMistake ? [first] : []
    }

    public func answer(to question: CoachQuestion, at ply: Int) -> Answer? {
        answers.first { $0.ply == ply && $0.question == question }
    }

    /// Jede Frage kostet höchstens eine Antwort. Nach einem Fehler lässt sie sich noch einmal stellen.
    public func ask(_ question: CoachQuestion, at ply: Int) {
        guard let coach, let review = record.review, questions(at: ply).contains(question) else { return }
        if let known = answer(to: question, at: ply) {
            guard known.error != nil else { return }
            answers.removeAll { $0 == known }
        }
        answers.append(Answer(ply: ply, question: question))
        let game = game, side = side, elo = record.referenceElo
        reportTasks.append(Task { [weak self] in
            let result: Result<CoachMessage, any Error>
            do {
                result = .success(try await coach.answer(question, on: ply - 1, of: review, in: game, player: side, playerElo: elo))
            } catch { result = .failure(error) }
            guard !Task.isCancelled, let self, let index = self.answers.firstIndex(where: { $0.ply == ply && $0.question == question }) else { return }
            switch result {
            case .success(let message): self.answers[index].message = message
            case .failure(let error): self.answers[index].error = error as? CoachError ?? .unusableAnswer
            }
        })
    }

    public func cancel() {
        (tasks + reportTasks).forEach { $0.cancel() }
        (tasks, reportTasks) = ([], [])
        localReportTask?.cancel()
        leaveBoard()
        if reportState == .loading { reportState = .idle }
    }

    /// Gibt das echte Brett frei, bevor eine Partie es übernimmt.
    public func leaveBoard() { exercises.values.forEach { $0.leaveBoard() } }
}
