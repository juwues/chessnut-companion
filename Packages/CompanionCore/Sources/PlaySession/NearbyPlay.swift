import ChessDomain
import Foundation
import Observation

/// Partie zwischen zwei iPhones im selben Raum. Das einladende führt sie, wie es online Lichess tut: Es prüft jede Nachricht des anderen
/// und schickt danach den ganzen Stand zurück. Beide können ihren nächsten Zug auch ohne Verbindung machen.
@MainActor @Observable
public final class NearbyPlay: RemotePlay {
    public enum Problem: Sendable { case differentVersion, notAllowed }

    /// Wie es um den anderen steht. Schwach heißt: Die Verbindung besteht noch, aber gerade kommt nichts an.
    public enum Contact: Sendable {
        /// Seit dem Öffnen der Partie noch nichts gehört. Warum, weiß niemand.
        case searching
        case good, weak
        /// Er hat die App oder die Partie verlassen und das noch gesagt.
        case away
        case lost
    }

    public let invitation: NearbyInvitation
    public let isHost: Bool
    public private(set) var contact = Contact.searching
    /// Beide iPhones haben sich gemeldet und verstehen sich.
    public var isConnected: Bool { contact == .good || contact == .weak }
    /// Der andere fehlt schon so lange, dass es eine Meldung wert ist. Ein kurzer Blick auf eine Nachricht ist es nicht.
    public private(set) var isMissing = false
    /// Ein Zug von hier ist trotz Verbindung seit Sekunden nicht bestätigt.
    public private(set) var isMoveStuck = false
    public private(set) var partnerName: String?
    public private(set) var offer: RemoteOffer?
    public private(set) var asked: RemoteOffer?
    public private(set) var problem: Problem?
    /// Alles, was hier geschehen ist, kennt auch das andere iPhone.
    public private(set) var isDelivered = true {
        didSet {
            if isDelivered { (undeliveredSince, isMoveStuck) = (nil, false) } else if undeliveredSince == nil { undeliveredSince = clock() }
        }
    }
    public private(set) var takebacks: Int

    @ObservationIgnored public var onSnapshot: ((RemoteSnapshot) -> Void)?
    /// Das andere iPhone ist zum ersten Mal da.
    @ObservationIgnored public var onPartner: (() -> Void)?
    /// Beide wollen eine Revanche.
    @ObservationIgnored public var onRematch: ((NearbyInvitation) -> Void)?

    private let ownName: String?
    private let link: any NearbyLink
    private let heartbeat: Duration
    private let patience: Duration
    /// Beim einladenden iPhone der gültige Stand, beim anderen der zuletzt bestätigte.
    @ObservationIgnored private var game: ChessGame
    /// Nur beim eingeladenen iPhone: eigener Zug, den das andere noch nicht bestätigt hat.
    @ObservationIgnored private var pending: (move: ChessMove, ply: Int, takebacks: Int)?
    @ObservationIgnored private var proposal: NearbyState.Proposal?
    /// Nummer des letzten Stands, damit das andere iPhone ihn bestätigen kann.
    @ObservationIgnored private var number = 0
    /// Seit dem Verbinden kam noch kein Stand. Ein ausstehender Zug ging davor vielleicht verloren.
    @ObservationIgnored private var isCatchingUp = false
    /// Für Tests, die nicht warten sollen.
    @ObservationIgnored var clock: @MainActor () -> ContinuousClock.Instant = { .now }
    @ObservationIgnored private var lastHeard = ContinuousClock.now
    @ObservationIgnored private var undeliveredSince: ContinuousClock.Instant?
    @ObservationIgnored private var lastTrouble = ContinuousClock.now
    @ObservationIgnored private var isLinked = false
    @ObservationIgnored private var beating: Task<Void, Never>?
    @ObservationIgnored private var missing: Task<Void, Never>?

    /// `moves`: bisherige Züge einer Partie, die fortgesetzt wird.
    /// `heartbeat`: Abstand der Lebenszeichen. Nach vieren ohne Antwort ist die Verbindung schwach, nach neun verloren.
    /// `patience`: So lange darf der andere fehlen, bevor es heißt, dass er fehlt.
    public init(_ nearby: NearbyGame, moves: [ChessMove] = [], ownName: String?, link: any NearbyLink, heartbeat: Duration = .seconds(1), patience: Duration = .seconds(2)) throws {
        invitation = nearby.invitation
        isHost = nearby.isHost
        partnerName = nearby.partnerName
        takebacks = nearby.takebacks
        self.ownName = PlayerNames.tidy(ownName ?? "")
        self.link = link
        self.heartbeat = heartbeat
        self.patience = patience
        game = try ChessGame(moves: moves)
        // Ob der eigene letzte Zug vor der Unterbrechung noch ankam, weiß nur das andere iPhone.
        if let last = game.lastMove, last.side == nearby.side {
            isDelivered = false
            if !isHost {
                game.undo()
                pending = (last.move, game.moves.count, takebacks)
            }
        }
        link.onEvent = { [weak self] in self?.handle($0) }
    }

    private var side: Side { isHost ? invitation.hostSide : invitation.hostSide.opposite }
    private var isOwnMoveLast: Bool { pending != nil || game.lastMove?.side == side }
    var isOwnMoveNext: Bool { pending == nil && game.sideToMove == side }
    /// Auch durch den eigenen Zug, den der andere noch nicht kennt.
    var isOver: Bool {
        var known = game
        if let pending { _ = try? known.play(pending.move) }
        return known.isOver
    }
    /// Den eigenen Stand kennt jeder, auch ohne Verbindung.
    public var isSynced: Bool { true }
    public var isTimeRunning: Bool { isConnected }

    /// So steht die Partie in der Bibliothek.
    public var nearbyGame: NearbyGame { NearbyGame(invitation: invitation, isHost: isHost, partnerName: partnerName) }

    // MARK: - Verbindung

    public func connect() {
        // Nach dem Koppeln steht die Verbindung schon, wenn die Partie beginnt.
        guard beating == nil else { return publish() }
        guard problem != .differentVersion else { return }
        link.open()
        noticeAbsence()
        beating = Task { [weak self, heartbeat] in
            while true {
                try? await Task.sleep(for: heartbeat)
                guard !Task.isCancelled, let self else { return }
                self.beat()
            }
        }
    }

    /// Der andere erfährt noch, dass es Absicht war.
    public func disconnect() {
        beating?.cancel()
        beating = nil
        send(.away)
        link.close()
        drop(to: .searching)
        contact = .searching
        // Wer selbst geht, vermisst niemanden.
        missing?.cancel()
        isMissing = false
    }

    /// iOS hält die App bald nach dem Verlassen an. Dann soll der andere es gleich erfahren.
    public func setInBackground(_ isInBackground: Bool) {
        if isInBackground { disconnect() } else { connect() }
    }

    func beat() {
        guard isLinked else { return }
        let now = clock()
        guard now - lastHeard < heartbeat * 9 else {
            link.close()
            drop(to: .lost)
            return link.open()
        }
        send(.ping)
        guard isConnected else { return }
        let unconfirmed = undeliveredSince.map { now - $0 } ?? .zero
        // Später als die Anzeige, denn dazu gehört eine Karte unter dem Brett. Sie soll nicht bei jedem langsamen Zug aufblitzen.
        let isStuck = unconfirmed >= heartbeat * 4 && isOwnMoveLast
        if isStuck != isMoveStuck { isMoveStuck = isStuck }
        if now - lastHeard >= heartbeat * 4 || unconfirmed >= heartbeat * 2 {
            lastTrouble = now
            if contact != .weak { contact = .weak }
        } else if contact == .weak, now - lastTrouble >= heartbeat * 3 {
            // Erst nach einer ruhigen Weile, sonst flackerte die Anzeige.
            contact = .good
        }
    }

    private func drop(to contact: Contact) {
        isLinked = false
        // Wer sich abgemeldet hat, trennt sich danach auch. Das ist kein neuer Grund.
        if isConnected { lose(contact) }
    }

    private func lose(_ contact: Contact) {
        self.contact = contact
        isMoveStuck = false
        noticeAbsence()
        publish()
    }

    private func noticeAbsence() {
        missing?.cancel()
        missing = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled { self?.isMissing = true }
        }
    }

    private func handle(_ event: NearbyLinkEvent) {
        switch event {
        case .connected:
            isLinked = true
            isCatchingUp = true
            lastHeard = clock()
            if problem == .notAllowed { problem = nil }
            send(.hello(version: NearbyInvitation.version, name: ownName))
        case .disconnected: drop(to: .lost)
        case .denied: problem = .notAllowed
        case .received(let data):
            lastHeard = clock()
            // Was eine andere Fassung sonst noch schickt, stört nicht. Ob sie passt, klärt die Begrüßung.
            if let message = try? JSONDecoder().decode(NearbyMessage.self, from: data) { receive(message) }
        }
    }

    private func send(_ message: NearbyMessage) {
        guard isLinked, let data = try? JSONEncoder().encode(message) else { return }
        link.send(data)
    }

    private func receive(_ message: NearbyMessage) {
        if case .hello(let version, let name) = message { return greet(version, name) }
        guard isConnected else { return }
        switch message {
        case .hello, .ping: break
        case .away: lose(.away)
        case .state(let state): if !isHost { adopt(state) }
        case .next(let invitation): if !isHost, game.isOver { onRematch?(invitation) }
        case .seen(let number): if isHost, number == self.number { isDelivered = true }
        case .move(let move, let ply, let takebacks): if isHost { play(move, ply, takebacks) }
        case .ask(let offer): if isHost { propose(offer, by: side.opposite) }
        case .answer(let offer, let isAccepted): if isHost { settle(offer, isAccepted, by: side.opposite) }
        case .resign:
            guard isHost, !game.isOver else { return }
            game.resign(side.opposite)
            changed()
        }
    }

    private func greet(_ version: Int, _ name: String?) {
        guard version == NearbyInvitation.version else {
            problem = .differentVersion
            return disconnect()
        }
        let isFirst = !isConnected
        partnerName = PlayerNames.tidy(name ?? "") ?? partnerName
        contact = .good
        missing?.cancel()
        isMissing = false
        // Was bis jetzt wartete, geht erst jetzt los.
        undeliveredSince = isDelivered ? nil : clock()
        if isHost { sendState() }
        publish()
        if isFirst { onPartner?() }
    }

    private func publish() {
        onSnapshot?(RemoteSnapshot(moves: game.moves.map(\.move) + (pending.map { [$0.move] } ?? []), outcome: { [outcome = game.outcome] _ in outcome }))
    }

    // MARK: - Züge und Vorschläge

    public func send(_ move: ChessMove, ply: Int) {
        guard isHost else {
            pending = (move, ply, takebacks)
            offer = nil
            isDelivered = false
            return sendPending()
        }
        guard ply == game.moves.count, (try? game.play(move)) != nil else { return publish() }
        // Wer zieht, lehnt einen Vorschlag damit ab. Den Zug selbst kennt die Partie schon.
        proposal = nil
        sendState()
    }

    public func resign() {
        guard isHost else { return send(.resign) }
        guard !game.isOver else { return }
        game.resign(side)
        changed()
    }

    public func ask(for offer: RemoteOffer) {
        if isHost { propose(offer, by: side) } else { send(.ask(offer)) }
    }

    public func answer(_ isAccepted: Bool) {
        guard let offer else { return }
        self.offer = nil
        if isHost { settle(offer, isAccepted, by: side) } else { send(.answer(offer, isAccepted: isAccepted)) }
    }

    // MARK: - Das einladende iPhone führt

    private func play(_ move: ChessMove, _ ply: Int, _ takebacks: Int) {
        // Doppelt, überholt oder regelwidrig: Der Stand stellt klar, was gilt.
        guard takebacks == self.takebacks, ply == game.moves.count, game.sideToMove == side.opposite, (try? game.play(move)) != nil else { return sendState() }
        proposal = nil
        changed()
    }

    private func propose(_ offer: RemoteOffer, by asker: Side) {
        // Wollen beide dasselbe, muss niemand mehr antworten.
        if proposal == .init(offer: offer, side: asker.opposite) { return settle(offer, true, by: asker) }
        guard proposal == nil, game.isOver == (offer == .rematch), offer != .takeback || game.moves.contains(where: { $0.side == asker }) else { return sendState() }
        proposal = .init(offer: offer, side: asker)
        changed()
    }

    private func settle(_ offer: RemoteOffer, _ isAccepted: Bool, by answerer: Side) {
        guard proposal == .init(offer: offer, side: answerer.opposite) else { return sendState() }
        proposal = nil
        if isAccepted {
            switch offer {
            case .draw: game.agreeDraw()
            case .takeback:
                // Bis wieder dran ist, wer gefragt hat.
                game.undo(game.sideToMove == answerer ? 1 : 2)
                takebacks += 1
            case .rematch:
                let next = NearbyInvitation(hostSide: side.opposite, help: invitation.help, helpLimit: invitation.helpLimit)
                send(.next(next))
                onRematch?(next)
                return
            }
        }
        changed()
    }

    private func changed() {
        sendState()
        publish()
    }

    private func sendState() {
        number += 1
        isDelivered = false
        show(proposal)
        send(.state(NearbyState(number: number, moves: game.moves.map(\.move), takebacks: takebacks, outcome: game.outcome, proposal: proposal)))
    }

    private func show(_ proposal: NearbyState.Proposal?) {
        offer = proposal.flatMap { $0.side == side ? nil : $0.offer }
        asked = proposal.flatMap { $0.side == side ? $0.offer : nil }
    }

    // MARK: - Das eingeladene iPhone folgt

    private func adopt(_ state: NearbyState) {
        guard var new = try? ChessGame(moves: state.moves) else { return }
        new.settle(state.outcome)
        game = new
        takebacks = state.takebacks
        show(state.proposal)
        // Bestätigt, zurückgenommen oder vom Ende überholt: Nur solange genau dieser Zug fehlt, steht er noch aus.
        if let pending, game.isOver || takebacks != pending.takebacks || game.moves.count != pending.ply { self.pending = nil }
        isDelivered = pending == nil
        send(.seen(state.number))
        if isCatchingUp { sendPending() }
        isCatchingUp = false
        publish()
    }

    private func sendPending() {
        if let pending { send(.move(pending.move, ply: pending.ply, takebacks: pending.takebacks)) }
    }
}
