import ChessDomain
import Foundation
import Observation

/// Achtet in der offenen App darauf, ob der andere eine unterbrochene Partie an zwei iPhones geöffnet hat. Selbst gibt es nur Lebenszeichen,
/// keine Begrüßung: Der andere sieht weiter, dass die Partie hier nicht offen ist.
@MainActor @Observable
public final class NearbyLookout {
    /// Der andere hat die Partie offen und spielt nicht nur zu.
    public struct Call: Equatable, Sendable {
        public let name: String
        public let title: String
        /// Wo sie steht oder was er möchte.
        public let detail: String
    }

    public let record: GameRecord
    /// `nil` auch, sobald man die Meldung gesehen hat. Erst wenn er dazwischen ausdrücklich gegangen ist, kommt sie wieder.
    public private(set) var call: Call?

    private let link: any NearbyLink
    private let heartbeat: Duration
    @ObservationIgnored private var hello: (name: String?, seat: NearbySeat)?
    @ObservationIgnored private var game: ChessGame?
    @ObservationIgnored private var wantsSplit = false
    @ObservationIgnored private var isAnnounced = false
    @ObservationIgnored private var isLinked = false
    @ObservationIgnored private var lastHeard = ContinuousClock.now
    @ObservationIgnored private var beating: Task<Void, Never>?

    public init(_ record: GameRecord, link: any NearbyLink, heartbeat: Duration = .seconds(1)) {
        self.record = record
        self.link = link
        self.heartbeat = heartbeat
        game = try? record.game()
        link.onEvent = { [weak self] in self?.handle($0) }
    }

    public func open() {
        guard beating == nil else { return }
        link.open()
        beating = Task { [weak self, heartbeat] in
            while true {
                try? await Task.sleep(for: heartbeat)
                guard !Task.isCancelled, let self else { return }
                self.beat()
            }
        }
    }

    public func close() {
        beating?.cancel()
        beating = nil
        link.close()
        leave()
    }

    public func markAnnounced() {
        isAnnounced = true
        call = nil
    }

    func beat() {
        guard isLinked else { return }
        if ContinuousClock.now - lastHeard >= heartbeat * 9 {
            link.close()
            leave()
            return link.open()
        }
        if let data = try? JSONEncoder().encode(NearbyMessage.ping) { link.send(data) }
    }

    private func leave() {
        isLinked = false
        hello = nil
        wantsSplit = false
        call = nil
    }

    private func handle(_ event: NearbyLinkEvent) {
        lastHeard = .now
        switch event {
        case .connected: isLinked = true
        case .disconnected: leave()
        // Danach fragt erst wieder die Partie selbst.
        case .denied: close()
        case .received(let data):
            guard let message = try? JSONDecoder().decode(NearbyMessage.self, from: data) else { return }
            receive(message)
        }
    }

    private func receive(_ message: NearbyMessage) {
        switch message {
        case .hello(let version, let name, let seat, let claim):
            guard version == NearbyInvitation.version else { return }
            hello = (PlayerNames.tidy(name ?? "") ?? record.nearby?.partnerName, seat ?? NearbySeat())
            if let claim { learn(claim) }
        case .state(let state):
            hello?.seat = state.seat ?? NearbySeat()
            learn(state)
        case .move(let move, let ply, _):
            if ply == game?.moves.count { _ = try? game?.play(move) }
        case .split: wantsSplit = true
        case .away:
            hello = nil
            wantsSplit = false
            isAnnounced = false
        case .seen, .ask, .answer, .resign, .next, .ping, .choose: return
        }
        update()
    }

    private func learn(_ state: NearbyState) {
        guard let new = state.game else { return }
        game = new
        // Beendet ist beendet, dann gibt es nichts weiterzuspielen.
        if new.isOver { wantsSplit = false }
    }

    private func update() {
        let new = call(for: hello)
        if new != call { call = new }
    }

    private func call(for hello: (name: String?, seat: NearbySeat)?) -> Call? {
        guard let hello, let game, !game.isOver, !isAnnounced, let nearby = record.nearby else { return nil }
        // Ob die Partie bei ihm liegt, hier oder an beiden. Liegt sie hier, sieht er nur zu.
        guard wantsSplit || hello.seat.place.map({ ($0 == .host) != nearby.isHost }) != false else { return nil }
        var now = record
        now.moves = game.moves.map(\.move)
        let name = hello.name ?? "Dein Gegenüber"
        return Call(name: name, title: "\(name) möchte weiterspielen", detail: wantsSplit ? "Wieder jeder am eigenen Gerät" : now.standText ?? "")
    }
}

extension [GameRecord] {
    /// Danach zu suchen lohnt sich: die zuletzt gespielte offene Partie an zwei iPhones, höchstens einen Tag lang. Wer länger nicht
    /// weiterspielt, sitzt nicht mehr zusammen, und das Suchen kostet Strom und bremst das WLAN.
    public func awaited(at now: Date = .now) -> GameRecord? {
        played.first { $0.nearby != nil && !$0.isFinished }.flatMap { now.timeIntervalSince($0.lastPlayedAt) < 86_400 ? $0 : nil }
    }
}
