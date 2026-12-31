import Analysis
import BoardLink
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private struct NoEngine: MoveProvider {
    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove { throw EngineError.noLegalMove }
}

/// 2. Dg4 verliert die Dame, alles andere ist ausgeglichen.
private struct QueenAnalyzer: PositionAnalyzer {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let line = switch position.moves {
        case ["e2e4", "d7d5"]: EngineLine(score: .centipawns(60), pv: ["e4d5"], depth: 10)
        case ["e2e4", "d7d5", "d1g4"]: EngineLine(score: .centipawns(900), pv: ["c8g4", "f2f3"], depth: 10)
        default: EngineLine(score: .centipawns(0), pv: [], depth: 10)
        }
        return PositionEvaluation(lines: [line])
    }
}

/// Ein iPhone mit seiner Seite der Partie.
@MainActor private final class Phone {
    let play: NearbyPlay
    let session: GameSession
    private(set) var saved: GameRecord?
    private(set) var next: NearbyInvitation?

    init(_ record: GameRecord, name: String, link: SimulatedNearbyLink, board: BoardHub? = nil, usesLiveCoach: Bool = true, heartbeat: Duration = .seconds(60), patience: Duration = .milliseconds(100)) throws {
        play = try NearbyPlay(record.nearby!, startFEN: record.startFEN, moves: record.moves, outcome: record.outcome, ownName: name, link: link, heartbeat: heartbeat, patience: patience)
        var save: (GameRecord) -> Void = { _ in }
        session = try GameSession(record: record, opponent: NoEngine(), analyzer: QueenAnalyzer(), isLiveCoachOn: { _, _ in usesLiveCoach }, board: board, remote: play) { save($0.record) }
        save = { [weak self] in self?.saved = $0 }
        play.onRematch = { [weak self] in self?.next = $0 }
        session.start()
    }

    @discardableResult func move(_ uci: String) -> Bool { session.play(ChessMove(uci: uci)!) }
    var moves: [String] { session.game.uciMoves }
}

/// Zwei iPhones, die sich jederzeit verlieren, wiederfinden und neu starten können. Das einladende spielt Weiß.
@MainActor private final class Room {
    let invitation: NearbyInvitation
    private(set) var host: Phone
    private(set) var guest: Phone
    private(set) var hostLink: SimulatedNearbyLink
    private(set) var guestLink: SimulatedNearbyLink
    private var time = ContinuousClock.now

    /// `heartbeat`: Nur wo es um Lebenszeichen geht kurz, sonst rissen sie auf einem ausgelasteten Rechner von selbst ab.
    init(help: CoachAudience = .nobody, limit: Int? = nil, usesLiveCoach: Bool = true, guestBoard: BoardHub? = nil, heartbeat: Duration = .seconds(60)) async throws {
        invitation = NearbyInvitation(hostSide: .white, help: help, helpLimit: limit)
        (hostLink, guestLink) = SimulatedNearbyLink.pair()
        host = try Phone(GameRecord(nearby: NearbyGame(invitation: invitation, isHost: true, partnerName: "Anna")), name: "Julius", link: hostLink, usesLiveCoach: usesLiveCoach, heartbeat: heartbeat)
        guest = try Phone(GameRecord(nearby: NearbyGame(invitation: invitation, isHost: false, partnerName: "Julius")), name: "Anna", link: guestLink, board: guestBoard, heartbeat: heartbeat)
        await connected()
    }

    func connected() async {
        await eventually("verbunden") { host.play.isConnected && guest.play.isConnected }
    }

    /// Lässt so viele Lebenszeichen vergehen, ohne zu warten.
    func pass(_ beats: Int) async throws {
        for _ in 0..<beats {
            time += .seconds(60)
            for phone in [host, guest] {
                phone.play.clock = { [time] in time }
                phone.play.beat()
            }
            // Bis dahin ist alles angekommen, was dabei losging.
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    func bothHave(_ moves: String) async {
        let moves = moves.split(separator: " ").map(String.init)
        await eventually("\(moves), sind \(host.moves) und \(guest.moves)") { host.moves == moves && guest.moves == moves }
    }

    func play(_ moves: String) async {
        for (index, move) in moves.split(separator: " ").enumerated() {
            let phone = index % 2 == 0 ? host : guest
            await eventually("\(move) möglich") { phone.move(String(move)) }
        }
        await bothHave(moves)
    }

    /// Beide Apps werden beendet und mit dem geöffnet, was sie gespeichert hatten.
    func restart() throws {
        host.session.pause()
        guest.session.pause()
        (hostLink, guestLink) = SimulatedNearbyLink.pair()
        host = try Phone(#require(host.saved), name: "Julius", link: hostLink)
        guest = try Phone(#require(guest.saved), name: "Anna", link: guestLink)
    }
}

@MainActor @Suite struct NearbyTests {
    @Test func movesGoBackAndForth() async throws {
        let room = try await Room()
        #expect(room.host.session.phase == .playerToMove && room.guest.session.phase == .opponentThinking)
        #expect(!room.guest.move("e7e5"))
        await room.play("e2e4 e7e5 g1f3")
        #expect(room.guest.session.phase == .playerToMove && room.guest.session.playerSide == .black)
        #expect(room.host.session.name(of: .black) == "Anna" && room.guest.session.name(of: .white) == "Julius")
        #expect(room.guest.session.name(of: .black) == "Du")
        #expect(room.host.saved?.moves.count == 3 && room.guest.saved?.moves.count == 3)
    }

    /// Beide Geräte liegen auf demselben Tisch, sonst klänge jeder Zug doppelt.
    @Test func eachPhoneSoundsOnlyItsOwnMoves() async throws {
        let room = try await Room()
        await room.play("e2e4 d7d5")
        #expect(room.host.session.soundMoment(isAtBoard: false, reads: []).move == nil)
        #expect(room.guest.session.soundMoment(isAtBoard: false, reads: []).move == .move)
        #expect(room.host.move("e4d5"))
        await room.bothHave("e2e4 d7d5 e4d5")
        #expect(room.host.session.soundMoment(isAtBoard: false, reads: []).move == .capture)
        #expect(room.guest.session.soundMoment(isAtBoard: false, reads: []).move == nil)
    }

    /// Hilfe gibt es nur, wenn der Einladende sie erlaubt.
    @Test func noHelpAndNoHandover() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        let session = room.host.session
        #expect(!session.hasCoach && !session.canTakeBack && !session.canHandOver && !session.canAbort && !session.isTwoPlayer)
        session.takeBack()
        session.agreeDraw()
        #expect(session.game.moves.count == 2 && !session.isEnded)
        #expect(session.exits.map(\.title) == ["Später weiterspielen", "Remis anbieten", "Aufgeben"])
        #expect(session.exits.first?.detail == "Die Partie bleibt auf beiden Geräten gespeichert")
    }

    // MARK: - Coach und Tipps

    /// Wer einlädt, legt fest, wer sie verwenden darf. Beide Geräte wissen es voneinander.
    @Test(arguments: [(CoachAudience.nobody, false, false), (.both, true, true), (.own, true, false), (.partner, false, true)])
    func hostDecidesWhoGetsHelp(help: CoachAudience, host: Bool, guest: Bool) async throws {
        let room = try await Room(help: help)
        #expect(room.host.session.hasCoach == host && room.guest.session.hasCoach == guest)
        #expect(room.host.play.nearbyGame.help == help)
        #expect(room.guest.play.nearbyGame.help.includes(.black, ownSide: .black) == guest)
        #expect(room.guest.play.nearbyGame.help.includes(.white, ownSide: .black) == host)
        await room.play("e2e4 e7e5")
        room.host.session.requestHint()
        #expect((room.host.session.talk?.kind == .hint) == host)
        // Zurücknehmen und Übergeben hängen nicht daran.
        #expect(!room.host.session.canTakeBack && !room.host.session.canHandOver)
    }

    /// Der Live-Coach meldet sich nur bei dem, der gezogen hat, und hält niemanden auf.
    @Test func liveCoachSpeaksOnlyOnThePhoneOfTheMove() async throws {
        let room = try await Room(help: .both)
        await room.play("e2e4 d7d5 d1g4")
        await eventually("Meldung") { room.host.session.talk?.kind == .mistake }
        #expect(room.host.session.phase == .opponentThinking && room.host.session.opponentPause == nil)
        #expect(room.guest.session.phase == .playerToMove && room.guest.session.talk == nil)
        // Zieht der andere inzwischen, bleibt die Meldung stehen, bis hier jemand zieht oder sie schließt.
        room.guest.move("c8g4")
        await room.bothHave("e2e4 d7d5 d1g4 c8g4")
        #expect(room.host.session.talk?.kind == .mistake)
        room.host.move("f2f3")
        #expect(room.host.session.talk == nil)
    }

    @Test func liveCoachCanBeOffWhileHintsStay() async throws {
        let room = try await Room(help: .both, usesLiveCoach: false)
        await room.play("e2e4 d7d5 d1g4")
        try await Task.sleep(for: .milliseconds(80))
        #expect(room.host.session.talk == nil && room.host.session.hasCoach)
    }

    /// Auch nach einer Meldung des Coachs muss der andere zustimmen.
    @Test func takingBackAfterTheCoachNeedsThePartner() async throws {
        let room = try await Room(help: .own)
        await room.play("e2e4 d7d5 d1g4")
        await eventually("Meldung") { room.host.session.talk != nil }
        room.host.session.takeBack()
        #expect(room.host.session.talk == nil && room.host.moves.count == 3)
        await eventually("Bitte") { room.guest.play.offer == .takeback && room.host.play.asked == .takeback }
        room.guest.play.answer(true)
        await room.bothHave("e2e4 d7d5")
        #expect(room.host.session.phase == .playerToMove)
    }

    /// Nimmt der andere zurück oder gibt er auf, spricht der Coach nicht weiter über eine Stellung, die es nicht mehr gibt.
    @Test func coachFallsSilentWhenTheGameChangesElsewhere() async throws {
        let room = try await Room(help: .own)
        await room.play("e2e4 d7d5")
        room.host.session.requestHint()
        #expect(room.host.session.talk?.kind == .hint)
        room.guest.play.ask(for: .takeback)
        await eventually("Bitte") { room.host.play.offer == .takeback }
        room.host.play.answer(true)
        #expect(room.host.session.talk == nil)
        await room.bothHave("e2e4")
        room.guest.move("d7d5")
        await room.bothHave("e2e4 d7d5")
        room.host.session.requestHint()
        #expect(room.host.session.talk?.kind == .hint)
        room.guest.session.resign()
        await eventually("aufgegeben") { room.host.session.isEnded }
        #expect(room.host.session.talk == nil)
    }

    /// Hilfe hängt am Menschen, nicht an der Farbe.
    @Test func helpSurvivesRestartAndRematch() async throws {
        let room = try await Room(help: .partner, limit: 3)
        await room.play("e2e4 e7e5")
        try room.restart()
        await room.connected()
        #expect(!room.host.session.hasCoach && room.guest.session.hasCoach)
        room.guest.session.resign()
        await eventually("zu Ende") { room.guest.session.isEnded && room.host.session.isEnded }
        room.guest.play.ask(for: .rematch)
        await eventually("Vorschlag") { room.host.play.offer == .rematch }
        room.host.play.answer(true)
        await eventually("Revanche") { room.guest.next != nil }
        let next = try #require(room.guest.next)
        #expect(next.hostSide == .black && next.help == .partner && next.helpLimit == 3)
        #expect(NearbyGame(invitation: next, isHost: false, partnerName: nil).help == .own)
    }

    /// Je Stellung zählt ein Tipp einmal, egal wie viel er verrät und wie oft man nachsieht.
    @Test func hintsRunOut() async throws {
        let room = try await Room(help: .both, limit: 1)
        await room.play("e2e4 e7e5")
        func hint() async {
            room.host.session.requestHint()
            await eventually("Tipp") { room.host.session.talk?.messages.isEmpty == false }
        }
        #expect(room.host.session.hintsLeft == 1 && room.host.session.canRequestHint)
        await hint()
        #expect(room.host.session.hintsLeft == 0 && room.guest.session.hintsLeft == 1)
        room.host.session.closeTalk()
        #expect(room.host.session.canRequestHint)
        await hint()
        #expect(room.host.session.hintsLeft == 0)
        room.host.move("g1f3")
        await room.bothHave("e2e4 e7e5 g1f3")
        room.guest.move("b8c6")
        await room.bothHave("e2e4 e7e5 g1f3 b8c6")
        #expect(!room.host.session.canRequestHint)
        room.host.session.requestHint()
        #expect(room.host.session.talk == nil)
        // Auch ein Neustart gibt keine neuen.
        try room.restart()
        await room.connected()
        #expect(room.host.session.hintsLeft == 0 && room.guest.session.hintsLeft == 1 && !room.host.session.canRequestHint)
    }

    /// Meldungen des Live-Coachs zählen getrennt von den Tipps, und Zurücknehmen gibt keine zurück.
    @Test func coachMessagesRunOut() async throws {
        let room = try await Room(help: .own, limit: 1)
        await room.play("e2e4 d7d5 d1g4")
        await eventually("Meldung") { room.host.session.talk?.kind == .mistake }
        #expect(room.host.session.messagesLeft(for: .white) == 0 && room.host.session.hintsLeft == 1)
        room.host.session.takeBack()
        await eventually("Bitte") { room.guest.play.offer == .takeback }
        room.guest.play.answer(true)
        await room.bothHave("e2e4 d7d5")
        // Nach dem Neustart weiß der Coach nicht mehr, wozu er schon etwas gesagt hat, die Zahl gilt trotzdem.
        try room.restart()
        await room.connected()
        room.host.move("d1g4")
        await room.bothHave("e2e4 d7d5 d1g4")
        try await Task.sleep(for: .milliseconds(80))
        #expect(room.host.session.talk == nil && room.host.session.messagesLeft(for: .white) == 0)
    }

    @Test func withoutLimitNothingIsCounted() async throws {
        let room = try await Room(help: .own)
        await room.play("e2e4 d7d5 d1g4")
        await eventually("Meldung") { room.host.session.talk != nil }
        #expect(room.host.session.hintsLeft == nil && room.host.session.messagesLeft(for: .white) == nil && room.host.saved?.helpUse == nil)
    }

    @Test func checkmateEndsBothGames() async throws {
        let room = try await Room()
        await room.play("f2f3 e7e5 g2g4 d8h4")
        let mate = GameOutcome.win(.black, .checkmate)
        #expect(room.host.session.phase == .over(mate) && room.guest.session.phase == .over(mate))
        await eventually("angekommen") { room.host.play.isDelivered && room.guest.play.isDelivered }
        #expect(room.host.saved?.outcome == mate && room.guest.saved?.outcome == mate)
        #expect(room.guest.saved?.resultTitle == "Gewonnen gegen Julius")
    }

    @Test func eitherSideCanResign() async throws {
        for hostResigns in [true, false] {
            let room = try await Room()
            await room.play("e2e4")
            (hostResigns ? room.host : room.guest).session.resign()
            let outcome = GameOutcome.win(hostResigns ? .black : .white, .resignation)
            await eventually("aufgegeben") { room.host.saved?.outcome == outcome && room.guest.saved?.outcome == outcome }
        }
    }

    // MARK: - Vorschläge

    @Test func drawNeedsBoth() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guest.play.ask(for: .draw)
        await eventually("Angebot") { room.host.play.offer == .draw && room.guest.play.asked == .draw }
        room.host.play.answer(false)
        await eventually("abgelehnt") { room.guest.play.asked == nil }
        #expect(!room.host.session.isEnded)
        room.host.play.ask(for: .draw)
        await eventually("Angebot") { room.guest.play.offer == .draw }
        room.guest.play.answer(true)
        await eventually("Remis") { room.host.session.phase == .over(.draw(.agreement)) && room.guest.session.phase == .over(.draw(.agreement)) }
    }

    @Test func movingDeclinesTheOffer() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.host.play.ask(for: .draw)
        await eventually("Angebot") { room.guest.play.offer == .draw }
        room.guest.move("e7e5")
        await eventually("erledigt") { room.host.play.asked == nil && room.guest.play.offer == nil }
        #expect(!room.host.session.isEnded)
    }

    /// Wollen beide dasselbe, muss niemand antworten.
    @Test func crossingOffersAgree() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.host.play.ask(for: .draw)
        room.guest.play.ask(for: .draw)
        await eventually("Remis") { room.host.session.isEnded && room.guest.session.isEnded }
    }

    @Test func takeBackGoesToWhoeverAsked() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5 g1f3")
        // Der Gegner hat schon geantwortet, also gehen beide Züge zurück.
        room.guest.play.ask(for: .takeback)
        await eventually("Bitte") { room.host.play.offer == .takeback }
        room.host.play.answer(true)
        await room.bothHave("e2e4")
        #expect(room.guest.session.phase == .playerToMove)
        room.host.play.ask(for: .takeback)
        await eventually("Bitte") { room.guest.play.offer == .takeback }
        room.guest.play.answer(true)
        await room.bothHave("")
        #expect(room.host.session.phase == .playerToMove)
    }

    @Test func nothingToTakeBack() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.guest.play.ask(for: .takeback)
        try await Task.sleep(for: .milliseconds(30))
        #expect(room.host.play.offer == nil && room.guest.play.asked == nil)
    }

    @Test func rematchSwapsColorsAndGetsItsOwnKey() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.guest.play.ask(for: .rematch)
        try await Task.sleep(for: .milliseconds(30))
        #expect(room.host.play.offer == nil)
        room.guest.session.resign()
        await eventually("zu Ende") { room.guest.session.isEnded }
        room.guest.play.ask(for: .rematch)
        await eventually("Vorschlag") { room.host.play.offer == .rematch }
        room.host.play.answer(true)
        room.host.session.pause()
        await eventually("Revanche") { room.host.next != nil && room.host.next == room.guest.next }
        let next = try #require(room.host.next)
        #expect(next.hostSide == .black && next.id != room.invitation.id && next.key != room.invitation.key)
    }

    // MARK: - Unterbrechungen

    /// Jeder kann seinen nächsten Zug auch ohne Verbindung machen.
    @Test func movesWaitForTheConnection() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.host.play.isConnected && !room.guest.play.isConnected }
        #expect(room.host.session.exits.map(\.isEnabled) == [true, false, false])
        #expect(room.host.session.exits.dropFirst().map(\.detail) == ["Sobald Anna wieder da ist", "Sobald Anna wieder da ist"])
        #expect(room.host.move("g1f3") && !room.host.play.isDelivered)
        room.hostLink.isReachable = true
        await room.bothHave("e2e4 e7e5 g1f3")
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.guest.play.isConnected }
        #expect(room.guest.move("b8c6") && !room.guest.play.isDelivered)
        room.hostLink.isReachable = true
        await room.bothHave("e2e4 e7e5 g1f3 b8c6")
        await eventually("bestätigt") { room.host.play.isDelivered && room.guest.play.isDelivered }
    }

    /// Die Verbindung ist tot, ohne dass es jemand meldet, etwa weil das WLAN weg ist.
    @Test func silenceCountsAsDisconnected() async throws {
        let room = try await Room(heartbeat: .milliseconds(50))
        await room.play("e2e4")
        room.guestLink.losesMessages = true
        room.guest.move("e7e5")
        #expect(!room.guest.play.isDelivered)
        // Nur eine neue Verbindung bringt den Zug noch hinüber.
        await room.bothHave("e2e4 e7e5")
    }

    @Test func leavingTheAppDisconnectsAtOnce() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.guest.session.setInBackground(true)
        await eventually("getrennt") { !room.host.play.isConnected }
        #expect(room.host.play.contact == .away && room.guest.play.contact == .searching)
        #expect(room.host.session.clock.running == nil)
        room.guest.session.setInBackground(false)
        await room.connected()
        room.guest.move("e7e5")
        await room.bothHave("e2e4 e7e5")
    }

    // MARK: - Was die App dazu sagt

    /// Wer geht, sagt es. Ein kurzer Blick auf eine Nachricht ist noch keine Meldung wert.
    @Test func leavingIsNotALostConnection() async throws {
        let room = try await Room()
        await room.play("e2e4")
        #expect(room.host.play.contact == .good && room.host.play.contactNote == nil && room.host.play.waitReason == nil)
        room.guest.session.pause()
        await eventually("abgemeldet") { room.host.play.contact == .away }
        #expect(room.host.play.waitReason == "Sobald Anna wieder da ist")
        await eventually("Meldung") { room.host.play.isMissing }
        #expect(room.host.play.contactNote == ContactNote(title: "Anna hat die Partie gerade nicht offen", detail: "Es geht weiter, sobald Anna zurück ist.", offer: .together))
        // Der Abschied bleibt der Grund, auch wenn danach die Verbindung endet und lange nichts kommt.
        try await room.pass(1)
        #expect(room.host.play.contact == .away)
        room.guest.play.connect()
        await room.connected()
        #expect(room.host.play.contact == .good && !room.host.play.isMissing && room.host.play.contactNote == nil)
        // Wer selbst weg war, bekommt nicht vorgehalten, dass der andere fehlte.
        #expect(!room.guest.play.isMissing)
    }

    @Test func lostConnectionNamesTheReasonAndTheMove() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.hostLink.isReachable = false
        await eventually("Meldung") { room.host.play.isMissing && room.guest.play.isMissing }
        #expect(room.host.play.contact == .lost)
        let reason = "Die App sucht von selbst weiter. Ist WLAN auf beiden Geräten an?"
        #expect(room.host.play.contactNote == ContactNote(title: "Verbindung zu Anna verloren", detail: "\(reason) Deinen nächsten Zug kannst du schon machen.", offer: .together))
        // Der letzte Zug kam an, und am Zug ist der andere: Dazu gibt es nichts zu sagen.
        #expect(room.guest.play.contactNote?.detail == reason)
        room.host.move("g1f3")
        #expect(room.host.play.contactNote?.detail == "\(reason) Dein Zug ist gespeichert und kommt dann an.")
        room.hostLink.isReachable = true
        await room.bothHave("e2e4 e7e5 g1f3")
        #expect(room.host.play.contactNote == nil && room.host.play.returnNote == "Anna ist wieder da")
    }

    /// Schwach heißt: Die Verbindung besteht noch, und alles geht weiter.
    @Test func weakConnectionSettlesSlowly() async throws {
        let room = try await Room()
        await room.play("e2e4")
        await eventually("bestätigt") { room.host.play.isDelivered }
        try await room.pass(3)
        #expect(room.host.play.contact == .good && room.guest.play.contact == .good)
        room.guestLink.losesMessages = true
        try await room.pass(3)
        #expect(room.host.play.contact == .good)
        try await room.pass(2)
        #expect(room.host.play.contact == .weak && room.host.play.isConnected && room.host.play.contactNote == nil)
        #expect(room.guest.play.contact == .good)
        room.guestLink.losesMessages = false
        try await room.pass(2)
        #expect(room.host.play.contact == .weak)
        try await room.pass(3)
        #expect(room.host.play.contact == .good)
    }

    @Test func moveThatDoesNotArriveIsNamed() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        await eventually("bestätigt") { room.host.play.isDelivered }
        try await room.pass(1)
        room.hostLink.losesMessages = true
        room.host.move("g1f3")
        try await room.pass(1)
        #expect(room.host.play.contact == .good)
        try await room.pass(1)
        #expect(room.host.play.contact == .weak && !room.host.play.isMoveStuck && room.host.play.contactNote == nil)
        try await room.pass(2)
        #expect(room.host.play.contactNote == ContactNote(title: "Dein Zug ist unterwegs", detail: "Die Verbindung zu Anna ist gerade langsam. Du musst nichts tun."))
        // Bleibt es still, hilft nur eine neue Verbindung. Sie bringt den Zug gleich mit.
        try await room.pass(7)
        await room.bothHave("e2e4 e7e5 g1f3")
        await eventually("bestätigt") { room.host.play.isDelivered }
        #expect(!room.host.play.isMoveStuck && room.host.play.contactNote == nil)
    }

    /// Nach dem Öffnen weiß die App noch nicht, warum der andere fehlt, und behauptet nichts.
    @Test func reopenedGameSearchesFirst() async throws {
        let (link, _) = SimulatedNearbyLink.pair()
        var record = GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: false, partnerName: nil))
        record.moves = ["e2e4", "e7e5"].map { ChessMove(uci: $0)! }
        let phone = try Phone(record, name: "Anna", link: link)
        #expect(phone.play.contact == .searching && phone.play.contactNote == nil)
        await eventually("Meldung") { phone.play.isMissing }
        // Ob der letzte Zug noch ankam, ist offen.
        #expect(phone.play.contactNote == ContactNote(title: "Dein Gegenüber wird gesucht",
            detail: "Öffnet die Partie auf beiden Geräten. Ist WLAN überall an? Dein Zug ist gespeichert und kommt dann an.", offer: .together))
    }

    @Test func unknownEndIsNamed() async throws {
        let room = try await Room()
        await room.play("f2f3 e7e5 g2g4")
        room.guestLink.isReachable = false
        await eventually("getrennt") { room.guest.play.isMissing && room.host.play.isMissing }
        room.guest.move("d8h4")
        #expect(room.guest.play.contactNote?.title == "Julius hat das Ende noch nicht bekommen")
        room.guestLink.isReachable = true
        await eventually("angekommen") { room.host.session.isEnded && room.guest.play.isDelivered }
        room.guestLink.isReachable = false
        await eventually("getrennt") { room.guest.play.isMissing }
        #expect(room.guest.play.contactNote == nil)
    }

    /// Ältere Fassungen überlesen, was sie nicht kennen, und umgekehrt. Sonst bräuchte es eine neue Version.
    @Test func olderBuildsStillUnderstandEachOther() async throws {
        #expect(NearbyInvitation.version == 1)
        let (link, other) = SimulatedNearbyLink.pair()
        let host = try Phone(GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: true, partnerName: nil)), name: "", link: link)
        other.open()
        for text in [#"{"hello":{"version":1,"name":"Anna"}}"#, #"{"kommt später":{"grund":1}}"#, #"{"ping":{}}"#] { other.send(Data(text.utf8)) }
        await eventually("verbunden") { host.play.isConnected }
        host.move("e2e4")
        other.send(Data(#"{"move":{"_0":\#(String(decoding: try JSONEncoder().encode(ChessMove(uci: "e7e5")!), as: UTF8.self)),"ply":1,"takebacks":0}}"#.utf8))
        await eventually("Zug") { host.moves == ["e2e4", "e7e5"] }
    }

    @Test func gameSurvivesARestartOfBothApps() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5 g1f3")
        try room.restart()
        await room.connected()
        await room.bothHave("e2e4 e7e5 g1f3")
        #expect(room.guest.move("b8c6"))
        await room.bothHave("e2e4 e7e5 g1f3 b8c6")
    }

    @Test func undeliveredMoveSurvivesARestart() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.guestLink.losesMessages = true
        room.guest.move("e7e5")
        try room.restart()
        #expect(room.guest.moves == ["e2e4", "e7e5"] && room.host.moves == ["e2e4"])
        await room.bothHave("e2e4 e7e5")
    }

    /// Der zurückgenommene Zug darf nicht wiederkommen, nur weil die Nachricht darüber verloren ging.
    @Test func takenBackMoveStaysGone() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guest.play.ask(for: .takeback)
        await eventually("Bitte") { room.host.play.offer == .takeback }
        room.hostLink.losesMessages = true
        room.host.play.answer(true)
        #expect(room.host.moves == ["e2e4"] && room.guest.moves == ["e2e4", "e7e5"])
        try room.restart()
        await room.bothHave("e2e4")
        try await Task.sleep(for: .milliseconds(30))
        #expect(room.host.moves == ["e2e4"])
    }

    // MARK: - Umzug

    private func places(_ room: Room) -> [NearbyGame.Place] { [room.host.play.place, room.guest.play.place] }

    /// Mal hier, mal dort, mal getrennt, von beiden Geräten aus und ohne dass jemand zustimmen muss.
    @Test(arguments: [true, false]) func gameMovesToOnePhoneAndBack(hostTakesIt: Bool) async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        let (taker, watcher) = hostTakesIt ? (room.host, room.guest) : (room.guest, room.host)
        taker.session.playHere()
        await eventually("umgezogen") { watcher.play.place == .there }
        #expect(taker.play.place == .here && taker.session.isTwoPlayer && taker.session.remote == nil && taker.session.phase == .playerToMove)
        #expect(taker.session.name(of: .white) == "Julius" && taker.session.name(of: .black) == "Anna")
        #expect(taker.play.contactTitle == "Zieht hier mit")
        let other = hostTakesIt ? "Annas" : "Julius’"
        #expect(taker.play.contactNote == ContactNote(title: "Ihr spielt jetzt beide hier", detail: "Auf \(other) Gerät kann man zusehen.", offer: .apart))
        let own = hostTakesIt ? "Julius’" : "Annas"
        #expect(watcher.play.contactNote == ContactNote(title: "Ihr spielt auf \(own) Gerät weiter", detail: "Zieht beide dort, hier siehst du jeden Zug.", offer: .apart))

        // Beide Seiten ziehen dort, der andere sieht zu.
        #expect(!watcher.move("g1f3"))
        #expect(taker.move("g1f3") && taker.move("b8c6"))
        await room.bothHave("e2e4 e7e5 g1f3 b8c6")
        #expect(taker.play.contactNote == nil && watcher.play.contactNote != nil)
        #expect(watcher.session.statusText == (hostTakesIt ? "Julius ist am Zug" : "Dort bist du am Zug") && watcher.session.exits.map(\.kind) == [.later])
        taker.session.takeBack()
        await room.bothHave("e2e4 e7e5 g1f3")

        // Der Zuschauer holt sie zurück.
        watcher.session.playApart()
        await eventually("wieder getrennt") { places(room) == [.apart, .apart] }
        #expect(room.host.session.phase == .opponentThinking && room.guest.session.phase == .playerToMove)
        #expect(room.guest.move("d7d6"))
        await room.bothHave("e2e4 e7e5 g1f3 d7d6")
        #expect(room.host.saved?.nearby?.place == .apart && room.guest.saved?.nearby?.place == .apart)
        taker.session.playHere()
        await eventually("umgezogen") { watcher.play.place == .there }
        taker.session.playApart()
        await eventually("wieder getrennt") { places(room) == [.apart, .apart] }
        #expect(room.host.move("d2d4"))
        await room.bothHave("e2e4 e7e5 g1f3 d7d6 d2d4")
    }

    /// Das andere Gerät ist nicht da, erfährt es aber, sobald es wieder da ist, auch nach einem Neustart.
    @Test(arguments: [true, false]) func absentPhoneCatchesUp(hostTakesIt: Bool) async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.host.play.isConnected && !room.guest.play.isConnected }
        let taker = hostTakesIt ? room.host : room.guest
        taker.session.playHere()
        #expect(taker.play.contactNote?.detail == "\(hostTakesIt ? "Annas" : "Julius’") Gerät übernimmt den Stand, sobald es wieder da ist.")
        for move in ["g1f3", "b8c6", "f1c4"] { #expect(taker.move(move)) }
        try room.restart()
        await room.connected()
        await room.bothHave("e2e4 e7e5 g1f3 b8c6 f1c4")
        #expect(places(room) == (hostTakesIt ? [.here, .there] : [.there, .here]))
        #expect(room.host.play.conflict == nil && room.guest.play.conflict == nil)
    }

    /// Wer nur zuschaut, sitzt nicht fest, wenn das andere Gerät ausfällt.
    @Test func watcherTakesOver() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.host.session.playHere()
        await eventually("umgezogen") { room.guest.play.place == .there }
        room.host.move("g1f3")
        await room.bothHave("e2e4 e7e5 g1f3")
        room.host.session.pause()
        await eventually("weg") { !room.guest.play.isConnected }
        #expect(room.guest.play.contactNote == ContactNote(title: "Ihr spielt auf Julius’ Gerät weiter", detail: "Hier steht der letzte bekannte Stand.", offer: .together))
        room.guest.session.playHere()
        #expect(room.guest.move("b8c6") && room.guest.move("f1c4"))
        room.host.session.start()
        await room.bothHave("e2e4 e7e5 g1f3 b8c6 f1c4")
        #expect(places(room) == [.there, .here])
    }

    /// Ohne den anderen lässt sie sich noch nicht aufteilen. Es geschieht von selbst, sobald er da ist.
    @Test func splittingWaitsForTheOther() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guest.session.playHere()
        await eventually("umgezogen") { room.host.play.place == .there }
        room.host.session.pause()
        await eventually("weg") { !room.guest.play.isConnected }
        room.guest.session.playApart()
        #expect(room.guest.play.isGathering && room.guest.play.place == .here)
        room.guest.play.stopGathering()
        #expect(!room.guest.play.isGathering)
        room.guest.session.playApart()
        room.guest.move("g1f3")
        room.host.session.start()
        await eventually("getrennt") { places(room) == [.apart, .apart] }
        await room.bothHave("e2e4 e7e5 g1f3")
        #expect(!room.guest.play.isGathering && room.guest.session.phase == .playerToMove && room.host.session.phase == .opponentThinking)
    }

    /// Weiß das andere Gerät nicht, dass sein letzter Zug ankam, gleichen beide erst ab. Der Wunsch bleibt dabei bestehen.
    @Test(arguments: [true, false]) func splittingSurvivesTheMerge(hostGathers: Bool) async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.hostLink.losesMessages = true
        room.guest.move("e7e5")
        await eventually("angekommen") { room.host.moves.count == 2 }
        room.guest.session.pause()
        await eventually("weg") { !room.host.play.isConnected }
        room.host.session.playHere()
        if hostGathers { room.host.session.playApart() } else { room.guest.session.playHere(); room.guest.session.playApart() }
        room.guest.session.start()
        await eventually("getrennt") { places(room) == [.apart, .apart] && room.host.play.isConnected }
        #expect(!room.host.play.isGathering && !room.guest.play.isGathering)
        await room.bothHave("e2e4 e7e5")
        #expect(room.host.move("g1f3"))
        await room.bothHave("e2e4 e7e5 g1f3")
    }

    /// Der eigene Zug, der noch unterwegs war, geht beim Umzug nicht verloren.
    @Test func moveOnItsWaySurvivesTheMove() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.host.play.isConnected && !room.guest.play.isConnected }
        room.guest.move("e7e5")
        room.host.session.playHere()
        room.hostLink.isReachable = true
        await room.bothHave("e2e4 e7e5")
        #expect(places(room) == [.here, .there])
        // Ebenso, wenn ihn der mitnimmt, der ihn gemacht hat.
        let other = try await Room()
        await other.play("e2e4")
        other.guestLink.losesMessages = true
        other.guest.move("e7e5")
        other.guestLink.losesMessages = false
        other.guest.session.playHere()
        await other.bothHave("e2e4 e7e5")
    }

    /// Beide drücken gleichzeitig. Dann gilt das einladende Gerät.
    @Test func simultaneousMovesAgree() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.host.session.playHere()
        room.guest.session.playHere()
        await eventually("einig") { places(room) == [.here, .there] }
        #expect(room.host.move("g1f3"))
        await room.bothHave("e2e4 e7e5 g1f3")
    }

    private func separate(_ room: Room, host: [String], guest: [String]) async {
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.host.play.isConnected && !room.guest.play.isConnected }
        room.host.session.playHere()
        room.guest.session.playHere()
        for move in host { #expect(room.host.move(move)) }
        for move in guest { #expect(room.guest.move(move)) }
        room.hostLink.isReachable = true
        await room.connected()
    }

    /// Haben beide für sich weitergespielt, wird einmal gefragt, und keiner der Stände geht verloren.
    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)]) func twoVersionsAskOnce(hostChooses: Bool, own: Bool) async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        var discarded: [[String]] = []
        for phone in [room.host, room.guest] { phone.play.onDiscard = { discarded.append($0.uciMoves) } }
        await separate(room, host: ["g1f3", "b8c6"], guest: ["d2d4"])
        await eventually("Frage") { room.host.play.conflict != nil && room.guest.play.conflict != nil }
        #expect(room.host.play.conflict?.own.uciMoves == ["e2e4", "e7e5", "g1f3", "b8c6"] && room.host.play.conflict?.other.uciMoves == ["e2e4", "e7e5", "d2d4"])
        (hostChooses ? room.host : room.guest).play.choose(own: own)
        let (kept, lost) = hostChooses == own ? ("e2e4 e7e5 g1f3 b8c6", "e2e4 e7e5 d2d4") : ("e2e4 e7e5 d2d4", "e2e4 e7e5 g1f3 b8c6")
        await room.bothHave(kept)
        await eventually("einig") { places(room) == [.apart, .apart] && discarded.count == 2 }
        #expect(discarded.allSatisfy { $0.joined(separator: " ") == lost })
        #expect(room.host.play.conflict == nil && room.guest.play.conflict == nil)
        let next = room.host.session.game.sideToMove == .white ? room.host : room.guest
        #expect(next.move(next === room.host ? "f1c4" : "e5d4"))
        await eventually("weiter") { room.host.moves == room.guest.moves && room.host.moves.count == kept.split(separator: " ").count + 1 }
    }

    @Test func otherVersionStaysAsItsOwnGame() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        await separate(room, host: ["g1f3"], guest: ["d2d4"])
        await eventually("Frage") { room.guest.play.conflict != nil }
        let conflict = try #require(room.guest.play.conflict), record = try #require(room.guest.saved)
        let kept = GameRecord(discarded: conflict.own, of: record, ownName: "Anna")
        #expect(kept.id != record.id && kept.nearby == nil && kept.isTwoPlayer && kept.isInterrupted && kept.lastPlayedAt < record.lastPlayedAt)
        #expect(kept.moves.map(\.uci) == ["e2e4", "e7e5", "d2d4"] && kept.name(of: .white) == "Julius" && kept.name(of: .black) == "Anna")
    }

    /// Auch wenn ein Stand den anderen nur fortsetzt, entscheiden die beiden.
    @Test(arguments: [true, false]) func continuationIsAskedToo(restarts: Bool) async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.host.play.isConnected && !room.guest.play.isConnected }
        room.host.session.playHere()
        room.guest.session.playHere()
        #expect(room.host.move("g1f3") && room.guest.move("g1f3") && room.guest.move("b8c6"))
        if restarts { try room.restart() } else { room.hostLink.isReachable = true }
        await room.connected()
        await eventually("Frage") { room.host.play.conflict != nil && room.guest.play.conflict != nil }
        room.host.play.choose(own: true)
        await room.bothHave("e2e4 e7e5 g1f3")
        await eventually("einig") { places(room) == [.apart, .apart] }
    }

    /// Auch ein Zug, der noch unterwegs war, zählt als weitergespielt, wenn am anderen Gerät ebenfalls gezogen wurde.
    @Test func moveOnItsWayAgainstMovesElsewhereIsAsked() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.host.play.isConnected && !room.guest.play.isConnected }
        #expect(room.host.move("g1f3"))
        room.guest.session.playHere()
        #expect(room.guest.move("g1f3") && room.guest.move("b8c6"))
        room.hostLink.isReachable = true
        await room.connected()
        await eventually("Frage") { room.host.play.conflict != nil && room.guest.play.conflict != nil }
    }

    /// Nur an einem Gerät ging es weiter, auch mit Zurücknehmen: Dessen Stand gilt ohne Frage.
    @Test(arguments: [true, false]) func takingBackOnOnePhoneIsNotAsked(restarts: Bool) async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.hostLink.isReachable = false
        await eventually("getrennt") { !room.host.play.isConnected && !room.guest.play.isConnected }
        room.guest.session.playHere()
        room.guest.session.takeBack()
        #expect(room.guest.moves == ["e2e4"] && room.guest.move("c7c5"))
        if restarts { try room.restart() } else { room.hostLink.isReachable = true }
        await room.connected()
        await room.bothHave("e2e4 c7c5")
        #expect(places(room) == [.there, .here] && room.host.play.conflict == nil && room.guest.play.conflict == nil)
    }

    /// Ging nur die Bestätigung verloren, hat das andere Gerät trotzdem nicht weitergespielt.
    @Test func lostConfirmationIsNotPlayingOn() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guestLink.losesMessages = true
        #expect(room.host.move("g1f3"))
        await eventually("angekommen") { room.guest.moves.count == 3 }
        room.host.session.pause()
        await eventually("weg") { !room.guest.play.isConnected }
        room.guestLink.losesMessages = false
        room.guest.session.playHere()
        #expect(room.guest.move("b8c6") && room.guest.move("f1c4"))
        room.host.session.start()
        await room.bothHave("e2e4 e7e5 g1f3 b8c6 f1c4")
        #expect(room.host.play.conflict == nil && room.guest.play.conflict == nil)
    }

    /// Ebenso, wenn der eigene Zug ankam und nur niemand mehr Bescheid gab.
    @Test func arrivedMoveIsNotPlayingOn() async throws {
        let room = try await Room()
        await room.play("e2e4")
        room.hostLink.losesMessages = true
        #expect(room.guest.move("e7e5"))
        await eventually("angekommen") { room.host.moves.count == 2 }
        room.guest.session.pause()
        await eventually("weg") { !room.host.play.isConnected }
        room.host.session.playHere()
        #expect(room.host.move("g1f3") && room.host.move("b8c6"))
        room.guest.session.start()
        await room.bothHave("e2e4 e7e5 g1f3 b8c6")
        #expect(places(room) == [.here, .there] && room.host.play.conflict == nil && room.guest.play.conflict == nil)
    }

    /// Hat nur einer oder keiner weitergespielt, gibt es nichts zu fragen: Es geht dort weiter, wo gespielt wurde.
    @Test func onlyOnePlayedOn() async throws {
        for (host, guest, places) in [(["g1f3"], [], [.here, .there]), ([], ["g1f3"], [.there, .here]), (["g1f3"], ["g1f3"], [.here, .there]), ([], [], [.here, .there])]
            as [([String], [String], [NearbyGame.Place])] {
            let room = try await Room()
            await room.play("e2e4 e7e5")
            await separate(room, host: host, guest: guest)
            await room.bothHave((["e2e4", "e7e5"] + (host.count > guest.count ? host : guest)).joined(separator: " "))
            await eventually("einig") { self.places(room) == places }
            #expect(room.host.play.conflict == nil && room.guest.play.conflict == nil)
        }
    }

    @Test func endOnOnePhoneReachesTheOther() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guest.session.playHere()
        await eventually("umgezogen") { room.host.play.place == .there }
        room.guest.session.agreeDraw()
        await eventually("zu Ende") { room.host.session.phase == .over(.draw(.agreement)) }
        #expect(room.host.saved?.outcome == .draw(.agreement) && room.host.play.contactNote == nil)
    }

    /// Eine Partie, die an einem Gerät begann, auch ab einer Stellung vom Brett.
    @Test func gameBegunOnOnePhoneIsShared() async throws {
        let fen = "4k3/8/8/8/8/8/4P3/4K3 w - - 0 1"
        let record = GameRecord(opponent: nil, playerSide: .white, names: PlayerNames(white: "Julius", black: "Anna"), startFEN: fen, moves: [ChessMove(uci: "e2e4")!])
        var (hostLink, guestLink) = SimulatedNearbyLink.pair()
        var saved = record
        let host = try GameSession(record: record, opponent: NoEngine(), onChange: { saved = $0.record })
        host.start()
        func share(as side: Side) {
            (hostLink, guestLink) = SimulatedNearbyLink.pair()
            host.share(as: side) { try? NearbyPlay($0.nearby!, startFEN: $0.startFEN, moves: $0.moves, ownName: $0.names?[side], link: hostLink) }
        }
        // Solange niemand dazukam, lässt es sich ändern und abbrechen.
        share(as: .white)
        let first = saved.nearby?.invitation
        #expect(host.isInviting && host.nearby?.isGathering == true && host.isTwoPlayer && first?.hostSide == .white)
        share(as: .black)
        #expect(saved.nearby?.invitation != first && saved.nearby?.invitation.hostSide == .black)
        host.stopGathering()
        #expect(host.nearby == nil && !host.isInviting && saved.nearby == nil && saved.canBeShared && saved.playerSide == .white)
        #expect(host.play(ChessMove(uci: "e8d8")!) && host.play(ChessMove(uci: "e1e2")!))
        share(as: .black)

        let joining = try NearbyPlay(NearbyGame(invitation: #require(saved.nearby).invitation, isHost: false, partnerName: nil), isJoining: true, ownName: "Julius", link: guestLink)
        var guest: GameRecord?
        joining.onPartner = { guest = GameRecord(nearby: joining.nearbyGame, startFEN: joining.startFEN) }
        joining.connect()
        await eventually("dabei") { guest != nil && !host.isInviting }
        #expect(host.playerSide == .black && !host.isTwoPlayer && host.name(of: .white) == "Julius" && host.name(of: .black) == "Du")
        #expect(guest?.startFEN == fen)
        #expect(guest?.playerSide == .white)
        #expect(guest?.nearby?.partnerName == "Anna")
        #expect(guest?.mode == .nearby)
        let session = try GameSession(record: try #require(guest), opponent: NoEngine(), remote: joining)
        session.start()
        #expect(session.game.uciMoves == ["e2e4", "e8d8", "e1e2"] && session.phase == .opponentThinking && host.phase == .playerToMove)
        host.play(ChessMove(uci: "d8d7")!)
        await eventually("Zug") { session.game.uciMoves.last == "d8d7" }

        var timed = GameRecord(opponent: nil, playerSide: .white, timeControl: TimeControl(minutes: 5))
        #expect(!timed.canBeShared)
        timed.share(as: .black)
        #expect(timed.nearby == nil)
    }

    /// Hat das Gerät, das einst einlud, die Partie nicht mehr, führt es sie nach dem Scannen trotzdem wieder.
    @Test func hostReturnsWithNothing() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guest.session.playHere()
        await eventually("umgezogen") { room.host.play.place == .there }
        room.guest.move("g1f3")
        room.host.session.pause()
        await eventually("weg") { !room.guest.play.isConnected }
        room.guest.session.playApart()
        let code = room.guest.play.code
        #expect(NearbyInvitation.seeksHost(code) && !NearbyInvitation.seeksHost(room.host.play.code))
        #expect(room.guest.play.gatheringTitle == "Hol Julius wieder dazu" && room.guest.play.gatheringNote.hasPrefix("Julius’ Gerät wird über WLAN gesucht."))
        let empty = try NearbyPlay(NearbyGame(invitation: NearbyInvitation(url: code), isHost: true, partnerName: nil), isJoining: true, ownName: "Mika", link: room.hostLink)
        var moves: [String]?
        empty.onSnapshot = { moves = $0.moves.map(\.uci) }
        empty.connect()
        await eventually("dabei") { empty.place == .apart && !room.guest.play.isGathering && moves?.count == 3 }
        #expect(room.guest.moves == ["e2e4", "e7e5", "g1f3"] && room.guest.play.conflict == nil)
    }

    // MARK: - Leicht wieder hinein

    /// Der eine hat die Partie offen, der andere nur die App.
    @Test func openAppHearsTheOther() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guest.session.pause()
        await eventually("weg") { room.host.play.contact == .away }
        // In der App hat jeder von beiden seine eigene Verbindung.
        let game = room.guestLink.onEvent
        let lookout = NearbyLookout(try #require(room.guest.saved), link: room.guestLink, heartbeat: .seconds(60))
        lookout.open()
        await eventually("Ruf") { lookout.call != nil }
        #expect(lookout.call == .init(name: "Julius", title: "Julius möchte weiterspielen", detail: "Zug 2, dein Gegner ist dran"))
        #expect(room.host.play.contact == .away && !room.host.play.isConnected)
        room.host.move("g1f3")
        await eventually("neuer Stand") { lookout.call?.detail == "Zug 2, du bist dran" }

        // Weggewischt bleibt weggewischt, bis er ging und wiederkam.
        lookout.markAnnounced()
        #expect(lookout.call == nil)
        room.host.session.playHere()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(lookout.call == nil)
        room.host.session.pause()
        try? await Task.sleep(for: .milliseconds(50))
        room.host.session.start()
        await eventually("wieder da") { lookout.call?.detail == "Zug 2, du bist dran" }
        room.host.session.playApart()
        await eventually("möchte zurück") { lookout.call?.detail == "Wieder jeder am eigenen Gerät" }

        lookout.close()
        #expect(lookout.call == nil)
        room.guestLink.onEvent = game
        room.guest.session.start()
        await eventually("getrennt") { room.guest.play.place == .apart && room.host.play.place == .apart && room.host.play.isConnected }
        #expect(room.guest.moves == ["e2e4", "e7e5", "g1f3"])
    }

    /// Wer zusieht oder am Ende ist, möchte nicht weiterspielen. Wer die App öffnet, ist da, aber nicht in der Partie.
    @Test func lookoutStaysQuiet() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.guest.session.playHere()
        await eventually("umgezogen") { room.host.play.place == .there }
        room.guest.session.pause()
        await eventually("weg") { room.host.play.contact == .away }
        room.host.session.pause()
        room.host.session.start()
        #expect(room.host.play.contact == .searching)
        let lookout = NearbyLookout(try #require(room.guest.saved), link: room.guestLink, heartbeat: .seconds(60))
        lookout.open()
        await eventually("nur die App offen") {
            lookout.beat()
            return room.host.play.contact == .away
        }
        #expect(lookout.call == nil)
        room.host.session.playApart()
        await eventually("möchte zurück") { lookout.call != nil }
        room.host.play.stopGathering()
        room.host.session.playHere()
        room.host.session.agreeDraw()
        await eventually("zu Ende") { lookout.call == nil }
        lookout.close()
    }

    @Test func onlyTheLatestOpenGameIsAwaited() {
        func game(_ hoursAgo: Double, isOver: Bool = false, isNearby: Bool = true) -> GameRecord {
            var record = isNearby ? GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: true, partnerName: "Anna")) : GameRecord(opponent: nil, playerSide: .white)
            record.moves = [ChessMove(uci: "e2e4")!]
            record.lastMoveAt = Date.now.addingTimeInterval(-hoursAgo * 3600)
            if isOver { record.outcome = .draw(.agreement) }
            return record
        }
        let latest = game(3)
        #expect([game(1, isNearby: false), game(2, isOver: true), latest, game(4)].awaited()?.id == latest.id)
        #expect([game(30)].awaited() == nil)
    }

    /// Übergibt man sie dort an den Computer, ist es nicht mehr die gemeinsame Partie.
    @Test func handoverEndsTheConnection() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        room.host.session.playHere()
        await eventually("umgezogen") { room.guest.play.place == .there }
        room.host.session.letComputerTakeOver(.black, as: .maia(.small, elo: 1500))
        #expect(room.host.session.nearby == nil && room.host.saved?.nearby == nil)
        await eventually("weg") { !room.guest.play.isConnected }
        room.guest.session.playHere()
        #expect(room.guest.move("g1f3"))
    }

    @Test func helpAtOnePhone() async throws {
        let room = try await Room(limit: 2)
        await room.play("e2e4 e7e5")
        #expect(!room.host.session.hasCoach)
        room.host.session.playHere()
        await eventually("umgezogen") { room.guest.play.place == .there }
        // An einem Gerät schauen beide auf denselben Tipp, wie in jeder Partie zu zweit.
        #expect(room.host.session.hasCoach && !room.guest.session.hasCoach)
        room.host.session.playApart()
        #expect(!room.host.session.hasCoach)
    }

    /// Eine ältere Fassung zöge an ihrem Gerät einfach weiter.
    @Test func olderBuildCannotFollow() async throws {
        let (link, other) = SimulatedNearbyLink.pair()
        let host = try Phone(GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: true, partnerName: nil)), name: "", link: link)
        other.open()
        other.send(Data(#"{"hello":{"version":1}}"#.utf8))
        await eventually("verbunden") { host.play.isConnected }
        host.move("e2e4")
        host.session.playHere()
        #expect(host.play.place == .here && host.play.problem == .differentVersion && !host.play.isConnected && host.move("e7e5"))
    }

    /// Partien aus Fassungen ohne Umzug lassen sich weiter öffnen.
    @Test func earlierGamesAreStillReadable() throws {
        let game = NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: true, partnerName: "Anna")
        let data = try JSONEncoder().encode(game)
        #expect(try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys.sorted() == ["invitation", "isHost", "partnerName", "takebacks"])
        #expect(try JSONDecoder().decode(NearbyGame.self, from: data).place == .apart)
    }

    /// Doppelte, überholte und regelwidrige Nachrichten ändern nichts.
    @Test func hostIgnoresWhatDoesNotFit() async throws {
        let (link, other) = SimulatedNearbyLink.pair()
        let invitation = NearbyInvitation(hostSide: .white)
        let host = try Phone(GameRecord(nearby: NearbyGame(invitation: invitation, isHost: true, partnerName: nil)), name: "", link: link)
        other.open()
        func push(_ message: NearbyMessage) throws { other.send(try JSONEncoder().encode(message)) }
        try push(.move(ChessMove(uci: "e2e4")!, ply: 0, takebacks: 0))
        try push(.hello(version: NearbyInvitation.version, name: "  Ein sehr langer Name, der nirgends hinpasst "))
        await eventually("verbunden") { host.play.isConnected }
        #expect(host.play.partnerName == "Ein sehr langer Name")
        // Weiß gehört dem anderen.
        try push(.move(ChessMove(uci: "e2e4")!, ply: 0, takebacks: 0))
        host.move("d2d4")
        for ply in [1, 1, 0, 2] { try push(.move(ChessMove(uci: "d7d5")!, ply: ply, takebacks: 0)) }
        try push(.move(ChessMove(uci: "d7d5")!, ply: 1, takebacks: 3))
        try push(.answer(.draw, isAccepted: true))
        try push(.answer(.rematch, isAccepted: true))
        other.send(Data("{}".utf8))
        await eventually("Antwort") { host.moves.count == 2 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(host.moves == ["d2d4", "d7d5"] && !host.session.isEnded && host.next == nil)
    }

    @Test func otherVersionIsNamedInsteadOfPlayed() async throws {
        let (link, other) = SimulatedNearbyLink.pair()
        let host = try Phone(GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: true, partnerName: nil)), name: "", link: link)
        other.open()
        other.send(try JSONEncoder().encode(NearbyMessage.hello(version: 99, name: nil)))
        await eventually("erkannt") { host.play.problem == .differentVersion }
        #expect(!host.play.isConnected)
    }

    // MARK: - Bluetooth-Schachbrett

    @Test func boardOfOnePhonePlaysAgainstTheOther() async throws {
        let board = SimulatedBoard(), hub = BoardHub(connection: board)
        hub.connect()
        await eventually("Brett") { hub.state.isConnected && hub.placement != nil }
        let room = try await Room(guestBoard: hub)
        await room.play("e2e4")
        await eventually("Zug leuchtet") { hub.litSquares == [Square("e2")!, Square("e4")!] }
        board.move(from: Square("e2")!, to: Square("e4")!)
        await eventually("nachgezogen") { hub.status == .inSync && hub.litSquares.isEmpty }
        board.move(from: Square("e7")!, to: Square("e5")!)
        await eventually("vom Brett") { room.host.moves == ["e2e4", "e7e5"] }
        // Zurückstellen nimmt nichts zurück, der andere müsste zustimmen.
        board.move(from: Square("e5")!, to: Square("e7")!)
        try await Task.sleep(for: .seconds(1))
        #expect(room.host.moves == ["e2e4", "e7e5"])
    }

    // MARK: - Einladung

    @Test func invitationSurvivesTheCode() throws {
        for _ in 0..<50 {
            let invitation = NearbyInvitation(hostSide: .black)
            #expect(try NearbyInvitation(url: invitation.url) == invitation)
            #expect(invitation.url.absoluteString.count < 180)
        }
    }

    /// Eine Fassung, die Hilfe noch nicht kennt, soll das sagen, statt ohne sie zu spielen. Ohne Hilfe versteht sie den Code weiter.
    @Test func helpTravelsWithTheCode() throws {
        #expect(NearbyInvitation(hostSide: .white).url.absoluteString.contains("v=1&"))
        for help in CoachAudience.allCases where help != .nobody {
            #expect(try NearbyInvitation(url: NearbyInvitation(hostSide: .white, help: help).url).helpLimit == nil)
            let invitation = NearbyInvitation(hostSide: .white, help: help, helpLimit: 10), text = invitation.url.absoluteString
            #expect(try NearbyInvitation(url: invitation.url) == invitation)
            #expect(text.contains("v=2&") && text.count < 180)
            #expect(throws: NearbyInvitation.Problem.notAnInvitation) { try NearbyInvitation(url: URL(string: text.replacing("h=\(help.rawValue)", with: "h=x"))!) }
            #expect(throws: NearbyInvitation.Problem.notAnInvitation) { try NearbyInvitation(url: URL(string: text.replacing("m=10", with: "m=0"))!) }
        }
    }

    /// Partien aus Fassungen, die Hilfe noch nicht kannten, gehen ohne sie weiter.
    @Test func earlierGamesGoOnWithoutHelp() throws {
        let invitation = NearbyInvitation(hostSide: .white), data = try JSONEncoder().encode(invitation)
        #expect(try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys.sorted() == ["hostSide", "id", "key"])
        #expect(try JSONDecoder().decode(NearbyInvitation.self, from: data).help == .nobody)
    }

    /// Auf dem einen Gerät die App aus TestFlight, auf dem anderen eine selbst gebaute mit eigener Kennung.
    @Test func codesOfOtherBuildsAreUnderstood() throws {
        let invitation = NearbyInvitation(hostSide: .white)
        #expect(invitation.url.scheme == AppLink.scheme)
        let other = invitation.url.absoluteString.replacing(AppLink.scheme + "://", with: "io.github.juwues.chess://")
        #expect(try NearbyInvitation(url: URL(string: other)!) == invitation)
    }

    @Test func foreignCodesAreRecognized() throws {
        let good = NearbyInvitation(hostSide: .white).url.absoluteString
        for text in ["https://lichess.org", "io.github.juwues.chessnutcompanion://lichess?code=1", "io.github.juwues.chessnutcompanion://partie",
                     good.replacing("k=", with: "k=x"), good.replacing("f=white", with: "f=rot")] {
            #expect(throws: NearbyInvitation.Problem.notAnInvitation) { try NearbyInvitation(url: URL(string: text)!) }
        }
        #expect(throws: NearbyInvitation.Problem.differentVersion) { try NearbyInvitation(url: URL(string: good.replacing("v=1", with: "v=3"))!) }
    }

    @Test func recordRemembersThePartnerButNoKeyLeavesTheDevice() throws {
        var record = GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white), isHost: false, partnerName: "Julius"))
        #expect(record.playerSide == .black && record.isInterrupted && [record].unplayed == [record])
        record.moves = [ChessMove(uci: "e2e4")!]
        #expect([record].unplayed.isEmpty)
        #expect(try JSONDecoder().decode(GameRecord.self, from: JSONEncoder().encode(record)) == record)
        let pgn = try record.pgn(playerName: "anna_b")
        #expect(pgn.contains("[White \"Julius\"]") && pgn.contains("[Black \"anna_b\"]"))
        #expect(!pgn.contains(record.nearby!.invitation.serviceName))
    }
}
