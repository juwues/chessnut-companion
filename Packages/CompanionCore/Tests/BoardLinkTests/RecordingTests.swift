import ChessDomain
import Testing
@testable import BoardLink

private func sq(_ name: String) -> Square { Square(name)! }

private let operaGame = """
    e2e4 e7e5 g1f3 d7d6 d2d4 c8g4 d4e5 g4f3 d1f3 d6e5 f1c4 g8f6 f3b3 d8e7 b1c3 c7c6 c1g5 b7b5 c3b5 c6b5 c4b5 b8d7 \
    e1c1 a8d8 d1d7 d8d7 h1d1 e7e6 b5d7 f6d7 b3b8 d7b8 d1d8
    """.split(separator: " ").map(String.init)

/// Schreibt mit, was das Brett bei einer Partie sieht: jedes Anheben und Absetzen.
private struct Recorder {
    var game = ChessGame()
    var board = Placement.start
    var placements: [Placement] = [.start]

    var recording: BoardRecording { BoardRecording(placements) }

    mutating func lift(_ square: String) { board[sq(square)] = nil; placements.append(board) }
    mutating func put(_ piece: Character, _ square: String) { board[sq(square)] = Piece(fenCharacter: piece); placements.append(board) }

    mutating func play(_ moves: [String]) throws { for move in moves { try play(move) } }

    /// Geschlagene Figur zuerst vom Brett, dann ziehen, bei der Rochade der König zuerst.
    mutating func play(_ uci: String, sliding: Bool = false) throws {
        let move = ChessMove(uci: uci)!
        let before = game.placement
        try game.play(move)
        let after = game.placement
        for square in before.differences(to: after) where before[square] != nil && square != move.from && before[square]?.side != before[move.from]?.side {
            lift(square.name)
        }
        lift(uci.prefix(2).description)
        if sliding {
            for step in Self.between(move.from, move.to) {
                put(before[move.from]!.fenCharacter, step.name)
                lift(step.name)
            }
        }
        put(after[move.to]!.fenCharacter, move.to.name)
        // Turm bei der Rochade
        for square in board.differences(to: after) where after[square] == nil { lift(square.name) }
        for square in board.differences(to: after) { put(after[square]!.fenCharacter, square.name) }
    }

    static func between(_ from: Square, _ to: Square) -> [Square] {
        let file = (to.file - from.file).signum(), rank = (to.rank - from.rank).signum()
        let count = max(abs(to.file - from.file), abs(to.rank - from.rank))
        guard count > 1, abs(to.file - from.file) == abs(to.rank - from.rank) || file == 0 || rank == 0 else { return [] }
        return (1..<count).compactMap { Square(file: from.file + $0 * file, rank: from.rank + $0 * rank) }
    }
}

private func uci(_ game: RecordedGame?) -> [String]? { game?.moves.map(\.uci) }

@Suite struct RecordingReaderTests {
    @Test func plainGame() throws {
        var recorder = Recorder()
        try recorder.play(operaGame)
        let games = recorder.recording.games()
        #expect(games.count == 1)
        #expect(uci(games.first) == operaGame)
        #expect(games.first?.isCutShort == false)
        #expect(games.first?.startFEN == ChessGame.standardFEN)
    }

    @Test func onlyFinishedPositions() throws {
        var game = ChessGame(), placements = [Placement.start]
        for move in operaGame { try game.play(ChessMove(uci: move)!); placements.append(game.placement) }
        #expect(uci(BoardRecording(placements).games().first) == operaGame)
    }

    @Test func slidingAcrossSquares() throws {
        var recorder = Recorder()
        for move in operaGame { try recorder.play(move, sliding: true) }
        #expect(uci(recorder.recording.games().first) == operaGame)
    }

    @Test func rotatedBoard() throws {
        var recorder = Recorder()
        try recorder.play(operaGame)
        #expect(uci(BoardRecording(recorder.placements.map(\.rotated)).games().first) == operaGame)
    }

    @Test func firstPlacementMissing() throws {
        var recorder = Recorder()
        try recorder.play(operaGame)
        #expect(uci(BoardRecording(Array(recorder.placements.dropFirst())).games().first) == operaGame)
        #expect(uci(BoardRecording(recorder.placements.dropFirst().map(\.rotated)).games().first) == operaGame)
    }

    /// Schwarz greift schon zur Figur, während Weiß seine noch in der Hand hat, und umgekehrt.
    @Test func overlappingHands() throws {
        var recorder = Recorder()
        recorder.lift("e2"); recorder.lift("e7")
        recorder.put("P", "e4"); recorder.lift("g1")
        recorder.put("p", "e5"); recorder.lift("b8")
        recorder.put("N", "f3"); recorder.put("n", "c6")
        #expect(uci(recorder.recording.games().first) == ["e2e4", "e7e5", "g1f3", "b8c6"])
    }

    @Test func correctionAndTakeback() throws {
        var recorder = Recorder()
        recorder.lift("e2"); recorder.put("P", "e3"); recorder.lift("e3"); recorder.put("P", "e4")
        recorder.lift("e7"); recorder.put("p", "e5")
        recorder.lift("d1"); recorder.put("Q", "h5")
        recorder.lift("b8"); recorder.put("n", "c6")
        // Beide nehmen zurück, Weiß spielt etwas anderes.
        recorder.lift("c6"); recorder.put("n", "b8")
        recorder.lift("h5"); recorder.put("Q", "d1")
        recorder.lift("g1"); recorder.put("N", "f3")
        recorder.lift("d7"); recorder.put("p", "d6")
        #expect(uci(recorder.recording.games().first) == ["e2e4", "e7e5", "g1f3", "d7d6"])
    }

    /// Eine Figur anheben, irgendwo hinhalten und zurückstellen ist kein Zug.
    @Test func touchedPieceAtTheEnd() throws {
        var recorder = Recorder()
        try recorder.play(["e2e4", "e7e5", "g1f3", "b8c6"])
        recorder.lift("f1"); recorder.put("B", "e2"); recorder.lift("e2"); recorder.put("B", "f1")
        #expect(uci(recorder.recording.games().first) == ["e2e4", "e7e5", "g1f3", "b8c6"])
    }

    @Test func enPassantCastlingAndPromotion() throws {
        let moves = ["e2e4", "a7a6", "e4e5", "d7d5", "e5d6", "g8f6", "d6c7", "e7e6", "g1f3", "f8e7", "f1e2", "e8g8", "e1g1", "h7h6", "c7b8q"]
        var recorder = Recorder()
        try recorder.play(moves)
        #expect(uci(recorder.recording.games().first) == moves)
        // Rochade mit dem Turm zuerst.
        var other = Recorder()
        try other.play(["e2e4", "e7e5", "g1f3", "g8f6", "f1c4", "f8c5"])
        other.lift("h1"); other.put("R", "f1"); other.lift("e1"); other.put("K", "g1")
        #expect(uci(other.recording.games().first)?.last == "e1g1")
    }

    @Test func pawnStaysOnTheLastRank() throws {
        var recorder = Recorder()
        try recorder.play(["e2e4", "d7d5", "e4d5", "c7c6", "d5c6", "g8f6", "c6b7", "f6g8"])
        recorder.lift("a8"); recorder.lift("b7"); recorder.put("P", "a8")
        recorder.lift("g8"); recorder.put("n", "f6")
        #expect(uci(recorder.recording.games().first)?.suffix(2) == ["b7a8q", "g8f6"])
    }

    @Test func underpromotion() throws {
        var recorder = Recorder()
        try recorder.play(["e2e4", "d7d5", "e4d5", "c7c6", "d5c6", "g8f6", "c6b7", "f6g8"])
        recorder.lift("a8"); recorder.lift("b7"); recorder.put("P", "a8"); recorder.lift("a8"); recorder.put("N", "a8")
        recorder.lift("g8"); recorder.put("n", "f6")
        #expect(uci(recorder.recording.games().first)?.suffix(2) == ["b7a8n", "g8f6"])
    }

    /// Nach der Partie wandern alle Figuren auf ihre Ausgangsfelder zurück.
    @Test func cleaningUpIsNoPlay() throws {
        let played = Array(operaGame.prefix(20))
        for keepsStart in [true, false] {
            var recorder = Recorder()
            try recorder.play(played)
            for square in recorder.board.differences(to: .start).sorted() where recorder.board[square] != nil {
                let piece = recorder.board[square]!
                recorder.lift(square.name)
                if let home = Square.allCases.first(where: { Placement.start[$0] == piece && recorder.board[$0] == nil }) {
                    recorder.put(piece.fenCharacter, home.name)
                }
            }
            for square in recorder.board.differences(to: .start) { recorder.put(Placement.start[square]!.fenCharacter, square.name) }
            #expect(recorder.board == .start)
            if !keepsStart { recorder.placements.removeLast() }
            let games = recorder.recording.games()
            #expect(games.map { uci($0)! } == [played])
            #expect(games.first?.isCutShort == false)
        }
    }

    @Test func twoGamesInOneRecording() throws {
        var first = Recorder(), second = Recorder()
        try first.play(operaGame)
        try second.play(["d2d4", "d7d5", "c2c4", "e7e6"])
        let games = BoardRecording(first.placements + second.placements).games()
        #expect(games.map { uci($0)! } == [operaGame, ["d2d4", "d7d5", "c2c4", "e7e6"]])
    }

    @Test func falseStartIsNoGame() throws {
        var recorder = Recorder()
        recorder.lift("e2"); recorder.put("P", "e4"); recorder.lift("e4"); recorder.put("P", "e2")
        try recorder.play(operaGame)
        #expect(recorder.recording.games().map { uci($0)! } == [operaGame])
    }

    @Test func illegalMoveCutsTheGameShort() throws {
        var recorder = Recorder()
        try recorder.play(["e2e4", "e7e5"])
        // Der Springer zieht wie ein Läufer, danach geht es normal weiter.
        for (from, to, piece) in [("g1", "e3", "N"), ("b8", "c6", "n"), ("f1", "c4", "B"), ("g8", "f6", "n"), ("d2", "d3", "P"),
                                  ("f8", "c5", "b"), ("a2", "a3", "P"), ("d7", "d6", "p")] {
            recorder.lift(from); recorder.put(Character(piece), to)
        }
        let game = recorder.recording.games().first
        #expect(uci(game) == ["e2e4", "e7e5"])
        #expect(game?.isCutShort == true)
    }

    /// Zugwiederholung bleibt in der Zugfolge.
    @Test func repeatedPositions() throws {
        let moves = ["e2e4", "e7e5", "g1f3", "b8c6", "f3g1", "c6b8", "g1f3", "g8f6", "f3e5", "d7d6"]
        var recorder = Recorder()
        try recorder.play(moves)
        #expect(uci(recorder.recording.games().first) == moves)
    }

    @Test func setUpPosition() throws {
        var placements = [Placement(fen: "4k3/8/8/8/8/8/4P3/4K2R")!]
        var game = ChessGame(fen: "4k3/8/8/8/8/8/4P3/4K2R b K - 0 1")!
        for move in ["e8d7", "e1g1", "d7d6", "e2e4", "d6e5"] { try game.play(ChessMove(uci: move)!); placements.append(game.placement) }
        for recording in [placements, placements.map(\.rotated)] {
            let found = BoardRecording(recording).games().first
            #expect(found?.startFEN == "4k3/8/8/8/8/8/4P3/4K2R b K - 0 1")
            #expect(uci(found) == ["e8d7", "e1g1", "d7d6", "e2e4", "d6e5"])
        }
    }

    @Test func nothingUsable() {
        #expect(BoardRecording([]).games().isEmpty)
        #expect(BoardRecording([.start, .start]).games().isEmpty)
        #expect(BoardRecording([.empty, Placement(fen: "8/8/8/3K4/8/8/8/8")!]).games().isEmpty)
    }

    /// Lange Partien mit geschobenen Figuren müssen in Sekunden durchlaufen.
    @Test func longRandomGames() throws {
        var random = SplitMix(state: 7)
        for _ in 0..<4 {
            var recorder = Recorder()
            while recorder.game.moves.count < 120, let move = recorder.game.legalMoves.randomElement(using: &random) {
                try recorder.play(move.uci, sliding: true)
            }
            #expect(uci(recorder.recording.games().first) == recorder.game.uciMoves)
        }
    }
}

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
