import ChessDomain
import Testing
@testable import Analysis

@Suite struct OpeningTests {
    private func opening(_ moves: String) throws -> Opening? {
        OpeningBook.opening(of: try ChessGame(moves: moves.split(separator: " ").map { ChessMove(uci: String($0))! }))
    }

    @Test(arguments: [
        ("e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 b2b4", "Italienische Partie, Evans-Gambit"),
        ("e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6 b1c3 a7a6", "Sizilianische Verteidigung, Najdorf-Variante"),
        ("d2d4 d7d5 c2c4 e7e6", "Abgelehntes Damengambit"),
    ])
    func names(moves: String, name: String) throws {
        let found = try #require(try opening(moves))
        #expect(found.name == name && found.knownPlies == moves.split(separator: " ").count)
    }

    @Test func otherMoveOrderIsTheSameOpening() throws {
        #expect(try opening("g1f3 b8c6 e2e4 e7e5 f1b5")?.name == "Spanische Partie")
    }

    @Test func ownWaysKeepTheName() throws {
        let found = try #require(try opening("e2e4 e7e5 g1f3 b8c6 f1c4 a7a5 a2a4 h7h5"))
        #expect(found.name == "Italienische Partie" && found.knownPlies == 5)
    }

    @Test func nothingToName() throws {
        #expect(try opening("e2e4") == nil)
        #expect(try opening("") == nil)
        #expect(OpeningBook.opening(of: ChessGame(fen: "4k3/8/8/8/8/8/8/4K2R w K - 0 1")!) == nil)
    }

    /// Spielt die Züge jeder Erklärung nach: Sie müssen erlaubt sein und genau zu der Eröffnung führen, die darüber steht.
    @Test func notesMatchTheirMoves() async throws {
        #expect(OpeningBook.notes.count > 150)
        // Viele beginnen gleich. Jeden Anfang nur einmal zu spielen lässt den Tests daneben, die auf Zeit warten, genug Rechenzeit.
        var games: [[String]: ChessGame] = [:]
        for note in OpeningBook.notes.values.sorted(by: { $0.name < $1.name }) {
            var game = ChessGame()
            for count in 0..<note.moves.count {
                let line = Array(note.moves[...count])
                if let known = games[line] {
                    game = known
                } else {
                    try game.play(#require(game.move(san: note.moves[count]), "\(note.name), \(note.moves[count])"))
                    games[line] = game
                }
            }
            let last = try #require(game.lastMove, "\(note.name)")
            #expect(OpeningBook.name(after: last).map(String.init) == note.name)
            await Task.yield()
        }
    }

    @Test func noteReplaysItsMoves() throws {
        let game = try #require(OpeningBook.note(for: "Philidor-Verteidigung")?.game)
        #expect(game.uciMoves == ["e2e4", "e7e5", "g1f3", "d7d6"])
    }

    @Test func notesAreShort() {
        for note in OpeningBook.notes.values {
            let text = "\(note.idea) \(note.plan)"
            let sentences = text.split(separator: " ").filter { $0.hasSuffix(".") }.count
            #expect((2...3).contains(sentences) && text.count <= 260, "\(note.name)")
            #expect(!note.idea.isEmpty && !note.plan.isEmpty && !text.contains("·"), "\(note.name)")
        }
    }

    @Test func variationsInheritTheNote() {
        #expect(OpeningBook.note(for: "Italienische Partie, Evans-Gambit")?.name == "Italienische Partie, Evans-Gambit")
        #expect(OpeningBook.note(for: "Philidor-Verteidigung, Hanham-Variante")?.name == "Philidor-Verteidigung")
        #expect(OpeningBook.note(for: "Zaire-Verteidigung") == nil)
    }
}
