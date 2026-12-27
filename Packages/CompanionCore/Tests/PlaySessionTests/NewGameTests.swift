import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

private let maia = OpponentConfig.maia(.small, elo: 1500)
private let opening = ["e2e4", "e7e5"].compactMap { ChessMove(uci: $0) }

private func played(_ opponent: OpponentConfig?, _ side: Side, day: Double, moves: [ChessMove] = opening) -> GameRecord {
    GameRecord(startedAt: Date(timeIntervalSince1970: day * 86_400), opponent: opponent, playerSide: side, moves: moves)
}

@Suite struct AlternatingSideTests {
    @Test func startsWithWhite() {
        #expect([GameRecord]().nextSideAgainstComputer == .white)
    }

    @Test func followsTheLastGameAgainstTheComputer() {
        let games = [played(maia, .white, day: 1), played(maia, .black, day: 2)]
        #expect(games.nextSideAgainstComputer == .white)
        #expect(Array(games.prefix(1)).nextSideAgainstComputer == .black)
    }

    /// Zu zweit gespielte und leere Partien zählen nicht.
    @Test func ignoresOtherGames() {
        let games = [played(maia, .white, day: 1), played(nil, .black, day: 2), played(maia, .black, day: 3, moves: [])]
        #expect(games.nextSideAgainstComputer == .black)
    }

    /// Aus einer Auswertung heraus gab es keine Farbwahl.
    @Test func ignoresContinuedGames() throws {
        var continued = GameRecord(continuing: try ChessGame(moves: opening), as: .black, against: maia)
        continued.moves = [ChessMove(uci: "g1f3")!]
        #expect([played(maia, .white, day: 1), continued].nextSideAgainstComputer == .black)
        #expect([continued].nextSideAgainstComputer == .white)
    }
}

@Suite struct PlayerNamesTests {
    @Test func tidiesNames() {
        let names = PlayerNames(white: "  Anna ", black: " ")
        #expect(names?[.white] == "Anna")
        #expect(names?[.black] == nil)
        #expect(PlayerNames(white: " ", black: "\n") == nil)
        #expect(PlayerNames(white: String(repeating: "a", count: 50), black: "")?[.white]?.count == 20)
    }

    @Test func replacesTheColoursOnlyWhereGiven() {
        let record = GameRecord(opponent: nil, playerSide: .white, names: PlayerNames(white: "", black: "Ben"))
        #expect(record.name(of: .white) == "Weiß")
        #expect(record.name(of: .black) == "Ben")
    }

    @Test func movesAlongInARematch() {
        let names = PlayerNames(white: "Anna", black: "Ben")?.swapped
        #expect(names?[.white] == "Ben")
        #expect(names?[.black] == "Anna")
    }

    /// Spielt der Computer weiter, heißen die Seiten wie immer, danach wieder nach den Menschen.
    @Test func survivesAHandover() {
        var record = GameRecord(opponent: nil, playerSide: .white, names: PlayerNames(white: "Anna", black: "Ben"), moves: opening)
        record.letComputerTakeOver(.black, as: maia)
        #expect(record.name(of: .white) == "Du")
        #expect(record.name(of: .black) == "Gegner")
        record.letHumanTakeOver()
        #expect(record.name(of: .black) == "Ben")
    }

    @Test func areStoredAndExported() throws {
        let record = GameRecord(opponent: nil, playerSide: .white, names: PlayerNames(white: "Anna", black: "Ben"), moves: opening)
        let copy = try JSONDecoder().decode(GameRecord.self, from: JSONEncoder().encode(record))
        #expect(copy == record)
        // Die eigene Seite trägt den Namen des Lichess-Kontos, damit Lichess die Partie zuordnet.
        let pgn = try record.pgn(playerName: "springer64")
        #expect(pgn.contains(#"[White "springer64"]"#))
        #expect(pgn.contains(#"[Black "Ben"]"#))
    }

    @Test func areMissingInOlderGames() throws {
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(played(nil, .white, day: 1))) as? [String: Any])
        json["names"] = nil
        let record = try JSONDecoder().decode(GameRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(record.names == nil)
        #expect(record.name(of: .white) == "Weiß")
    }
}
