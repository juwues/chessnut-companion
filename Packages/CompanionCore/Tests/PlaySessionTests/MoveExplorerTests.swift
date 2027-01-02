import Analysis
import ChessDomain
import EngineKit
import Testing
@testable import PlaySession

private func move(_ uci: String) -> ChessMove { ChessMove(uci: uci)! }

/// Antwortet je Stellung mit festen Varianten und zählt mit.
private actor ScriptedAnalyzer: PositionAnalyzer {
    private(set) var asked: [(moves: String, lines: Int)] = []

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        let moves = position.moves.joined(separator: " ")
        asked.append((moves, multiPV))
        if let lines = changed[moves] { return PositionEvaluation(lines: Array(lines.prefix(multiPV))) }
        let lines: [EngineLine] = switch moves {
        case "": [line(30, "e2e4 e7e5"), line(25, "d2d4"), line(20, "g1f3")]
        case "f2f3 e7e5": [line(-60, "b1c3 g8f6 e2e4"), line(-70, "e2e4 g8f6"), line(-80, "d2d3")]
        // Sicht von Schwarz: Matt in einem Zug.
        case "f2f3 e7e5 g2g4": [EngineLine(score: .mate(1), pv: ["d8h4"], depth: 9)]
        case "f2f3 e7e5 a2a3": [line(120, "d7d5 e2e3")]
        default: [line(40, "")]
        }
        return PositionEvaluation(lines: Array(lines.prefix(multiPV)))
    }

    func forget() { asked = [] }
    /// Ab jetzt geht die Suche dort anders aus.
    func change(_ moves: String, to lines: [(Int, String)]) { changed[moves] = lines.map { line($0.0, $0.1) } }
    private var changed: [String: [EngineLine]] = [:]
    private nonisolated func line(_ score: Int, _ pv: String) -> EngineLine { EngineLine(score: .centipawns(score), pv: pv.split(separator: " ").map(String.init), depth: 9) }
}

private struct Crowd: HumanMovePredictor {
    func probabilities(for position: EnginePosition, elo: Int) async throws -> [ChessMove: Double] { [move("a2a3"): 0.4, move("g2g4"): 0.1, move("e2e4"): 0.3] }
}

@MainActor @Suite struct MoveExplorerTests {
    private let analyzer = ScriptedAnalyzer()

    /// 1. f3 e5 2. g4 Dh4#, der Nutzer spielt Weiß.
    private func explorer(side: Side = .white, moves: String = "f2f3 e7e5 g2g4 d8h4", at ply: Int) async throws -> (MoveExplorer, ReviewSession) {
        let game = try ChessGame(moves: moves.split(separator: " ").map { move(String($0)) })
        let reviewer = GameReviewer(analyzer: analyzer, predictor: Crowd())
        var record = GameRecord(opponent: .maia(.small, elo: 1200), playerSide: side, moves: game.moves.map(\.move), outcome: .win(.black, game.isOver ? .checkmate : .resignation))
        record.review = try await reviewer.review(game, playerElo: 1200) { _ in }
        let session = try ReviewSession(record: record, reviewer: reviewer, coach: nil)
        session.tour.show(ply: ply)
        await analyzer.forget()
        return (MoveExplorer(session: session), session)
    }

    @Test func comparesThePlayedMoveWithEngineAndPeople() async throws {
        let (explorer, _) = try await explorer(at: 3)
        // Sofort da: was die Auswertung schon weiß.
        #expect(explorer.candidates.map(\.wording.notation) == ["Sc3", "g4"])
        #expect(explorer.candidates.map { $0.score?.text } == ["−0,6", "−M1"])
        await explorer.look()
        let rows = explorer.candidates
        #expect(rows.map(\.wording.notation) == ["Sc3", "e4", "d3", "a3", "g4"])
        #expect(rows.map { $0.score?.text } == ["−0,6", "−0,7", "−0,8", "−1,2", "−M1"])
        #expect(rows.map(\.likelihood) == [0, 0.3, 0, 0.4, 0.1])
        #expect(rows.filter(\.isPlayed).map(\.id) == [move("g2g4")] && rows.last?.isShown == true)
        // Der gespielte Zug ist schon bewertet, nur der beliebteste fehlte noch. Ein zweiter Blick kostet nichts.
        #expect(await analyzer.asked.map(\.lines) == [3, 1])
        await explorer.look()
        #expect(await analyzer.asked.count == 2)
    }

    @Test func scoresAreSeenFromTheUsersSide() async throws {
        let (explorer, session) = try await explorer(side: .black, at: 3)
        #expect(explorer.score == .mate(1) && explorer.gameWinChance == 100)
        await explorer.look()
        // Der Gegner zog. Sein bester Zug steht oben, auch wenn er für den Nutzer der schlechteste ist.
        #expect(explorer.candidates.map { $0.score?.text } == ["+0,6", "+0,7", "+0,8", "+1,2", "+M1"])
        session.tour.show(ply: 0)
        #expect(explorer.score == .centipawns(-30) && explorer.candidates.isEmpty)
        await explorer.look()
    }

    @Test func triesAnotherMoveAndReturns() async throws {
        let (explorer, session) = try await explorer(at: 3)
        func line() -> [String]? { explorer.trial?.moves.map(\.san) }
        await explorer.look()
        #expect(explorer.trial == nil)
        explorer.show(move("b1c3"))
        #expect(explorer.isOffGame && explorer.score?.text == "−0,6")
        #expect(explorer.place.ply == 3 && explorer.place.showing == .line([move("b1c3")]))
        #expect(session.position(at: explorer.place.ply, explorer.place.showing).fen == explorer.position.fen)
        #expect(explorer.candidates.first?.isShown == true && explorer.candidates.last?.isPlayed == true)
        #expect(line() == ["Nc3", "Nf6", "e4"] && explorer.trial?.current == 0 && explorer.trial?.isLooking == false)
        #expect(explorer.trial?.instead?.san == "g4" && explorer.trial?.playedWinChance == 0 && explorer.trial?.comparison == .better)
        // Der Variante folgen: Sie bleibt stehen, nur die Stelle wandert. Die Zahl fehlt dabei nie.
        explorer.follow(to: 2)
        #expect(line() == ["Nc3", "Nf6", "e4"] && explorer.trial?.current == 2)
        #expect(explorer.score?.text == "−0,6" && explorer.trial?.comparison == .better && explorer.trial?.instead?.san == "g4")
        explorer.follow(to: 1)
        #expect(line() == ["Nc3", "Nf6", "e4"] && explorer.trial?.current == 1)
        explorer.follow(to: 0)
        explorer.follow(to: -1)
        #expect(explorer.trial?.current == 0, "Rückwärts führt kein Schritt unbemerkt aus dem Versuch")
        explorer.returnToGame()
        #expect(!explorer.isOffGame && session.ply == 3)
        // Vom gespielten Zug aus weiterprobiert, steht der Versuch für die Antwort. Danach geht es zum gespielten Zug zurück.
        explorer.play(move("b8c6"))
        #expect(explorer.isOffGame && explorer.place.ply == 4 && session.ply == 3)
        #expect(explorer.trial?.instead?.san == "Qh4#" && explorer.trial?.isLooking == true)
        #expect(explorer.trial?.winChance == nil && explorer.trial?.comparison == nil)
        explorer.returnToGame()
        #expect(!explorer.isOffGame && session.ply == 3)
    }

    @Test func ownMovesAreSearched() async throws {
        let (explorer, session) = try await explorer(at: 2)
        explorer.play(move("a2a3"))
        #expect(explorer.isOffGame && explorer.score == nil && explorer.position.lastMove?.san == "a3")
        await explorer.look()
        #expect(explorer.score?.text == "−1,2")
        #expect(explorer.trial?.moves.map(\.san) == ["a3", "d5", "e3"])
        explorer.play(move("d7d5"))
        #expect(explorer.trial?.moves.map(\.san) == ["a3", "d5", "e3"] && explorer.trial?.current == 1)
        #expect(explorer.score?.text == "−1,2", "Wer der Variante folgt, behält ihre Bewertung")
        explorer.play(move("a1a5"))
        #expect(explorer.path.count == 4, "Unerlaubte Züge ändern nichts")
        explorer.play(move("b1c3"))
        #expect(explorer.score == nil && explorer.trial?.moves.map(\.san) == ["a3", "d5", "Nc3"], "Ein eigener Zug wird neu bewertet")
        explorer.returnToGame()
        // Der Zug aus der Partie ist kein Umweg.
        explorer.play(move("g2g4"))
        #expect(!explorer.isOffGame && session.ply == 3)
    }

    /// Zwei Kacheln: der beste und der häufigste Zug außer dem gespielten, der schon darüber steht. Sie wechseln nicht, während man einen davon verfolgt.
    @Test func offersAlternativesThatStay() async throws {
        let (explorer, session) = try await explorer(at: 3)
        func choices() -> [String] { explorer.choices.map { "\($0.candidate.wording.notation) \($0.role)" } }
        #expect(choices() == ["Sc3 best"] && explorer.isLooking)
        await explorer.look()
        #expect(choices() == ["Sc3 best", "a3 popular"] && !explorer.isLooking)
        // Auch der gespielte hat beide Werte, damit er sich mit ihnen vergleichen lässt.
        #expect(explorer.played?.score?.text == "−M1" && explorer.played?.likelihood == 0.1 && explorer.played?.isShown == true)
        // Beim Ausprobieren bleibt an der Stelle der Partie alles, wie es ist.
        let choice = explorer.choices, chance = explorer.gameWinChance, played = explorer.played
        explorer.show(choice[0].candidate.move)
        #expect(explorer.isOffGame && explorer.choices == choice && explorer.gameWinChance == chance && explorer.played == played)
        explorer.follow(to: 1)
        #expect(explorer.path.count == 4 && explorer.choices == choice && explorer.gameWinChance == chance)
        // Derselbe Zug noch einmal: zurück an den Anfang der Variante. Der gespielte führt zur Partie.
        explorer.show(choice[0].candidate.move)
        #expect(explorer.path.count == 3 && explorer.isOffGame)
        explorer.show(move("g2g4"))
        #expect(!explorer.isOffGame && session.ply == 3)
        explorer.play(move("d7d5"))
        #expect(explorer.isOffGame && explorer.choices == choice)
        session.tour.show(ply: 0)
        explorer.returnToGame()
        // Vor dem ersten Zug steht hier, womit man noch hätte beginnen können. Auch dort führt jede Kachel von der Partie weg.
        await explorer.look()
        #expect(explorer.choices.count == 2 && !explorer.choices.contains { $0.candidate.isPlayed } && explorer.played == nil && !explorer.isLooking)
        explorer.show(move("f2f3"))
        #expect(!explorer.isOffGame && session.ply == 1)
    }

    /// War der gespielte Zug der beste, heißt keine der Alternativen so.
    @Test func bestMovePlayedLeavesOnlyOthers() async throws {
        let (explorer, _) = try await explorer(moves: "f2f3 e7e5 b1c3 g8f6", at: 3)
        #expect(explorer.choices.isEmpty && explorer.isLooking)
        await explorer.look()
        #expect(explorer.choices.map { "\($0.candidate.wording.notation) \($0.role)" } == ["e4 other", "a3 popular"])
    }

    /// Geht die zweite Suche knapp anders aus als die Auswertung, bleibt der Zug vorn, den auch Jess nennt.
    @Test func bestChoiceMatchesTheReview() async throws {
        let (explorer, session) = try await explorer(at: 3)
        #expect(session.betterMove(at: 3) == move("b1c3"))
        await analyzer.change("f2f3 e7e5", to: [(-50, "e2e4 g8f6"), (-55, "d2d4"), (-65, "d2d3")])
        await explorer.look()
        #expect(explorer.choices.map { "\($0.candidate.wording.notation) \($0.role)" } == ["Sc3 best", "a3 popular"])
        #expect(explorer.choices.first?.candidate.score?.text == "−0,6")
        // Auch die Zahlen widersprechen dem nicht.
        #expect(explorer.candidates.map { $0.score?.text } == ["−0,6", "−0,6", "−0,6", "−0,7", "−1,2", "−M1"])
        await analyzer.change("f2f3 e7e5", to: [(-50, "e2e4 g8f6"), (-70, "b1c3 g8f6"), (-75, "d2d3")])
        let again = MoveExplorer(session: session)
        await again.look()
        #expect(again.candidates.map(\.wording.notation) == ["Sc3", "e4", "d3", "a3", "g4"])
        #expect(again.candidates.map { $0.score?.text } == ["−0,7", "−0,7", "−0,8", "−1,2", "−M1"])
    }

    /// Die Pfeile neben dem Verlauf gehören immer der Partie, auch wenn gerade etwas ausprobiert wird.
    @Test func arrowsAlwaysFollowTheGame() async throws {
        let (explorer, session) = try await explorer(at: 0)
        #expect(explorer.canAdvance && !explorer.canStepBack)
        for _ in 0..<3 { explorer.advance() }
        #expect(session.ply == 3 && explorer.canStepBack)
        await explorer.look()
        explorer.show(move("b1c3"))
        #expect(session.ply == 3 && explorer.canAdvance && explorer.canStepBack)
        explorer.returnToGame()
        explorer.advance()
        // Nach dem letzten Zug ist Schluss.
        #expect(session.ply == 4 && !explorer.canAdvance)
        session.tour.selection = [2]
        explorer.stepBack()
        #expect(session.ply == 3 && !explorer.canStepBack && !explorer.canAdvance)
    }

    /// Nach der Aufgabe lässt sich vom Ende aus weiterprobieren, und Stockfish zeigt, wie es ausgegangen wäre.
    @Test func continuesAfterResignation() async throws {
        let (explorer, _) = try await explorer(moves: "f2f3 e7e5 g2g4", at: 3)
        await explorer.look()
        explorer.play(move("d8h4"))
        await explorer.look()
        #expect(explorer.position.isOver && explorer.score == .mate(-1))
        #expect(explorer.trial?.moves.map(\.san) == ["Qh4#"] && explorer.trial?.isLooking == false)
        #expect(explorer.trial?.instead == nil && explorer.trial?.comparison == nil)
    }

    @Test func arrowsStopAtOwnMovesAndTheEnd() async throws {
        // Weiß: Das Matt des Gegners ist die Schlussstellung und gehört dazu.
        let (explorer, session) = try await explorer(at: 0)
        #expect(session.steps(through: MoveFilter()) == [0, 2, 3])
        session.tour.selection = session.steps(through: MoveFilter())
        session.tour.includesStart = true
        #expect(!explorer.canStepBack && explorer.canAdvance)
        var plies: [Int] = []
        while explorer.canAdvance, plies.count < 9 { explorer.advance(); plies.append(session.ply) }
        #expect(plies == [1, 3, 4])
        // Ein Gegnerzug aus der Liste: weiter und zurück geht es zum eigenen daneben.
        session.tour.show(ply: 2)
        explorer.advance()
        #expect(session.ply == 3)
        session.tour.show(ply: 2)
        explorer.stepBack()
        #expect(session.ply == 1)
        explorer.stepBack()
        #expect(session.ply == 0 && !explorer.canStepBack)
        // „Nur meine Züge“ ändert daran nichts, eine Art lässt auch das Ende weg.
        #expect(session.steps(through: MoveFilter(.all, ownOnly: true)) == [0, 2, 3])
        let errors = session.steps(through: MoveFilter(.errors))
        #expect(errors == session.plies(matching: MoveFilter(.errors, ownOnly: true)) && !errors.contains(3))
        // Der eigene Zug beendete die Partie: nichts doppelt.
        let (_, black) = try await self.explorer(side: .black, at: 0)
        #expect(black.steps(through: MoveFilter()) == [1, 3])
    }

    @Test func arrowsStopAtEveryMoveForTwo() async throws {
        let game = try ChessGame(moves: ["f2f3", "e7e5", "g2g4", "d8h4"].map(move))
        let reviewer = GameReviewer(analyzer: analyzer, predictor: Crowd())
        var record = GameRecord(opponent: nil, playerSide: .white, moves: game.moves.map(\.move), outcome: .win(.black, .checkmate))
        record.review = try await reviewer.review(game, playerElo: 1200) { _ in }
        let session = try ReviewSession(record: record, reviewer: reviewer, coach: nil)
        #expect(session.steps(through: MoveFilter()) == [0, 1, 2, 3])
        #expect(session.steps(through: MoveFilter(.all, ownOnly: true)) == [0, 2])
    }

    @Test func scoreTexts() {
        #expect([Score.centipawns(134), .centipawns(-4), .centipawns(-60), .centipawns(1005), .mate(3), .mate(-2)].map(\.text) == ["+1,3", "0,0", "−0,6", "+10,1", "+M3", "−M2"])
        #expect(Score.mate(-2).spokenText(for: "dich") == "Matt in 2 gegen dich")
    }
}
