import ChessDomain
import Coach
import EngineKit
import Foundation
import Observation

/// Steuert eine Partie gegen eine Engine. Bildschirm und Brett sind gleichberechtigte Eingaben.
@MainActor @Observable
public final class GameSession: Identifiable {
    public enum Phase: Equatable, Sendable {
        case playerToMove
        case opponentThinking
        case opponentFailed(String)
        case over(GameOutcome)
    }

    public enum HintState: Equatable, Sendable {
        case none
        case loading(HintLevel)
        case shown(CoachMessage, HintLevel)
        case failed(CoachError)
    }

    public private(set) var record: GameRecord
    public private(set) var game: ChessGame
    public private(set) var phase: Phase = .playerToMove
    public private(set) var hint: HintState = .none

    public nonisolated let id: UUID
    public var playerSide: Side { record.playerSide }
    public var canTakeBack: Bool { game.moves.contains { $0.side == playerSide } }

    private let opponent: any MoveProvider
    private let coach: (any ChessCoach)?
    private let board: BoardHub?
    private let minimumThinkTime: Duration
    private let onChange: @MainActor (GameRecord) -> Void
    @ObservationIgnored private var thinking: Task<Void, Never>?
    @ObservationIgnored private var hinting: Task<Void, Never>?

    /// Wirft, wenn die gespeicherte Zugfolge nicht spielbar ist.
    public init(record: GameRecord, opponent: any MoveProvider, coach: (any ChessCoach)? = nil, board: BoardHub? = nil,
                minimumThinkTime: Duration = .milliseconds(700), onChange: @escaping @MainActor (GameRecord) -> Void = { _ in }) throws {
        self.record = record
        id = record.id
        game = try record.game()
        self.opponent = opponent
        self.coach = coach
        self.board = board
        self.minimumThinkTime = minimumThinkTime
        self.onChange = onChange
    }

    public var hasCoach: Bool { coach != nil }

    /// Beginnt oder setzt fort. Zieht die Engine zuerst, denkt sie sofort los.
    public func start() {
        board?.attach(game, playerSide: playerSide) { [weak self] move in self?.play(move) }
        advance()
    }

    /// Hält Engine und Brett an, die Partie bleibt gespeichert.
    public func pause() {
        thinking?.cancel()
        hinting?.cancel()
        board?.detach()
    }

    @discardableResult
    public func play(_ move: ChessMove) -> Bool {
        guard phase == .playerToMove, game.sideToMove == playerSide, (try? game.play(move)) != nil else { return false }
        changed()
        return true
    }

    public func takeBack() {
        guard canTakeBack else { return }
        thinking?.cancel()
        // Bis der Nutzer wieder an derselben Stelle am Zug ist.
        repeat { game.undo() } while game.sideToMove != playerSide
        changed()
    }

    public func resign() {
        guard !game.isOver else { return }
        thinking?.cancel()
        game.resign(playerSide)
        changed()
    }

    public func retryOpponent() {
        guard case .opponentFailed = phase else { return }
        advance()
    }

    // MARK: - Tipps

    public func requestHint(_ level: HintLevel) {
        guard let coach, phase == .playerToMove else { return }
        hinting?.cancel()
        hint = .loading(level)
        let game = game, side = playerSide, elo = record.opponent.referenceElo
        hinting = Task { [weak self] in
            let result: HintState
            do {
                result = .shown(try await coach.hint(for: game, player: side, playerElo: elo, level: level), level)
            } catch {
                result = .failed(error as? CoachError ?? .unusableAnswer)
            }
            guard !Task.isCancelled else { return }
            self?.hint = result
        }
    }

    public func dismissHint() {
        hinting?.cancel()
        hint = .none
    }

    // MARK: - Ablauf

    private func changed() {
        dismissHint()
        record.moves = game.moves.map(\.move)
        record.outcome = game.outcome
        onChange(record)
        board?.update(game, playerSide: playerSide)
        advance()
    }

    private func advance() {
        thinking?.cancel()
        if let outcome = game.outcome {
            phase = .over(outcome)
            return
        }
        guard game.sideToMove != playerSide else {
            phase = .playerToMove
            return
        }
        phase = .opponentThinking
        let position = EnginePosition(game), config = record.opponent
        let opponent = opponent, pause = minimumThinkTime
        thinking = Task { [weak self] in
            do {
                // Sofortige Antworten wirken gehetzt und überholen am Brett die Hand des Nutzers.
                async let minimum: Void = Task.sleep(for: pause)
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
        changed()
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case EngineError.notAvailable(let what): "\(what) ist nicht geladen."
        default: "Die Engine antwortet nicht."
        }
    }
}
