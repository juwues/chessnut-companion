import Analysis
import BoardLink
import ChessDomain
import Coach
import EngineKit
import Observation

/// Ein Fehler aus einer ausgewerteten Partie, zu dem der Nutzer selbst den besseren Zug sucht, auf dem Bildschirm oder am echten Brett.
@MainActor @Observable
public final class Exercise {
    public enum State: Equatable, Sendable {
        case searching
        case checking(ChessMove)
        case wrong(ChessMove, CoachMessage)
        /// Die Engine hat nicht geantwortet, über den Zug lässt sich nichts sagen.
        case unchecked(ChessMove)
        case solved(ChessMove, CoachMessage)
        /// Der Nutzer hat sich die Lösung zeigen lassen.
        case revealed
    }

    /// Stellung vor dem Fehler, samt Vorgeschichte.
    public let position: ChessGame
    public let best: ChessMove
    /// Warum der Zug aus der Partie schwach war, ohne die Lösung zu verraten.
    public let flaw: String?
    public private(set) var state = State.searching
    public private(set) var hint: CoachMessage?
    /// Die Stellung wird gerade am echten Brett aufgebaut oder steht dort.
    public private(set) var isOnBoard = false

    public var isOver: Bool {
        switch state {
        case .solved, .revealed: true
        case .searching, .checking, .wrong, .unchecked: false
        }
    }

    private let ply: Int
    private let game: ChessGame
    private let review: GameReview
    private let reviewer: GameReviewer
    private let board: BoardHub?
    @ObservationIgnored private var check: Task<Void, Never>?
    /// Was gerade auf dem echten Brett stehen soll.
    @ObservationIgnored private var onBoard: ChessGame
    @ObservationIgnored private var isAway = false

    /// `ply`: Index des Fehlers in `GameReview.moves`. `nil`, wenn es dort keinen besseren Zug gab.
    public init?(mistake ply: Int, in game: ChessGame, review: GameReview, reviewer: GameReviewer, board: BoardHub? = nil) {
        guard review.moves.indices.contains(ply), let best = review.moves[ply].bestMove, best != review.moves[ply].move else { return nil }
        var position = game
        position.undo(game.moves.count - ply)
        guard position.isLegal(best) else { return nil }
        self.ply = ply
        self.game = game
        self.review = review
        self.reviewer = reviewer
        self.board = board
        self.best = best
        self.position = position
        onBoard = position
        flaw = LocalCoach.flaw(of: ply, in: review, game: game)
    }

    public func legalMoves(from square: Square) -> [ChessMove] { state == .searching ? position.legalMoves(from: square) : [] }

    public func play(_ move: ChessMove) {
        var next = position
        guard state == .searching || isOnBoard && isRejected, (try? next.play(move)) != nil else { return }
        // Der Zug steht. Sonst hielte das Brett ihn für eine Abweichung.
        if isOnBoard { showOnBoard(next) }
        if finish(move, nil) { return }
        state = .checking(move)
        check = Task { [weak self, reviewer, next] in
            let evaluation = try? await reviewer.evaluate(next)
            guard !Task.isCancelled, let self else { return }
            if evaluation == nil || !self.finish(move, evaluation) {
                self.state = .unchecked(move)
                self.returnOnBoard()
            }
        }
    }

    private func finish(_ move: ChessMove, _ evaluation: PositionEvaluation?) -> Bool {
        guard let attempt = LocalCoach.judge(move, on: ply, of: review, in: game, evaluation: evaluation) else { return false }
        state = attempt.isSolution ? .solved(move, attempt.message) : .wrong(move, attempt.message)
        if attempt.isSolution { leaveBoard() } else { returnOnBoard() }
        return true
    }

    /// Am Brett leuchtet gleich, was zurückmuss. Danach zählt der nächste Zug, ohne dass man zum iPhone greift.
    private func returnOnBoard() { if isOnBoard { showOnBoard(position) } }

    /// Der letzte Versuch zählt nicht. Bevor es weitergeht, muss er zurück.
    public var isRejected: Bool {
        switch state {
        case .wrong, .unchecked: true
        case .searching, .checking, .solved, .revealed: false
        }
    }

    /// Nach einem Fehlversuch zurück zur Ausgangslage.
    public func retry() {
        if isRejected { state = .searching }
    }

    public func showHint() {
        guard !isOver, hint == nil else { return }
        hint = LocalCoach.idea(for: ply, of: review, in: game, position: position)
    }

    public func reveal() {
        guard !isOver else { return }
        check?.cancel()
        state = .revealed
        leaveBoard()
    }

    // MARK: - Echtes Brett

    /// Erst auf Wunsch, denn dafür muss die Stellung aufgebaut werden.
    public func moveToBoard() {
        guard let board, board.state.isConnected, !isOver, !isOnBoard else { return }
        retry()
        guard state == .searching else { return }
        isOnBoard = true
        onBoard = position
        attachBoard()
    }

    /// Gibt das Brett frei, dort leuchtet dann nichts mehr: wenn der Nutzer lieber auf dem Bildschirm weitersucht, wenn er fertig ist
    /// und wenn er die Seite verlässt. Verbunden bleibt es.
    public func leaveBoard() {
        guard isOnBoard else { return }
        isOnBoard = false
        isAway = false
        board?.detach()
    }

    /// Ist die App nicht zu sehen, leuchtet auch hier nichts weiter. Danach geht es am Brett weiter, wo man war.
    public func setInBackground(_ isInBackground: Bool) {
        guard isOnBoard, isInBackground != isAway else { return }
        isAway = isInBackground
        if isInBackground { board?.detach() } else { attachBoard() }
    }

    private func attachBoard() {
        board?.attach(onBoard, playerSide: position.sideToMove) { [weak self] in self?.play($0) }
    }

    private func showOnBoard(_ game: ChessGame) {
        onBoard = game
        if !isAway { board?.update(game, playerSide: position.sideToMove) }
    }
}
