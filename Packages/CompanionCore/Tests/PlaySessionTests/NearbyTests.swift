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
        play = try NearbyPlay(record.nearby!, moves: record.moves, ownName: name, link: link, heartbeat: heartbeat, patience: patience)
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
        #expect(room.host.play.contactNote == ContactNote(title: "Anna hat die Partie gerade nicht offen", detail: "Es geht weiter, sobald Anna zurück ist."))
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
        #expect(room.host.play.contactNote == ContactNote(title: "Verbindung zu Anna verloren", detail: "\(reason) Deinen nächsten Zug kannst du schon machen."))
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
        #expect(room.host.play.contactNote == ContactNote(title: "Dein Zug ist unterwegs", detail: "Die Verbindung zu Anna ist gerade langsam. Du musst nichts tun.", offersOneDevice: false))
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
            detail: "Öffnet die Partie auf beiden Geräten. Ist WLAN überall an? Dein Zug ist gespeichert und kommt dann an."))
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

    @Test func lonelyPlayerCanGoOnAlone() async throws {
        let room = try await Room()
        await room.play("e2e4 e7e5")
        var record = try #require(room.guest.saved)
        record.playOnOneDevice(ownName: "Anna")
        #expect(record.isTwoPlayer && record.isInterrupted && record.playerSide == .black)
        #expect(record.name(of: .white) == "Julius" && record.name(of: .black) == "Anna")
        // Was vereinbart war, gilt auch an einem Gerät.
        var limited = GameRecord(nearby: NearbyGame(invitation: NearbyInvitation(hostSide: .white, help: .both, helpLimit: 2), isHost: true, partnerName: nil))
        limited.playOnOneDevice(ownName: "")
        #expect(limited.helpLimit == 2)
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
