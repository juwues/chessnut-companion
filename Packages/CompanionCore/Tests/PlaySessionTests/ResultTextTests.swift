import ChessDomain
import Foundation
import EngineKit
import PlaySession
import Testing

@Suite struct ResultTextTests {
    private func text(_ outcome: GameOutcome?, plies: Int, opponent: OpponentConfig? = .maia(.small, elo: 1200), names: PlayerNames? = nil) throws -> String? {
        try record(outcome, plies: plies, opponent: opponent, names: names).resultText
    }

    private func record(_ outcome: GameOutcome?, plies: Int = 4, opponent: OpponentConfig? = .maia(.small, elo: 1200), names: PlayerNames? = nil) throws -> GameRecord {
        let shuffle = try ["g1f3", "g8f6", "f3g1", "f6g8"].map { try #require(ChessMove(uci: $0)) }
        return GameRecord(opponent: opponent, playerSide: .white, names: names, moves: (0..<plies).map { shuffle[$0 % 4] }, outcome: outcome)
    }

    @Test func tellsWhoGaveUp() throws {
        #expect(try text(.win(.black, .resignation), plies: 2) == "Du hast nach einem Zug aufgegeben")
        #expect(try text(.win(.white, .resignation), plies: 23) == "Dein Gegner hat nach zwölf Zügen aufgegeben")
        #expect(try text(.win(.black, .resignation), plies: 26) == "Du hast nach 13 Zügen aufgegeben")
        #expect(try text(.win(.black, .resignation), plies: 0) == "Du hast vor dem ersten Zug aufgegeben")
    }

    @Test func tellsWhoWon() throws {
        #expect(try text(.win(.white, .checkmate), plies: 7) == "Du hast in vier Zügen mattgesetzt")
        #expect(try text(.win(.black, .checkmate), plies: 4) == "Dein Gegner hat dich in zwei Zügen mattgesetzt")
        #expect(try text(.win(.black, .timeout), plies: 3) == "Deine Zeit ist nach zwei Zügen abgelaufen")
        #expect(try text(.win(.white, .timeout), plies: 3) == "Die Zeit deines Gegners ist nach zwei Zügen abgelaufen")
        #expect(try text(.draw(.stalemate), plies: 80) == "Patt nach 40 Zügen")
    }

    /// Zu zweit ist „Du“ nicht eindeutig, dort stehen Farben oder Namen.
    @Test func namesBothForTwo() throws {
        #expect(try text(.win(.white, .resignation), plies: 4, opponent: nil) == "Schwarz hat nach zwei Zügen aufgegeben")
        let names = PlayerNames(white: "Anna", black: "Ben")
        #expect(try text(.win(.white, .checkmate), plies: 7, opponent: nil, names: names) == "Anna hat in vier Zügen mattgesetzt")
        #expect(try text(.win(.white, .timeout), plies: 4, opponent: nil, names: names) == "Die Zeit von Ben ist nach zwei Zügen abgelaufen")
    }

    /// Steht das Ergebnis schon darüber, sagt diese Zeile nur noch, wie und wann. Wer aufgegeben hat, bleibt dabei, sonst liest es sich nach einem Sieg falsch.
    @Test func endingDoesNotRepeatTheResult() throws {
        #expect(try record(.win(.black, .checkmate)).endingText == "Matt nach zwei Zügen")
        #expect(try record(.win(.white, .checkmate), plies: 33).endingText == "Matt nach 17 Zügen")
        #expect(try record(.win(.black, .timeout)).endingText == "Zeit nach zwei Zügen abgelaufen")
        #expect(try record(.win(.black, .resignation), plies: 26).endingText == "Nach 13 Zügen aufgegeben")
        #expect(try record(.win(.black, .resignation), plies: 0).endingText == "Vor dem ersten Zug aufgegeben")
        #expect(try record(.win(.white, .resignation)).endingText == "Dein Gegner hat nach zwei Zügen aufgegeben")
        #expect(try record(.win(.white, .resignation), opponent: nil).endingText == "Schwarz hat nach zwei Zügen aufgegeben")
        #expect(try record(.draw(.stalemate), plies: 80).endingText == "Patt nach 40 Zügen")
        #expect(try record(.draw(.agreement)).endingText == "Nach zwei Zügen vereinbart")
        #expect(try record(nil).endingText == nil)
    }

    @Test func staysEmptyWhileOpen() throws { #expect(try text(nil, plies: 4) == nil) }

    @Test func titleNamesResultAndOpponent() throws {
        #expect(try record(.win(.white, .checkmate)).resultTitle == "Gewonnen gegen den Computer")
        #expect(try record(.win(.black, .checkmate)).resultTitle == "Verloren gegen den Computer")
        #expect(try record(.draw(.stalemate)).resultTitle == "Remis gegen den Computer")
    }

    /// Groß steht nur das Ergebnis, der Gegner darunter. Zusammen ergeben sie den ganzen Titel.
    @Test func titleSplitsIntoResultAndPairing() throws {
        let computer = try record(.win(.black, .checkmate))
        #expect(computer.resultHeadline == "Verloren" && computer.pairingText == "gegen den Computer")
        let two = try record(.win(.black, .checkmate), opponent: nil, names: PlayerNames(white: "Anna", black: "Ben"))
        #expect(two.resultHeadline == "Ben gewinnt" && two.pairingText == "gegen Anna")
        let unnamed = try record(.win(.black, .checkmate), opponent: nil)
        #expect(unnamed.resultHeadline == "Schwarz gewinnt" && unnamed.pairingText == nil)
        let open = try record(nil)
        #expect(open.resultHeadline == "Unterbrochene Partie" && open.pairingText == "gegen den Computer")
    }

    /// Der Name steht schon im Titel, der Satz darunter wiederholt ihn nicht.
    @Test func namesOnlineOpponentOnce() throws {
        let online = OnlineGame(id: "1", opponentName: "anna_b")
        let moves = try ["g1f3", "g8f6", "f3g1", "f6g8"].map { try #require(ChessMove(uci: $0)) }
        var record = GameRecord(online: online, playerSide: .white)
        record.moves = moves
        record.outcome = .win(.black, .checkmate)
        #expect(record.resultTitle == "Verloren gegen anna_b")
        #expect(record.resultText == "Dein Gegner hat dich in zwei Zügen mattgesetzt")
        record.outcome = .win(.white, .timeout)
        #expect(record.resultText == "Die Zeit deines Gegners ist nach zwei Zügen abgelaufen")
    }

    @Test func interruptedGameTellsWhereItStands() throws {
        #expect(try record(nil).resultTitle == "Unterbrochene Partie gegen den Computer")
        #expect(try record(nil).standText == "Zug 3, du bist dran")
        #expect(try record(nil, plies: 3).standText == "Zug 2, der Computer ist dran")
        #expect(try record(.draw(.stalemate)).standText == nil)
        #expect(try record(nil, opponent: nil).resultTitle == "Unterbrochene Partie")
        #expect(try record(nil, plies: 3, opponent: nil).standText == "Zug 2, Schwarz ist dran")
        let names = PlayerNames(white: "Anna", black: "Ben")
        #expect(try record(nil, opponent: nil, names: names).resultTitle == "Unterbrochene Partie zwischen Anna und Ben")
        #expect(try record(nil, opponent: nil, names: names).standText == "Zug 3, Anna ist dran")
    }

    /// Online ist eine Partie schon vor dem ersten Zug angefangen.
    @Test func interruptedOnlineGameNamesTheOpponent() throws {
        let record = GameRecord(online: OnlineGame(id: "1", opponentName: "anna_b"), playerSide: .black)
        #expect(record.resultTitle == "Unterbrochene Partie gegen anna_b")
        #expect(record.standText == "Zug 1, dein Gegner ist dran")
    }

    @Test func interruptedGameAtTwoPhonesNamesThePartner() throws {
        let invitation = NearbyInvitation(hostSide: .white)
        var record = GameRecord(nearby: NearbyGame(invitation: invitation, isHost: false, partnerName: "Anna"))
        record.moves = [try #require(ChessMove(uci: "e2e4")), try #require(ChessMove(uci: "e7e5"))]
        #expect(record.resultTitle == "Unterbrochene Partie gegen Anna")
        #expect(record.standText == "Zug 2, dein Gegner ist dran")
        record = GameRecord(nearby: NearbyGame(invitation: invitation, isHost: false, partnerName: nil))
        #expect(record.resultTitle == "Unterbrochene Partie gegen dein Gegenüber")
    }

    /// Zu zweit gilt der Titel für beide, egal, mit wem der Coach gerade spricht.
    @Test func titleForTwoIsNeutral() throws {
        #expect(try record(.win(.black, .resignation), opponent: nil).resultTitle == "Schwarz gewinnt")
        #expect(try record(.draw(.agreement), opponent: nil).resultTitle == "Remis")
        let names = PlayerNames(white: "Anna", black: "Ben")
        #expect(try record(.win(.black, .checkmate), opponent: nil, names: names).resultTitle == "Ben gewinnt gegen Anna")
        #expect(try record(.draw(.agreement), opponent: nil, names: names).resultTitle == "Remis zwischen Anna und Ben")
    }

    @Test func pageIsNamedAfterItsDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
        }
        let now = try date(2027, 1, 2, 0)
        func title(_ date: Date) -> String { GameRecord(startedAt: date, opponent: nil, playerSide: .white, outcome: .draw(.agreement)).pageTitle(now: now, calendar: calendar) }
        #expect(try title(date(2027, 1, 2, 23)) == "Partie von heute")
        // Der Kalendertag zählt, nicht wie viele Stunden es her ist.
        #expect(try title(date(2027, 1, 1, 23)) == "Partie von gestern")
        #expect(try title(date(2026, 12, 28)) == "Partie vom 28. Dez.")
        #expect(try title(date(2026, 5, 3)) == "Partie vom 3. Mai")
        #expect(try title(date(2025, 12, 28)) == "Partie vom 28.12.25")
        // Eine unterbrochene heißt nach dem letzten Zug.
        var interrupted = GameRecord(startedAt: try date(2026, 12, 20), opponent: nil, playerSide: .white, moves: ["e2e4"].compactMap(ChessMove.init(uci:)))
        interrupted.lastMoveAt = try date(2027, 1, 1)
        #expect(interrupted.pageTitle(now: now, calendar: calendar) == "Partie von gestern")
        #expect(interrupted.pageTitle(isShort: true, now: now, calendar: calendar) == "Gestern")
    }
}
