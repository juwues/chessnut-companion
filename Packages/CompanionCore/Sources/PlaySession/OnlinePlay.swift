import ChessDomain
import Foundation
import LichessKit
import Observation

/// Verbindung einer laufenden Partie zu Lichess. Lichess führt Züge, Uhr und Ergebnis.
/// Der eigene Zug gilt als ausstehend, bis Lichess ihn bestätigt, und wird nach einem Abbruch nachgereicht.
@MainActor @Observable
public final class OnlinePlay: RemotePlay {
    public let game: OnlineGame
    public private(set) var isConnected = false
    /// Der Stand von Lichess war schon einmal da. Vorher lässt sich nicht ziehen.
    public private(set) var isSynced = false
    public private(set) var offer: RemoteOffer?
    public private(set) var asked: RemoteOffer?
    public private(set) var isOpponentGone = false
    /// Der Gegner ist lange genug weg.
    public private(set) var canClaimWin = false
    public private(set) var problem: Problem?

    public enum Problem: Sendable { case moveRejected, actionFailed, signedOut, notPlayable }

    private let client: LichessClient
    private let side: Side
    private let retryDelay: Duration
    @ObservationIgnored public var onSnapshot: ((RemoteSnapshot) -> Void)?
    @ObservationIgnored private var state: LichessGameState?
    @ObservationIgnored private var control: TimeControl?
    @ObservationIgnored private var pending: (move: ChessMove, ply: Int)?
    /// Ein abgelehnter Zug steht noch auf dem Brett, bis der Stand von Lichess da ist.
    @ObservationIgnored private var rejected: (move: ChessMove, ply: Int)?
    @ObservationIgnored private var isFinished = false
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// `side`: eigene Farbe.
    public init(game: OnlineGame, side: Side, client: LichessClient, retryDelay: Duration = .seconds(1)) {
        self.game = game
        self.side = side
        self.client = client
        self.retryDelay = retryDelay
    }

    /// Lichess lässt die Uhr laufen, auch wenn hier gerade niemand zuhört.
    public var isTimeRunning: Bool { isSynced }
    /// Darüber führt Lichess Buch.
    public var takebacks: Int { 0 }

    // MARK: - Verbindung

    /// Verbindet neu, falls die Partie noch läuft. Nach einer Pause im Hintergrund ist die alte Verbindung meist tot, ohne es zu melden.
    public func connect() {
        guard !isFinished else { return }
        isOpen = true
        listening?.cancel()
        listening = Task { [weak self, client, game, retryDelay] in
            var delay = retryDelay
            while !Task.isCancelled {
                var failure: LichessError?
                do {
                    for try await update in try await client.game(game.id) {
                        guard !Task.isCancelled else { return }
                        self?.receive(update)
                        delay = retryDelay
                    }
                } catch { failure = error as? LichessError ?? .offline }
                guard !Task.isCancelled, self?.disconnected(by: failure) == true else { return }
                try? await Task.sleep(for: delay)
                delay = min(delay * 2, retryDelay * 10)
            }
        }
    }

    /// Hört auf zuzuhören. Die Partie läuft bei Lichess weiter.
    public func disconnect() {
        isOpen = false
        listening?.cancel()
        // Ein Zug, der gerade unterwegs ist, soll noch ankommen. Wiederholt wird er danach nicht mehr.
        waiting?.cancel()
        isConnected = false
    }

    public func setInBackground(_ isInBackground: Bool) {
        if !isInBackground { connect() }
    }

    /// Lohnt es sich, neu zu verbinden?
    private func disconnected(by failure: LichessError?) -> Bool {
        isConnected = false
        guard !isFinished else { return false }
        switch failure {
        case .unauthorized: problem = .signedOut
        case .server(400..<500): problem = .notPlayable
        default: return true
        }
        return false
    }

    private func receive(_ update: LichessGameUpdate) {
        isConnected = true
        switch update {
        case .full(let full):
            control = full.clockInitial.map { TimeControl(minutes: $0 / 60_000, increment: full.clockIncrement / 1000) }
            if let rejected, !full.state.moves.indices.contains(rejected.ply) || full.state.moves[rejected.ply] != rejected.move { problem = .moveRejected }
            rejected = nil
            receive(full.state)
        case .state(let state): receive(state)
        case .opponentGone(let isGone, let seconds):
            isOpponentGone = isGone
            canClaimWin = isGone && seconds == 0
            waiting?.cancel()
            guard isGone, let seconds, seconds > 0 else { return }
            waiting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self?.canClaimWin = true }
            }
        }
    }

    private func receive(_ new: LichessGameState) {
        state = new
        isSynced = true
        if new.isRunning {
            func offer(_ side: Side) -> RemoteOffer? { new.drawOffers.contains(side) ? .draw : new.takebackOffers.contains(side) ? .takeback : nil }
            self.offer = offer(side.opposite)
            asked = offer(side)
        } else {
            isFinished = true
            (offer, asked, isOpponentGone, canClaimWin) = (nil, nil, false, false)
            waiting?.cancel()
        }
        // Bestätigt, zurückgenommen oder von einem Ende überholt: Nur solange genau dieser Zug fehlt, steht er noch aus.
        if let pending, isFinished || new.moves.count != pending.ply {
            self.pending = nil
            sending?.cancel()
        }
        publish()
    }

    private func publish() {
        guard let state else { return }
        let clock = control.map { GameClock(control: $0, whiteLeft: .milliseconds(state.whiteTime), blackLeft: .milliseconds(state.blackTime)) } ?? GameClock()
        onSnapshot?(RemoteSnapshot(moves: state.moves + (pending.map { [$0.move] } ?? []), outcome: state.outcome(of:), isAborted: state.isAborted, clock: clock))
    }

    // MARK: - Züge

    public func send(_ move: ChessMove, ply: Int) {
        pending = (move, ply)
        problem = nil
        // Wer zieht, lehnt ein Angebot damit ab.
        offer = nil
        sending?.cancel()
        sending = Task { [weak self, client, game, retryDelay] in
            var delay = retryDelay
            while !Task.isCancelled {
                do {
                    try await client.play(move, in: game.id)
                    return
                } catch LichessError.server(400..<500) {
                    // Kam ein früherer Versuch doch an, lehnt Lichess die Wiederholung ab. Der frische Stand klärt beides.
                    if !Task.isCancelled { self?.reject() }
                    return
                } catch LichessError.unauthorized {
                    if !Task.isCancelled { self?.problem = .signedOut }
                    return
                } catch {
                    guard self?.isOpen == true else { return }
                    // Lichess verlangt nach zu vielen Anfragen eine Minute Pause.
                    let isLimited = error as? LichessError == .rateLimited
                    try? await Task.sleep(for: isLimited ? .seconds(60) : delay)
                    delay = min(delay * 2, retryDelay * 10)
                }
            }
        }
    }

    private func reject() {
        rejected = pending
        pending = nil
        connect()
    }

    // MARK: - Aktionen

    public func abort() { perform { try await $0.abort($1) } }
    public func resign() { perform { try await $0.resign($1) } }
    public func claimVictory() { perform { try await $0.claimVictory($1) } }

    public func ask(for offer: RemoteOffer) {
        perform { offer == .draw ? try await $0.draw(true, in: $1) : try await $0.takeBack(true, in: $1) }
    }

    public func answer(_ isAccepted: Bool) {
        guard let offer else { return }
        self.offer = nil
        perform { offer == .draw ? try await $0.draw(isAccepted, in: $1) : try await $0.takeBack(isAccepted, in: $1) }
    }

    private func perform(_ action: @escaping @Sendable (LichessClient, String) async throws -> Void) {
        problem = nil
        Task { [weak self, client, game] in
            do { try await action(client, game.id) } catch {
                guard let self, !self.isFinished else { return }
                self.problem = error as? LichessError == .unauthorized ? .signedOut : .actionFailed
            }
        }
    }
}
