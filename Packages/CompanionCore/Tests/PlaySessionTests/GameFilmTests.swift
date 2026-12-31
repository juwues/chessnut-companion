import Analysis
import ChessDomain
import EngineKit
import Testing
@testable import PlaySession

private func moves(_ text: String) -> [ChessMove] { text.split(separator: " ").compactMap { ChessMove(uci: String($0)) } }
private let scholar = moves("e2e4 e7e5 d1h5 b8c6 f1c4 g8f6 h5f7")
private let opera = moves("""
    e2e4 e7e5 g1f3 d7d6 d2d4 c8g4 d4e5 g4f3 d1f3 d6e5 f1c4 g8f6 f3b3 d8e7 b1c3 c7c6 c1g5 b7b5 c3b5 c6b5 c4b5 b8d7 e1c1 a8d8 d1d7 d8d7 h1d1 e7e6 b5d7 f6d7 b3b8 d7b8 d1d8
    """)

private func placement(_ frame: MoveReel.Frame) -> Placement {
    var result = Placement.empty
    for actor in frame.actors { result[Square(file: Int(actor.file.rounded()), rank: Int(actor.rank.rounded()))!] = actor.piece }
    return result
}

@Suite struct MoveReelTests {
    @Test func startsAndEndsWithTheGame() throws {
        let game = try ChessGame(moves: opera), reel = MoveReel(game: game)
        #expect(placement(reel.frame(at: 0)) == .start)
        #expect(reel.frame(at: 0).number == 0)
        #expect(placement(reel.frame(at: reel.duration)) == Placement(fen: game.moves.last!.fenAfter))
        #expect(reel.frame(at: reel.duration).number == 17)
    }

    /// Sonderzüge und lange Partien: Am Ende steht jede Figur richtig, und der Film bleibt kurz.
    @Test(arguments: [
        (ChessGame.standardFEN, "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 e1g1"),
        ("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1", "e5d6"),
        ("1r6/P6k/8/8/8/8/7K/8 w - - 0 1", "a7b8n h7g7 b8c6"),
        (ChessGame.standardFEN, Array(repeating: "g1f3 g8f6 f3g1 f6g8", count: 50).joined(separator: " ")),
    ])
    func finalPosition(fen: String, line: String) throws {
        let game = try ChessGame(startFEN: fen, moves: moves(line), isRefereed: true), reel = MoveReel(game: game)
        #expect(placement(reel.frame(at: reel.duration)) == Placement(fen: game.moves.last!.fenAfter))
        #expect(reel.duration <= 20)
    }

    /// Nichts springt: Von Bild zu Bild legt keine Figur mehr zurück, als ihr Tempo erklärt.
    @Test func movesSmoothly() throws {
        let reel = MoveReel(game: try ChessGame(moves: opera))
        var before = Dictionary(uniqueKeysWithValues: reel.frame(at: 0).actors.map { ($0.id, $0) })
        for index in 1...Int(reel.duration * 60) {
            let actors = reel.frame(at: Double(index) / 60).actors
            for actor in actors {
                let old = try #require(before[actor.id])
                #expect(abs(actor.file - old.file) < 1 && abs(actor.rank - old.rank) < 1 && abs(actor.lift - old.lift) < 0.6)
            }
            before = Dictionary(uniqueKeysWithValues: actors.map { ($0.id, $0) })
        }
    }

    /// Es geht sofort los, in der Mitte am schnellsten, und der Höhepunkt behält seine Zeit.
    @Test func startsAtOnceAndPeaksInTheMiddle() throws {
        let reel = MoveReel(game: try ChessGame(moves: opera))
        #expect(reel.frame(at: 0.6).number == 1)
        func plies(_ from: Double, _ to: Double) -> Int {
            Set(stride(from: from, to: to, by: 0.01).compactMap { time in reel.frame(at: time).lastMove.map { "\($0) \(reel.frame(at: time).number)" } }).count
        }
        #expect(plies(4, 6) > plies(0.45, 2.45) && plies(4, 6) > plies(reel.climax - 2, reel.climax))
        #expect(abs(reel.settled - reel.climax - 1.9) < 0.001)
        #expect(reel.duration < 16)
    }

    @Test func cameraMovesALittleAndRestsInSlowMotion() throws {
        let reel = MoveReel(game: try ChessGame(moves: opera))
        let start = reel.frame(at: 0).camera, peak = reel.frame(at: reel.climax).camera
        #expect(abs(start.turn - peak.turn) <= 30 && start.turn != peak.turn)
        #expect(reel.frame(at: reel.climax + 1).camera == peak)
        #expect(reel.frame(at: reel.settled).camera == peak && reel.frame(at: reel.settled).finale == 0)
        let end = reel.frame(at: reel.duration)
        #expect(abs(end.camera.turn - peak.turn) <= 5 && end.camera.tilt > peak.tilt && end.finale == MoveReel.finaleLength)
        #expect(reel.frame(at: reel.still) == end && reel.duration - reel.still > 2)
    }

    @Test func matedKingFallsOntoFreeSquares() throws {
        let game = try ChessGame(moves: opera), reel = MoveReel(game: game, falls: .black)
        let end = reel.frame(at: reel.duration)
        let king = try #require(end.actors.first { $0.piece == Piece(.black, .king) })
        #expect(king.fall == 1 && end.glow == 1 && end.matedKing == Square("e8"))
        #expect(reel.frame(at: reel.climax).glow == 0)
        // Eingemauert bleibt er stehen.
        let smothered = try ChessGame(startFEN: "6rk/6pp/7N/8/8/8/8/6K1 w - - 0 1", moves: moves("h6f7"))
        let stuck = MoveReel(game: smothered, falls: .black)
        #expect(stuck.frame(at: stuck.duration).actors.allSatisfy { $0.fall == 0 })
    }
}

@Suite struct GameFilmTests {
    private func film(_ outcome: GameOutcome?, line: [ChessMove] = scholar, opponent: OpponentConfig? = .maia(.small, elo: 1100), side: Side = .white,
                      names: PlayerNames? = nil, review: GameReview? = nil, stats: Bool = true) -> GameFilm? {
        var record = GameRecord(opponent: opponent, playerSide: side, names: names, moves: line, outcome: outcome)
        record.review = review
        return GameFilm(record: record, showsStats: stats, showsRemoteName: false)
    }

    /// Der Empfänger liest mit, also nie „Du“.
    @Test func textsSpeakForTheSender() throws {
        let won = try #require(film(.win(.white, .checkmate)))
        #expect([won.owner, won.teaser, won.title, won.detail] == ["Meine Partie", "4 Züge bis zum Matt", "Schachmatt im 4. Zug", "Ich gewinne gegen den Computer"])
        #expect(try #require(film(.win(.white, .checkmate), side: .black)).detail == "Der Computer gewinnt")
        let two = try #require(film(.win(.white, .checkmate), opponent: nil, names: PlayerNames(white: "Anna", black: "Ben")))
        #expect([two.owner, two.detail] == ["Unsere Partie", "Anna gewinnt gegen Ben"])
        #expect(try #require(film(.win(.black, .resignation))).title == "Weiß gibt nach 4 Zügen auf")
        #expect(try #require(film(.draw(.agreement))).title == "Remis nach 4 Zügen")
        #expect(try #require(film(.draw(.stalemate))).title == "Patt im 4. Zug")
    }

    @Test func onlyFinishedGames() {
        #expect(film(nil) == nil)
        #expect(film(.win(.white, .resignation), line: []) == nil)
        // Ob es etwas zu teilen gibt, weiß die Kopfleiste ohne den Film.
        func exists(_ outcome: GameOutcome?, _ line: [ChessMove] = scholar) -> Bool {
            GameFilm.exists(for: GameRecord(opponent: nil, playerSide: .white, moves: line, outcome: outcome))
        }
        #expect(exists(.win(.white, .checkmate)) && !exists(nil) && !exists(.win(.white, .resignation), []))
    }

    /// Den Schalter für den Namen gibt es genau dann, wenn er den Film ändert.
    @Test func namesTheOpponentOnlyWhereItShows() {
        for outcome: GameOutcome in [.win(.white, .checkmate), .win(.black, .resignation), .draw(.agreement), .draw(.stalemate)] {
            var record = GameRecord(online: OnlineGame(id: "x", opponentName: "anna_b"), playerSide: .white)
            (record.moves, record.outcome) = (scholar, outcome)
            let details = [false, true].map { GameFilm(record: record, showsStats: false, showsRemoteName: $0)?.detail }
            #expect((details[0] != details[1]) == GameFilm.canNameOpponent(record))
        }
        #expect(!GameFilm.canNameOpponent(GameRecord(opponent: nil, playerSide: .white, names: PlayerNames(white: "Anna", black: "Ben"), moves: scholar, outcome: .win(.white, .checkmate))))
    }

    @Test func offeredAfterSpecialEndings() {
        func isOffered(_ outcome: GameOutcome, _ line: [ChessMove] = opera) -> Bool {
            GameFilm.isWorthShowing(GameRecord(opponent: .maia(.small, elo: 1100), playerSide: .white, moves: line, outcome: outcome))
        }
        #expect(isOffered(.win(.white, .checkmate)) && isOffered(.win(.black, .checkmate)) && isOffered(.draw(.stalemate)) && isOffered(.win(.white, .resignation)))
        #expect(!isOffered(.win(.black, .resignation)) && !isOffered(.win(.white, .resignation), scholar) && !isOffered(.draw(.agreement)))
    }

    @Test func statsAreOptional() throws {
        let review = GameReview(moves: [], accuracyWhite: 91.6, accuracyBlack: 40)
        #expect(try #require(film(.win(.white, .checkmate), review: review)).facts.map(\.value) == ["1100", "92 %", "0"])
        #expect(try #require(film(.win(.white, .checkmate), review: review, stats: false)).facts.map(\.value) == ["1100"])
        // Ohne Eckdaten ist die Fläche niedriger, das Brett rückt etwas nach.
        let full = try #require(film(.win(.white, .checkmate))), bare = try #require(film(.win(.white, .checkmate), opponent: nil))
        #expect(bare.facts.isEmpty && bare.reel.style.final.middle < full.reel.style.final.middle)
    }
}
