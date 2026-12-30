import ChessDomain
import Foundation
import LichessKit
import Observation

/// Findet einen Gegner bei Lichess: durch Herausfordern, Annehmen oder über die Suche.
/// Hört zu, solange die App offen ist, damit Einladungen auf jedem Bildschirm ankommen.
@MainActor @Observable
public final class OnlineLobby {
    public enum Wait: Equatable, Sendable {
        case stranger
        case friend(String)
        /// Wer den Link zuerst annimmt, spielt mit. `nil`, solange Lichess ihn noch erstellt.
        case invitation(URL?)
        /// Eine Herausforderung ist angenommen, die Partie beginnt gleich.
        case start(String)
    }

    public enum Notice: Equatable, Sendable {
        /// `reason`: Schlüssel von Lichess, etwa „later“.
        case declined(String, reason: String?)
        case unanswered(String)
        /// Niemand hat den Link rechtzeitig angenommen.
        case expired
        /// Den Namen gibt es nicht, oder er nimmt keine Herausforderungen an.
        case refused(String)
        case offline
        case signedOut
        case rateLimited
        case failed
    }

    public private(set) var wait: Wait?
    public private(set) var notice: Notice?
    /// Herausforderungen an dich, die sich in der App spielen lassen.
    public private(set) var challenges: [LichessChallenge] = []
    /// Eine Partie läuft schon, etwa am Computer begonnen.
    public private(set) var running: LichessGameStart?
    /// Herausforderungen, auf die der Nutzer schon hingewiesen wurde.
    private var announced: Set<String> = []
    /// Darauf ist noch hinzuweisen.
    public var news: LichessChallenge? { challenges.first { !announced.contains($0.id) } }
    /// Der Hinweis ist vorbei, die Einladung aber noch offen.
    public var waiting: LichessChallenge? { challenges.first { announced.contains($0.id) } }

    /// Lichess erkennt die Anmeldung nicht mehr an.
    @ObservationIgnored public var onSignedOut: (() -> Void)?

    private let client: LichessClient
    private let userID: String
    private let retryDelay: Duration
    private let onStart: @MainActor (OnlineGame, Side) -> Void
    /// So lange gilt ein Link. Länger wartet kaum jemand mit offener App.
    private let invitationLifetime: Duration
    /// Partien, die schon vor der Suche liefen.
    @ObservationIgnored private var known: Set<String> = []
    @ObservationIgnored private var listening: Task<Void, Never>?
    /// Der Nutzer sucht gerade selbst einen Gegner und sieht dabei alle Herausforderungen.
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var isConnected = false
    @ObservationIgnored private var working: Task<Void, Never>?
    @ObservationIgnored private(set) var challengeID: String?
    @ObservationIgnored private var declineReasons: [String: String] = [:]

    /// `userName`: eigener Name bei Lichess. `onStart` meldet die gefundene Partie genau einmal.
    public init(client: LichessClient, userName: String, retryDelay: Duration = .seconds(1), invitationLifetime: Duration = .seconds(3600),
                onStart: @escaping @MainActor (OnlineGame, Side) -> Void) {
        self.client = client
        userID = userName.lowercased()
        self.retryDelay = retryDelay
        self.invitationLifetime = invitationLifetime
        self.onStart = onStart
    }

    /// Lichess erlaubt Buchstaben, Ziffern, Unter- und Bindestrich.
    public static func isName(_ text: String) -> Bool {
        (2...30).contains(text.count) && text.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "_" || $0 == "-") }
    }

    /// Hört auf Herausforderungen, bis `close` kommt.
    public func open() {
        stopListening()
        listening = Task { [weak self, client, retryDelay] in
            var delay = retryDelay
            while !Task.isCancelled {
                do {
                    let events = try await client.events()
                    // Lichess schickt nach dem Verbinden alles, was noch offen ist.
                    guard !Task.isCancelled else { return }
                    self?.isConnected = true
                    self?.challenges = []
                    self?.running = nil
                    for try await event in events {
                        guard !Task.isCancelled else { return }
                        self?.receive(event)
                        delay = retryDelay
                    }
                } catch let error as LichessError where error == .unauthorized || error == .server(403) {
                    if !Task.isCancelled { self?.refused(by: error) }
                    return
                } catch LichessError.rateLimited {
                    // Lichess verlangt nach zu vielen Anfragen eine Minute Pause.
                    try? await Task.sleep(for: retryDelay * 60)
                    continue
                } catch {}
                guard !Task.isCancelled else { return }
                self?.isConnected = false
                try? await Task.sleep(for: delay)
                delay = min(delay * 2, retryDelay * 30)
            }
        }
    }

    public func close() {
        leave()
        stopListening()
    }

    /// Der Bildschirm zum Finden eines Gegners ist offen.
    public func enter() {
        isShown = true
        announced.formUnion(challenges.map(\.id))
        // Nach einem Abbruch dauert es bis zum nächsten Versuch immer länger. Wer jetzt spielen will, wartet darauf nicht.
        if !isConnected { open() }
    }

    /// Zieht zurück, was noch offen ist, und hört weiter zu.
    public func leave() {
        isShown = false
        cancel()
    }

    /// Im Hintergrund kappt iOS die Verbindung, ohne es zu melden. Hielte das Brett die App dort wach, käme eine Einladung ungesehen an.
    public func setInBackground(_ isInBackground: Bool) {
        if !isInBackground { return open() }
        if wait == nil { stopListening() }
    }

    private func stopListening() {
        listening?.cancel()
        isConnected = false
    }

    /// Der Nutzer wurde auf diese Herausforderung hingewiesen.
    public func markAnnounced(_ challenge: LichessChallenge) { announced.insert(challenge.id) }

    /// 403: Dieser Anmeldung fehlt die Erlaubnis zum Spielen, auch dann hilft nur eine neue.
    /// Danach fragt die App aber erst, wenn jemand spielen will.
    private func refused(by error: LichessError) {
        isConnected = false
        if isShown || error == .unauthorized { stop(.signedOut) }
    }

    // MARK: - Suchen und herausfordern

    public func seek(_ control: TimeControl, isRated: Bool) {
        begin(.stranger) { [client] lobby in
            // Die Suche läuft bei Lichess nach einer Weile ab. Solange der Nutzer wartet, beginnt sie von vorn.
            var failures = 0
            while !Task.isCancelled {
                do {
                    for try await _ in try await client.seek(minutes: control.minutes, increment: control.increment, isRated: isRated) {}
                    failures = 0
                } catch LichessError.offline where failures < 3 {
                    failures += 1
                }
                if await lobby.joinNewGame() { return }
                try await Task.sleep(for: lobby.retryDelay)
            }
        }
    }

    /// `side`: eigene Farbe, `nil` überlässt sie dem Los.
    public func challenge(_ name: String, _ control: TimeControl, isRated: Bool, side: Side?) {
        begin(.friend(name)) { [client] lobby in
            do {
                for try await update in try await client.challenge(name, minutes: control.minutes, increment: control.increment, isRated: isRated, side: side) {
                    try Task.checkCancellation()
                    switch update {
                    case .created(let id): lobby.challengeID = id
                    case .accepted: lobby.wait = .start(name)
                    case .declined:
                        let reason = lobby.challengeID.flatMap { lobby.declineReasons[$0] }
                        return lobby.stop(.declined(name, reason: reason))
                    case .canceled: return lobby.stop(.unanswered(name))
                    }
                }
            } catch LichessError.server(400..<500) { return lobby.stop(.refused(name)) }
            if await !lobby.joinNewGame() { lobby.stop(.unanswered(name)) }
        }
    }

    /// Hat der Gegner schon selbst um Revanche gebeten, gilt sein Angebot. Zwei zur selben Partie kämen nicht zusammen.
    public func rematch(of game: OnlineGame, _ control: TimeControl, side: Side) {
        if let offer = challenges.first(where: { $0.rematchOf == game.id }) { return accept(offer) }
        challenge(game.opponentName, control, isRated: game.isRated, side: side)
    }

    /// Erstellt einen Link für jemanden, dessen Lichess-Namen man nicht kennt oder der keinen hat.
    public func invite(_ control: TimeControl, isRated: Bool, side: Side?) {
        begin(.invitation(nil)) { [client, invitationLifetime] lobby in
            let invitation = try await client.invite(minutes: control.minutes, increment: control.increment, isRated: isRated, side: side,
                                                     until: Date(timeIntervalSinceNow: invitationLifetime / .seconds(1)))
            guard !Task.isCancelled else {
                // Der Nutzer hat inzwischen abgebrochen, und `cancel` kannte die Einladung noch nicht.
                Task { try? await client.cancel(challenge: invitation.id) }
                return
            }
            lobby.challengeID = invitation.id
            lobby.wait = .invitation(invitation.url)
            // Den Beginn meldet der Ereignisstrom, nach einer Unterbrechung auch nachträglich.
            try await Task.sleep(for: invitationLifetime)
            lobby.stop(.expired)
        }
    }

    public func accept(_ challenge: LichessChallenge) {
        begin(.start(challenge.challenger?.name ?? "deinen Gegner")) { [client] lobby in
            do { try await client.accept(challenge: challenge.id) } catch LichessError.server(400..<500) {
                // Inzwischen zurückgezogen oder abgelaufen.
                lobby.challenges.removeAll { $0.id == challenge.id }
                return lobby.stop(.unanswered(challenge.challenger?.name ?? "dein Gegner"))
            }
            lobby.challenges.removeAll { $0.id == challenge.id }
            if await !lobby.joinNewGame() { lobby.stop(.failed) }
        }
    }

    public func decline(_ challenge: LichessChallenge) {
        challenges.removeAll { $0.id == challenge.id }
        Task { [client] in try? await client.decline(challenge: challenge.id) }
    }

    /// Steigt in die Partie ein, die schon läuft.
    public func joinRunning() {
        if let running { join(running) }
    }

    public func cancel() {
        // Ist sie schon angenommen, zählt die Partie.
        if let challengeID, wait != nil, !isStarting { Task { [client] in try? await client.cancel(challenge: challengeID) } }
        stop(nil)
    }

    // MARK: -

    private func begin(_ wait: Wait, _ work: @escaping @MainActor (OnlineLobby) async throws -> Void) {
        cancel()
        self.wait = wait
        working = Task { [weak self, client] in
            do {
                let known = try await client.ongoingGames().map(\.id)
                guard let self, !Task.isCancelled else { return }
                self.known = Set(known)
                try await work(self)
            } catch {
                guard !Task.isCancelled else { return }
                self?.stop(Self.notice(for: error))
            }
        }
    }

    private var isStarting: Bool { if case .start = wait { true } else { false } }

    private static func notice(for error: any Error) -> Notice? {
        switch error as? LichessError {
        case .cancelled: nil
        case .offline: .offline
        case .unauthorized: .signedOut
        case .rateLimited: .rateLimited
        default: .failed
        }
    }

    private func stop(_ notice: Notice?) {
        working?.cancel()
        working = nil
        wait = nil
        challengeID = nil
        self.notice = notice
        if notice == .signedOut { onSignedOut?() }
    }

    private func receive(_ event: LichessEvent) {
        switch event {
        case .gameStart(let start):
            // Vielleicht anderswo angenommen, etwa am Computer.
            challenges.removeAll { $0.id == start.id }
            guard start.isPlayable else { return }
            if wait != nil, !known.contains(start.id), isExpected(start) { join(start) } else { running = start }
        case .gameFinish(let id): if running?.id == id { running = nil }
        case .challenge(let challenge):
            // Ein Gast hat keinen Namen. Um eine Revanche kann er trotzdem bitten.
            guard challenge.isPlayable, challenge.challenger != nil || challenge.rematchOf != nil, challenge.challenger?.id != userID else { return }
            challenges.removeAll { $0.id == challenge.id }
            challenges.append(challenge)
            if isShown { announced.insert(challenge.id) }
        case .challengeCanceled(let id): challenges.removeAll { $0.id == id }
        case .challengeDeclined(let id, let reason):
            declineReasons[id] = reason
            // Der Grund kommt über den anderen Strom und damit manchmal erst nach der Absage.
            if case .declined(let name, nil) = notice { notice = .declined(name, reason: reason) }
        }
    }

    /// Eine Partie, die zu einer eigenen Herausforderung gehört, trägt deren Kennung.
    private func isExpected(_ start: LichessGameStart) -> Bool {
        switch wait {
        case .friend: challengeID == nil || start.id == challengeID
        case .invitation: start.id == challengeID
        case .stranger, .start, nil: true
        }
    }

    /// Der Ereignisstrom ist meist schneller. Ging dort etwas verloren, findet sich die Partie hier.
    private func joinNewGame() async -> Bool {
        for _ in 0..<5 {
            guard !Task.isCancelled else { return true }
            let games = (try? await client.ongoingGames()) ?? []
            guard !Task.isCancelled else { return true }
            if let new = games.first(where: { $0.isPlayable && !known.contains($0.id) && isExpected($0) }) {
                join(new)
                return true
            }
            // Wer nur sucht, bekommt nicht immer eine Partie, wer herausfordert, wartet auf eine zugesagte.
            if case .stranger = wait { return false }
            try? await Task.sleep(for: retryDelay)
        }
        return Task.isCancelled
    }

    private func join(_ start: LichessGameStart) {
        stop(nil)
        running = nil
        onStart(OnlineGame(start), start.side)
    }
}
