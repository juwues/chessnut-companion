import ChessDomain
import EngineKit
import PlaySession
import Testing

@Suite struct ResultTextTests {
    private func text(_ outcome: GameOutcome?, plies: Int, opponent: OpponentConfig? = .maia(.small, elo: 1200), names: PlayerNames? = nil) throws -> String? {
        let shuffle = try ["g1f3", "g8f6", "f3g1", "f6g8"].map { try #require(ChessMove(uci: $0)) }
        return GameRecord(opponent: opponent, playerSide: .white, names: names, moves: (0..<plies).map { shuffle[$0 % 4] }, outcome: outcome).resultText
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

    @Test func staysEmptyWhileOpen() throws { #expect(try text(nil, plies: 4) == nil) }
}
