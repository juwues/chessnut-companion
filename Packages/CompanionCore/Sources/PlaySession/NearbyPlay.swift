import ChessDomain
import Foundation
import Observation

/// Partie zwischen zwei iPhones im selben Raum. Eines führt sie, wie es online Lichess tut: Es prüft jede Nachricht des anderen
/// und schickt danach den ganzen Stand zurück. Spielt jeder am eigenen Gerät, führt das einladende, und beide können ihren nächsten Zug
/// auch ohne Verbindung machen. Spielen beide an einem, führt dieses, und das andere schaut zu (`NearbySeat`).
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
    /// Hier wartet jemand darauf, dass das andere iPhone dazukommt und wieder jeder am eigenen Gerät spielt.
    public private(set) var isGathering = false
    /// Seit dem Umzug hierher hat noch niemand gezogen.
    public private(set) var hasJustMoved = false
    public private(set) var conflict: NearbyConflict?
    private var seat: NearbySeat
    /// Bis wohin beide die Partie kennen. Danach richtet sich, wer ohne den anderen weitergespielt hat.
    @ObservationIgnored private(set) var shared: NearbyMark {
        didSet { if shared != oldValue { onShared?() } }
    }

    @ObservationIgnored public var onSnapshot: ((RemoteSnapshot) -> Void)?
    /// Das andere iPhone ist zum ersten Mal da.
    @ObservationIgnored public var onPartner: (() -> Void)?
    /// Die Partie ist umgezogen, siehe `nearbyGame`.
    @ObservationIgnored var onRelocate: (() -> Void)?
    /// `shared` gilt neu und soll einen Neustart überstehen.
    @ObservationIgnored var onShared: (() -> Void)?
    /// Der Stand, gegen den sich die beiden entschieden haben.
    @ObservationIgnored public var onDiscard: ((ChessGame) -> Void)?
    /// Beide wollen eine Revanche.
    @ObservationIgnored public var onRematch: ((NearbyInvitation) -> Void)?

    let ownName: String?
    private let link: any NearbyLink
    private let heartbeat: Duration
    private let patience: Duration
    /// Wer führt, hat hier den gültigen Stand, der andere den zuletzt bestätigten.
    @ObservationIgnored private var game: ChessGame
    /// Wer beitritt, kennt die Partie noch nicht.
    @ObservationIgnored private var isJoining: Bool
    /// `false`: Auf dem anderen iPhone läuft eine Fassung, in der die Partie nicht umziehen kann.
    @ObservationIgnored private var partnerKnowsSeats = true
    /// Womit sich dieses iPhone beim Verbinden gemeldet hat.
    @ObservationIgnored private var claim: NearbyState?
    /// Nur bei dem iPhone, das nicht führt: eigener Zug, den das andere noch nicht bestätigt hat.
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

    /// `moves`: bisherige Züge einer Partie, die fortgesetzt wird. `isJoining`: Sie kommt erst vom anderen iPhone.
    /// `heartbeat`: Abstand der Lebenszeichen. Nach vieren ohne Antwort ist die Verbindung schwach, nach neun verloren.
    /// `patience`: So lange darf der andere fehlen, bevor es heißt, dass er fehlt.
    public init(_ nearby: NearbyGame, startFEN: String = ChessGame.standardFEN, moves: [ChessMove] = [], outcome: GameOutcome? = nil, isJoining: Bool = false, ownName: String?, link: any NearbyLink, heartbeat: Duration = .seconds(1), patience: Duration = .seconds(2)) throws {
        invitation = nearby.invitation
        isHost = nearby.isHost
        partnerName = nearby.partnerName
        takebacks = nearby.takebacks
        self.ownName = PlayerNames.tidy(ownName ?? "")
        self.link = link
        self.heartbeat = heartbeat
        self.patience = patience
        self.isJoining = isJoining
        seat = nearby.currentSeat
        game = try ChessGame(startFEN: startFEN, moves: moves)
        game.restore(outcome: outcome)
        // Ohne Angabe fehlt dem anderen höchstens der eigene letzte Zug.
        let isLastOwn = nearby.place != .there && game.lastMove?.side == nearby.side
        shared = nearby.shared ?? NearbyMark(moves: moves.count - (isLastOwn ? 1 : 0), takebacks: nearby.takebacks)
        // Ob der eigene letzte Zug vor der Unterbrechung noch ankam, weiß nur das andere iPhone.
        if nearby.place != .there, let last = game.lastMove, last.side == nearby.side {
            isDelivered = false
            if nearby.place == .apart, !isHost {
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
    public var nearbyGame: NearbyGame {
        var game = NearbyGame(invitation: invitation, isHost: isHost, partnerName: partnerName, takebacks: takebacks, seat: seat)
        game.shared = shared
        return game
    }
    public var startFEN: String { game.startFEN }
    /// Was das andere iPhone scannt, wenn es die Partie nicht hat.
    public var code: URL { invitation.url(seeksHost: !isHost) }
    public var place: NearbyGame.Place { nearbyGame.place }
    /// Dieses iPhone hat den gültigen Stand.
    private var leads: Bool { seat.place.map { ($0 == .host) == isHost } ?? isHost }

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
        conflict = nil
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
            claim = !isJoining && (leads || pending != nil) ? currentState() : nil
            claim?.shared = shared
            send(.hello(version: NearbyInvitation.version, name: ownName, seat: seat, claim: claim))
            if isGathering { send(.split) }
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
        if case .hello(let version, let name, let seat, let claim) = message { return greet(version, name, seat, claim) }
        guard isConnected else {
            // Die App ist dort offen, die Partie nicht, siehe `NearbyLookout`. Dann weiß man mehr, als dass er gesucht wird.
            if case .ping = message, contact != .away { contact = .away }
            return
        }
        switch message {
        case .hello, .ping: break
        case .away: lose(.away)
        case .state(let state): adopt(state)
        case .next(let invitation): if !isHost, game.isOver { onRematch?(invitation) }
        case .seen(let number):
            guard number == self.number else { return }
            isDelivered = true
            shareAll()
        case .move(let move, let ply, let takebacks): if leads { play(move, ply, takebacks) }
        case .ask(let offer): if leads { propose(offer, by: side.opposite) }
        case .answer(let offer, let isAccepted): if leads { settle(offer, isAccepted, by: side.opposite) }
        case .resign:
            guard leads, !game.isOver else { return }
            game.resign(side.opposite)
            changed()
        case .split: if place == .here { split() }
        case .choose(let keepsHost): if isHost { choose(keepsHost: keepsHost) } else { settleConflict(keepsHost: keepsHost) }
        }
    }

    private func greet(_ version: Int, _ name: String?, _ otherSeat: NearbySeat?, _ otherClaim: NearbyState?) {
        // Wer den Umzug nicht kennt, zöge an seinem Gerät einfach weiter.
        guard version == NearbyInvitation.version, otherSeat != nil || seat.moves == 0 else {
            problem = .differentVersion
            return disconnect()
        }
        let isFirst = !isConnected, other = otherSeat ?? NearbySeat()
        partnerName = PlayerNames.tidy(name ?? "") ?? partnerName
        partnerKnowsSeats = otherSeat != nil
        contact = .good
        missing?.cancel()
        isMissing = false
        // Was bis jetzt wartete, geht erst jetzt los.
        undeliveredSince = isDelivered ? nil : clock()
        if seat != other, let claim, let otherClaim {
            // Wer auf den anderen wartet, tut das auch nach dem Abgleich.
            let wasGathering = isGathering
            merge(claim, otherClaim)
            isGathering = wasGathering && place != .apart
        } else if !isJoining, seat.moves > other.moves || seat.moves == other.moves && leads {
            if !isGathering { sendState() }
        } else {
            // Der Stand des anderen ist neuer und kommt gleich.
            isGathering = false
        }
        if isGathering, conflict == nil { split() }
        publish()
        if isFirst, !isJoining { onPartner?() }
    }

    private func publish() {
        onSnapshot?(RemoteSnapshot(moves: game.moves.map(\.move) + (pending.map { [$0.move] } ?? []), outcome: { [outcome = game.outcome] _ in outcome }))
    }

    // MARK: - Züge und Vorschläge

    public func send(_ move: ChessMove, ply: Int) {
        guard leads else {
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
        guard leads else { return send(.resign) }
        guard !game.isOver else { return }
        game.resign(side)
        changed()
    }

    public func ask(for offer: RemoteOffer) {
        if leads { propose(offer, by: side) } else { send(.ask(offer)) }
    }

    public func answer(_ isAccepted: Bool) {
        guard let offer else { return }
        self.offer = nil
        if leads { settle(offer, isAccepted, by: side) } else { send(.answer(offer, isAccepted: isAccepted)) }
    }

    // MARK: - Dieses iPhone führt

    private func play(_ move: ChessMove, _ ply: Int, _ takebacks: Int) {
        // Doppelt, überholt oder regelwidrig: Der Stand stellt klar, was gilt.
        guard takebacks == self.takebacks, ply == game.moves.count, game.sideToMove == side.opposite, (try? game.play(move)) != nil else { return sendState() }
        proposal = nil
        // Er hat ihn selbst gemacht, kennt also auch diesen Stand.
        shareAll()
        changed()
    }

    private func propose(_ offer: RemoteOffer, by asker: Side) {
        // Wollen beide dasselbe, muss niemand mehr antworten.
        if proposal == .init(offer: offer, side: asker.opposite) { return settle(offer, true, by: asker) }
        guard proposal == nil, seat.place == nil, game.isOver == (offer == .rematch), offer != .takeback || game.moves.contains(where: { $0.side == asker }) else { return sendState() }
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
        send(.state(currentState()))
    }

    /// Samt dem eigenen Zug, den der andere noch nicht bestätigt hat.
    private func currentState() -> NearbyState {
        var known = game
        if let pending { _ = try? known.play(pending.move) }
        return NearbyState(number: number, moves: known.moves.map(\.move), takebacks: takebacks, outcome: known.outcome, proposal: proposal, seat: seat,
                           startFEN: known.startFEN == ChessGame.standardFEN ? nil : known.startFEN)
    }

    private func shareAll() { shared = NearbyMark(moves: game.moves.count, takebacks: takebacks) }

    private func show(_ proposal: NearbyState.Proposal?) {
        offer = proposal.flatMap { $0.side == side ? nil : $0.offer }
        asked = proposal.flatMap { $0.side == side ? $0.offer : nil }
    }

    // MARK: - Dieses iPhone folgt

    private func adopt(_ state: NearbyState) {
        guard conflict == nil, let new = state.game else { return }
        let seat = state.seat ?? NearbySeat(), hasMoved = seat != self.seat
        if seat == self.seat {
            guard !leads else { return }
        } else if seat.moves > self.seat.moves || seat.moves == self.seat.moves && !isHost {
            // Was hier eben noch gezogen wurde, soll dort nicht fehlen.
            if leads, !isDelivered, let last = game.lastMove, last.side == side { pending = (last.move, game.moves.count - 1, takebacks) }
            takebacks = state.takebacks
            relocate(to: seat)
        } else {
            // Überholt: Die Partie liegt inzwischen woanders.
            return sendState()
        }
        game = new
        takebacks = state.takebacks
        shareAll()
        show(state.proposal)
        // Bestätigt, zurückgenommen oder vom Ende überholt: Nur solange genau dieser Zug fehlt, steht er noch aus.
        if let pending, game.isOver || takebacks != pending.takebacks || game.moves.count != pending.ply { self.pending = nil }
        isDelivered = pending == nil
        send(.seen(state.number))
        if leads, let pending {
            // Zieht wieder jeder am eigenen Gerät, führt dieses vielleicht schon selbst.
            self.pending = nil
            _ = try? game.play(pending.move)
            sendState()
        } else if isCatchingUp || hasMoved {
            sendPending()
        }
        isCatchingUp = false
        publish()
        guard isJoining else { return }
        isJoining = false
        onPartner?()
    }

    private func sendPending() {
        if let pending { send(.move(pending.move, ply: pending.ply, takebacks: pending.takebacks)) }
    }

    // MARK: - Umzug

    /// Ab jetzt ziehen beide an diesem iPhone. Dafür braucht es den anderen nicht: Er erfährt es, sobald er wieder da ist.
    func moveHere() {
        guard place != .here, conflict == nil else { return }
        if let pending { _ = try? game.play(pending.move) }
        pending = nil
        relocate(to: seat.moved(to: isHost ? .host : .guest))
        hasJustMoved = true
        sendState()
        publish()
        guard !partnerKnowsSeats else { return }
        // Dort zöge sonst jemand weiter, ohne dass es hier ankommt.
        problem = .differentVersion
        disconnect()
    }

    /// Ab jetzt zieht wieder jeder am eigenen Gerät. Ist der andere nicht da, wartet dieses iPhone auf ihn, bis `stopGathering` kommt.
    func split() {
        guard place != .apart, conflict == nil else { return }
        guard isConnected else {
            isGathering = true
            // Hat der andere nur die App offen, erfährt er davon.
            return send(.split)
        }
        guard leads else { return send(.split) }
        relocate(to: seat.moved(to: nil))
        sendState()
        publish()
    }

    public func stopGathering() { isGathering = false }

    /// Beide ziehen an diesem iPhone, und hier hat sich etwas geändert.
    func follow(_ new: ChessGame) {
        guard place == .here, new.moves.map(\.move) != game.moves.map(\.move) || new.outcome != game.outcome else { return }
        if new.moves.count < game.moves.count { takebacks += 1 }
        if new.moves.count > game.moves.count { hasJustMoved = false }
        game = new
        sendState()
    }

    private func relocate(to seat: NearbySeat) {
        self.seat = seat
        (proposal, isGathering, hasJustMoved) = (nil, false, false)
        show(nil)
        onRelocate?()
    }

    private func merge(_ own: NearbyState, _ other: NearbyState) {
        guard let ownGame = own.game, let otherGame = other.game else { return }
        let takebacks = max(own.takebacks, other.takebacks)
        switch NearbyMerge(host: isHost ? own : other, guest: isHost ? other : own) {
        case .ask:
            conflict = NearbyConflict(own: ownGame, other: otherGame, takebacks: takebacks, moves: max(own.seat?.moves ?? 0, other.seat?.moves ?? 0))
        case .settled(let seat, let keepsHost): settle(on: keepsHost == isHost ? ownGame : otherGame, takebacks: takebacks, seat)
        }
    }

    private func settle(on new: ChessGame, takebacks: Int, _ seat: NearbySeat) {
        pending = nil
        game = new
        self.takebacks = takebacks
        shareAll()
        relocate(to: seat)
        isDelivered = true
        if leads { sendState() }
    }

    /// Welcher der beiden Stände aus `conflict` gilt. Danach zieht wieder jeder am eigenen Gerät.
    public func choose(own: Bool) { choose(keepsHost: own == isHost) }

    private func choose(keepsHost: Bool) {
        guard conflict != nil else { return }
        send(.choose(keepsHost: keepsHost))
        if isHost { settleConflict(keepsHost: keepsHost) }
    }

    private func settleConflict(keepsHost: Bool) {
        guard let conflict else { return }
        let keepsOwn = keepsHost == isHost
        self.conflict = nil
        onDiscard?(keepsOwn ? conflict.other : conflict.own)
        settle(on: keepsOwn ? conflict.own : conflict.other, takebacks: conflict.takebacks, NearbySeat(place: nil, moves: conflict.moves + 1))
        publish()
    }
}
