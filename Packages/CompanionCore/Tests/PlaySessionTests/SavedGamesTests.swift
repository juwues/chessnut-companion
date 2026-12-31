import Analysis
import ChessDomain
import EngineKit
import Foundation
import Testing
@testable import PlaySession

/// Ausgedachte Partien, so wie die App sie am 31.12.2026 gespeichert hat. Nie an neuen Code anpassen: Schlägt ein Test hier fehl,
/// gingen gespeicherte Partien verloren. Kommt etwas Neues ins Format, eine weitere Partie ergänzen.
private let savedGames = [
    /// Gegen Maia, beendet, mit Auswertung und Besprechung.
    #"""
    {"clock":{"black":40.25,"control":{"increment":5,"minutes":10},"white":12.5},"id":"00000000-0000-4000-8000-000000000001","lastMoveAt":"2026-12-31T06:54:55Z","moves":["f2f3","e7e5","g2g4","d8h4"],"opponent":{"maia":{"_0":"5m","elo":1100}},"outcome":{"win":{"_0":"black","_1":"checkmate"}},"playerSide":"black","report":{"moments":[{"message":{"annotation":{"arrows":[{"from":"d8","to":"h4","tone":"good"}],"marks":[{"square":"e1","tone":"bad"}]},"text":"Die Dame setzt auf h4 matt."},"ply":3,"title":"Matt in einem Zug"}],"summary":"Du hast die offene Diagonale sofort genutzt.","training":"Übe Mattbilder mit der Dame."},"review":{"accuracyBlack":99.25,"accuracyWhite":41.5,"moves":[{"alternativeLoss":0.5,"bestLine":["e4","e5","Nf3"],"bestMove":"e2e4","humanLikelihood":0.125,"judgement":"inaccuracy","move":"f2f3","ply":0,"san":"f3","scoreAfter":{"centipawns":{"_0":-60}},"scoreBefore":{"centipawns":{"_0":30}},"side":"white","winAfter":44.5,"winBefore":52.75},{"bestLine":["e5"],"bestMove":"e7e5","judgement":"best","move":"e7e5","ply":1,"san":"e5","scoreAfter":{"centipawns":{"_0":-70}},"scoreBefore":{"centipawns":{"_0":-60}},"side":"black","winAfter":56.5,"winBefore":55.5},{"bestLine":["g3"],"bestMove":"g2g3","judgement":"blunder","move":"g2g4","ply":2,"san":"g4","scoreAfter":{"mate":{"_0":-1}},"scoreBefore":{"centipawns":{"_0":-70}},"side":"white","winAfter":0,"winBefore":43.5},{"alternativeLoss":40,"bestLine":["Qh4#"],"bestMove":"d8h4","judgement":"best","move":"d8h4","ply":3,"san":"Qh4#","scoreAfter":{"mate":{"_0":0}},"scoreBefore":{"mate":{"_0":-1}},"side":"black","winAfter":100,"winBefore":100}]},"startFEN":"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1","startedAt":"2026-12-31T06:53:20Z"}
    """#,
    /// Zu zweit mit Namen, zwei Übergaben und begrenzter Hilfe.
    #"""
    {"clock":{"black":0,"white":0},"handovers":[{"playerSide":"white","ply":1,"previous":{"maia":{"_0":"79m","elo":1900}},"side":"black"},{"playerSide":"white","ply":2,"side":"black"}],"helpLimit":3,"helpUse":[{"fen":"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1","kind":"hint","side":"white"}],"id":"00000000-0000-4000-8000-000000000002","lichessURL":"https://lichess.org/beispiel","moves":["e2e4","e7e5","g1f3","b8c6"],"names":{"black":"Ben","white":"Anna"},"opponent":{"stockfish":{"elo":1600}},"opponentReport":{"moments":[],"summary":"Ruhig eröffnet.","training":"Entwickle zuerst die Springer."},"outcome":{"draw":{"_0":"agreement"}},"playerSide":"white","startFEN":"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1","startedAt":"2026-12-31T07:10:00Z"}
    """#,
    /// Ab der Stellung auf dem Brett, noch ohne Zug.
    #"""
    {"clock":{"black":0,"white":0},"id":"00000000-0000-4000-8000-000000000003","moves":[],"opponent":{"stockfish":{}},"playerSide":"white","setUpOnBoard":true,"startFEN":"4k3/8/8/8/8/8/4P3/4K3 w - - 0 1","startedAt":"2026-12-31T07:46:40Z"}
    """#,
    /// Online über Chess.com.
    #"""
    {"clock":{"black":0,"white":0},"id":"00000000-0000-4000-8000-000000000004","moves":["d2d4"],"online":{"id":"beispiel","isFriend":true,"isGuest":false,"isRated":true,"opponentName":"springer64","opponentRating":1450,"site":"chessCom"},"outcome":{"win":{"_0":"black","_1":"abandoned"}},"playerSide":"black","startFEN":"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1","startedAt":"2026-12-31T08:46:40Z"}
    """#,
    /// An zwei iPhones.
    #"""
    {"clock":{"black":0,"white":0},"helpLimit":2,"id":"00000000-0000-4000-8000-000000000005","moves":["c2c4","c7c5"],"nearby":{"invitation":{"allowedHelp":"both","helpLimit":2,"hostSide":"white","id":"00000000-0000-4000-8000-000000000009","key":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="},"isHost":false,"partnerName":"Anna","takebacks":1},"playerSide":"black","startFEN":"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1","startedAt":"2026-12-31T09:46:40Z"}
    """#,
    /// Aus dem Brettspeicher.
    #"""
    {"id":"00000000-0000-4000-8000-000000000006","moves":["f2f3","e7e5","g2g4","d8h4"],"origin":{"importedAt":"2026-12-31T06:53:20Z","isCutShort":true},"outcome":{"win":{"_0":"black","_1":"checkmate"}},"playerSide":"white","startFEN":"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1","startedAt":"2026-12-31T06:53:20Z"}
    """#,
    /// An zwei iPhones begonnen, jetzt spielen beide an diesem.
    #"""
    {"clock":{"black":0,"white":0},"id":"00000000-0000-4000-8000-000000000007","moves":["e2e4"],"names":{"black":"Ben","white":"Anna"},"nearby":{"invitation":{"hostSide":"white","id":"00000000-0000-4000-8000-00000000000A","key":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="},"isHost":false,"partnerName":"Anna","seat":{"moves":3,"place":"guest"},"takebacks":0},"playerSide":"black","startFEN":"rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1","startedAt":"2026-12-31T16:30:00Z"}
    """#,
]

@Suite struct SavedGamesTests {
    @Test func stayReadableAndLoseNothing() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, json) in savedGames.enumerated() { try Data(json.utf8).write(to: folder.appendingPathComponent("\(index).json")) }

        let contents = await GameArchive(directory: folder).load()
        #expect(contents.unreadable.isEmpty, "\(contents.unreadable)")
        #expect(contents.games.count == savedGames.count)

        // Umbenannte freiwillige Felder fallen beim Lesen nicht auf, beim nächsten Speichern wären sie weg.
        let resaved = folder.appendingPathComponent("Neu")
        for game in contents.games { try await GameArchive(directory: resaved).save(game) }
        for json in savedGames {
            let old = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            let id = try #require(old["id"] as? String)
            let new = try JSONSerialization.jsonObject(with: Data(contentsOf: resaved.appendingPathComponent("\(id).json")))
            #expect(lost(old, in: new) == [], "Partie \(id)")
        }
    }

    @Test func keepTheirMeaning() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let games = try savedGames.map { try decoder.decode(GameRecord.self, from: Data($0.utf8)) }
        for game in games { #expect(try game.game().moves.map(\.move) == game.moves) }

        #expect(games[0].opponent == .maia(.small, elo: 1100))
        #expect(games[0].outcome == .win(.black, .checkmate))
        #expect(games[0].review?.count(.blunder, for: .white) == 1)
        #expect(games[1].name(of: .white) == "Du")
        #expect(games[1].handovers?.map(\.previous) == [.maia(.large, elo: 1900), nil])
        #expect(games[2].isFromBoard)
        #expect(games[2].opponent == .stockfish(elo: nil))
        #expect(games[3].webPage?.platform == .chessCom)
        #expect(games[4].remoteName == "Anna")
        #expect(games[4].nearby?.help == .both)
        #expect(games[5].isImported)
        #expect(games[6].nearby?.place == .here)
        #expect(games[6].isTwoPlayer)
    }

    /// Alle Werte, die in den Partien oben nicht vorkommen, aber gespeichert sein können.
    @Test func knowEveryStoredValue() throws {
        func read<Value: Decodable>(_ json: String) throws -> [Value] { try JSONDecoder().decode([Value].self, from: Data(json.utf8)) }
        let wins: [GameOutcome] = try read(#"[{"win":{"_0":"white","_1":"resignation"}},{"win":{"_0":"white","_1":"timeout"}},{"win":{"_0":"white","_1":"unknown"}}]"#)
        #expect(wins == [.win(.white, .resignation), .win(.white, .timeout), .win(.white, .unknown)])
        let draws: [GameOutcome] = try read(#"[{"draw":{"_0":"stalemate"}},{"draw":{"_0":"repetition"}},{"draw":{"_0":"fiftyMoves"}},{"draw":{"_0":"insufficientMaterial"}},{"draw":{"_0":"timeout"}}]"#)
        #expect(draws == [.draw(.stalemate), .draw(.repetition), .draw(.fiftyMoves), .draw(.insufficientMaterial), .draw(.timeout)])
        #expect(try read(#"["best","good","inaccuracy","mistake","blunder"]"#) == MoveJudgement.allCases)
        #expect(try read(#"["5m","23m","79m"]"#) == MaiaModel.allCases)
    }
}

/// Pfade aller Werte aus `old`, die in `new` fehlen oder anders lauten. Neue Felder in `new` stören nicht.
private func lost(_ old: Any, in new: Any?, at path: String = "") -> [String] {
    if let old = old as? [String: Any] {
        let new = new as? [String: Any]
        return new == nil ? [path] : old.sorted { $0.key < $1.key }.flatMap { lost($0.value, in: new?[$0.key], at: "\(path)/\($0.key)") }
    }
    if let old = old as? [Any] {
        guard let new = new as? [Any], new.count == old.count else { return [path] }
        return zip(old, new).enumerated().flatMap { lost($1.0, in: $1.1, at: "\(path)/\($0)") }
    }
    return new.map { "\($0)" } == "\(old)" ? [] : [path]
}
