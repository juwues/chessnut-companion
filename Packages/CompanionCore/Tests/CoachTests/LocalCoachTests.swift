import Analysis
import ChessDomain
import EngineKit
import Testing
@testable import Coach

private func line(_ uci: String) -> [ChessMove] { uci.split(separator: " ").map { ChessMove(uci: String($0))! } }
private func position(_ fen: String) -> ChessGame { ChessGame(fen: fen)! }
private func evaluation(_ pv: String, _ score: Score = .centipawns(300)) -> PositionEvaluation {
    PositionEvaluation(lines: [EngineLine(score: score, pv: pv.split(separator: " ").map(String.init), depth: 12)])
}

extension LocalCoach {
    /// Ursache und besserer Zug, wie sie in der Auswertung stehen, ohne nachzurechnen.
    static func mistake(_ facts: MoveFacts) -> MistakeTalk {
        let voice = Voice(isPlayer: true), found = problem(facts, voice)
        return MistakeTalk(teaser: found.teaser, problem: CoachMessage(text: found.text, annotation: found.annotation),
                           better: better(facts, voice), isConcrete: found.lapse != .unclear)
    }
}

@Suite struct MotifTests {
    @Test func freePiece() {
        let game = position("4k3/8/8/3n4/8/8/8/3RK3 w - - 0 1")
        #expect(Motif.find(line("d1d5"), score: .centipawns(500), in: game) == .wins(.knight, on: Square("d5")!, isImmediate: true))
    }

    /// Bricht die Variante mitten im Abtausch ab, wird nichts behauptet.
    @Test func protectedPieceAtEndOfLineIsNoGain() {
        let game = position("4k3/8/4p3/3n4/8/8/8/3RK3 w - - 0 1")
        #expect(Motif.find(line("d1d5"), score: .centipawns(0), in: game) == nil)
        #expect(Motif.find(line("d1d5 e6d5"), score: .centipawns(0), in: game) == nil)
    }

    @Test func evenTradeIsNoGain() {
        let game = position("4k3/8/2p5/3n4/8/4N3/8/4K3 w - - 0 1")
        #expect(Motif.find(line("e3d5 c6d5 e1d2"), score: .centipawns(0), in: game) == nil)
    }

    @Test func gainThatIsLostAgainDoesNotCount() {
        // Der Turm nimmt den Springer, danach fällt der eigene Läufer.
        let game = position("3rk3/8/8/n7/8/8/3B4/R3K3 w - - 0 1")
        #expect(Motif.find(line("a1a5 d8d2 e1d2"), score: .centipawns(100), in: game) == .wins(.knight, on: Square("a5")!, isImmediate: true)
            || Motif.find(line("a1a5 d8d2 e1d2"), score: .centipawns(100), in: game) == .wins(.rook, on: Square("d2")!, isImmediate: false))
        #expect(Motif.find(line("a1a5 d8d2 a5a8"), score: .centipawns(0), in: game) == nil)
    }

    @Test func fork() {
        let game = position("r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1")
        let targets = [Square("e8")!, Square("a8")!]
        #expect(Motif.find(line("d5c7 e8d7 c7a8"), score: .centipawns(500), in: game) == .fork(by: .knight, targets: targets, wins: .rook))
    }

    @Test func mateWinsOverMaterial() {
        let game = position("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1")
        #expect(Motif.find(line("a1a8"), score: .mate(1), in: game) == .mate(in: 1))
    }
}

@Suite struct LocalHintTests {
    private static let cases: [(fen: String, pv: String, score: Score, solution: String, isConcrete: Bool)] = [
        ("4k3/8/8/3n4/8/8/8/3RK3 w - - 0 1", "d1d5", .centipawns(500), "Schlag mit dem Turm den Springer auf d5. Das gewinnt den Springer.", true),
        ("r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1", "d5c7 e8d7 c7a8", .centipawns(500), "Zieh den Springer nach c7. Das greift zwei Ziele zugleich an und gewinnt den Turm.", true),
        ("4r3/8/8/4k3/8/8/8/R5K1 w - - 0 1", "a1e1 e5d6 e1e8", .centipawns(500), "Zieh den Turm nach e1. Damit gewinnst du wenig später den Turm.", true),
        ("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", "a1a8", .mate(1), "Zieh den Turm nach a8. Das ist matt.", true),
        ("rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2", "g1f3 b8c6", .centipawns(30), "Zieh den Springer nach f3. Das bringt eine neue Figur ins Spiel.", true),
        ("r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4", "e1g1", .centipawns(20),
         "Rochiere kurz. Das bringt deinen König in Sicherheit und den Turm ins Spiel.", true),
        ("4k3/8/8/3p4/4N3/8/5P2/4K3 w - - 0 1", "e4c5", .centipawns(200), "Zieh den Springer nach c5. Das bringt deinen Springer aus der Gefahr.", true),
        ("4k3/8/2p5/3n4/8/4N3/8/4K3 w - - 0 1", "e3d5 c6d5 e1d2", .centipawns(0), "Schlag mit deinem Springer den Springer auf d5. Das tauscht den Springer ab.", false),
        ("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", "a2a3", .centipawns(0), "Zieh den Bauern nach a3. So stehst du am besten.", false),
    ]

    @Test(arguments: cases.indices) func solutionNamesMoveInWords(index: Int) {
        let item = Self.cases[index]
        let result = LocalCoach.hints(for: position(item.fen), evaluation: evaluation(item.pv, item.score))
        #expect(result.set.solution.text == item.solution)
        #expect(result.isConcrete == item.isConcrete)
        #expect(result.set.solution.annotation.arrows.count == 1)
    }

    /// C4 gilt auch ohne LLM.
    @Test(arguments: cases.indices) func earlyLevelsKeepTheSecret(index: Int) {
        let item = Self.cases[index]
        let game = position(item.fen)
        let result = LocalCoach.hints(for: game, evaluation: evaluation(item.pv, item.score)).set
        let best = line(item.pv)[0]
        for message in [result.question, result.idea] {
            #expect(!MoveText.reveals(message.text, move: best, in: game))
            #expect(!MoveText.hasNotation(message.text))
            #expect(message.annotation.arrows.isEmpty)
        }
        #expect(result.question.text.hasSuffix("?"))
    }

    @Test func recapture() {
        let game = try! ChessGame(moves: line("e2e4 d7d5 e4d5"))
        let result = LocalCoach.hints(for: game, evaluation: evaluation("d8d5 b1c3", .centipawns(-30)))
        #expect(result.set.solution.text == "Schlag mit der Dame den Bauern auf d5. Das holt die Figur zurück.")
        #expect(result.isConcrete)
    }

    /// In den ersten Zügen stehen fast alle Figuren noch auf ihrem Feld, „noch einmal ziehen“ passt da nicht.
    @Test func firstPieceIsAskedForDifferently() {
        let first = LocalCoach.hints(for: try! ChessGame(moves: line("e2e4 e7e5")), evaluation: evaluation("g1f3", .centipawns(30))).set
        #expect(first.question.text == "Welche deiner Figuren soll als Erste ins Spiel kommen?")
        #expect(first.idea.text == "Springer und Läufer bewirken auf ihrem Ausgangsfeld noch wenig. Hol einen davon ins Spiel.")
        let next = LocalCoach.hints(for: try! ChessGame(moves: line("e2e4 e7e5 g1f3 b8c6")), evaluation: evaluation("f1c4", .centipawns(30))).set
        #expect(next.question.text == "Welche deiner Figuren steht noch auf ihrem Ausgangsfeld?")
        #expect(next.idea.text == "Hol eine weitere Figur ins Spiel, statt mit denselben noch einmal zu ziehen.")
    }

    @Test func withoutEngineLine() {
        #expect(!LocalCoach.hints(for: ChessGame(), evaluation: PositionEvaluation(lines: [])).isConcrete)
    }
}

/// C4: Unter fast gleich guten Zügen rät der Coach zu dem, den ein Einsteiger versteht.
@Suite struct AdvisableMoveTests {
    private func advice(_ fen: String, _ lines: [(String, Score)]) -> String? {
        let evaluation = PositionEvaluation(lines: lines.map { EngineLine(score: $1, pv: $0.split(separator: " ").map(String.init), depth: 12) })
        let sorted = LocalCoach.advisable(evaluation, in: position(fen))
        #expect(Set(sorted.lines) == Set(evaluation.lines), "Es fällt keine Variante weg")
        return sorted.best?.pv.first
    }

    private static let kingsPawns = "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"

    @Test func developingBeatsAnEarlyQueen() {
        #expect(advice(Self.kingsPawns, [("d1h5 b8c6", .centipawns(40)), ("g1f3 b8c6", .centipawns(35))]) == "g1f3")
        // Auch wenn sie dabei etwas angreift: Sie wird gleich selbst gejagt.
        #expect(advice("rnbqkb1r/pppp1ppp/5n2/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2",
                       [("d1f3 b8c6", .centipawns(40)), ("b1c3 b8c6", .centipawns(35))]) == "b1c3")
    }

    @Test func anEarlyQueenMayWinSomething() {
        #expect(advice("rnbqkb1r/pppp1ppp/8/4p2n/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 3",
                       [("d1h5 b8c6", .centipawns(500)), ("g1f3 b8c6", .centipawns(480))]) == "d1h5")
    }

    @Test func aReasonBeatsNone() {
        #expect(advice("rnbqkb1r/pp1ppp1p/2p2np1/8/8/4PN2/PPPPBPPP/RNBQK2R w KQkq - 0 4",
                       [("c2c4 f8g7", .centipawns(45)), ("e1g1 f8g7", .centipawns(44)), ("d2d4 f8g7", .centipawns(41))]) == "e1g1")
    }

    @Test func aGoodReasonStays() {
        #expect(advice(Self.kingsPawns, [("d2d4 e5d4", .centipawns(40)), ("g1f3 b8c6", .centipawns(40))]) == "d2d4")
    }

    /// Ein schwacher Grund ist auch einer. Nur wo der Coach gar nichts zu sagen hätte, darf er abweichen.
    @Test func aWeakReasonIsEnough() {
        #expect(advice("rnbqkb1r/pp1ppppp/5n2/2p5/2PP4/6P1/PP2PP1P/RNBQKBNR b KQkq - 0 3",
                       [("c5d4 d1d4", .centipawns(20)), ("d7d5 g1f3", .centipawns(0))]) == "c5d4")
    }

    @Test func clearlyWorseMovesNeverMoveUp() {
        #expect(advice(Self.kingsPawns, [("a2a3 b8c6", .centipawns(80)), ("g1f3 b8c6", .centipawns(35))]) == "a2a3")
        // In gewonnener Stellung unterscheidet sich die Gewinnchance kaum, obwohl eine ganze Figur dazwischen liegt.
        #expect(advice(Self.kingsPawns, [("a2a3 b8c6", .centipawns(1300)), ("g1f3 b8c6", .centipawns(950))]) == "a2a3")
    }

    @Test func mateStaysMate() {
        #expect(advice(Self.kingsPawns, [("a2a3 b8c6", .mate(9)), ("g1f3 b8c6", .centipawns(1000))]) == "a2a3")
        #expect(advice(Self.kingsPawns, [("a2a3 b8c6", .centipawns(-1000)), ("g1f3 b8c6", .mate(-4))]) == "a2a3")
    }

    @Test func withoutLines() {
        #expect(LocalCoach.advisable(PositionEvaluation(lines: []), in: ChessGame()).lines.isEmpty)
    }
}

@Suite struct LocalMistakeTests {
    private func talk(_ fen: String, _ move: String, best: String, reply: String,
                      _ before: Score = .centipawns(20), _ after: Score = .centipawns(-400)) -> LocalCoach.MistakeTalk {
        LocalCoach.mistake(MoveFacts(before: position(fen), move: line(move)[0], scoreBefore: before, scoreAfter: after,
                                     best: line(best), reply: line(reply))!)
    }

    @Test func pieceMovedIntoAttack() {
        let result = talk("4k3/8/2p5/8/8/2N5/3PP3/4K3 w - - 0 1", "c3d5", best: "c3e4", reply: "c6d5")
        #expect(result.problem.text == "Dein Springer steht dort ungedeckt. Dein Gegner kann ihn mit dem Bauern schlagen.")
        #expect(result.teaser == "Schau noch einmal auf deinen Springer.")
        #expect(result.better.text.contains("den Springer nach e4"))
        #expect(result.problem.annotation.arrows.map(\.tone) == [.bad])
        #expect(result.isConcrete)
    }

    @Test func attackedPieceLeftAlone() {
        let result = talk("4k3/7p/8/3p4/4N3/8/7P/4K3 w - - 0 1", "h2h3", best: "e4c5", reply: "d5e4")
        #expect(result.problem.text == "Dein Springer war schon angegriffen. Jetzt kann dein Gegner ihn mit dem Bauern schlagen.")
    }

    @Test func defenderLeft() {
        let result = talk("3rk3/8/8/8/3Q4/5N2/8/4K3 w - - 0 1", "f3h4", best: "d4d8", reply: "d8d4", .centipawns(900), .centipawns(-300))
        #expect(result.problem.text == "Dein Springer hat deine Dame gedeckt. Jetzt kann dein Gegner sie mit dem Turm schlagen.")
    }

    @Test func allowsFork() {
        let result = talk("4k3/7p/8/8/3n4/8/7P/R3K3 w - - 0 1", "h2h3", best: "e1d1", reply: "d4c2 e1d1 c2a1")
        #expect(result.problem.text == "Jetzt kann dein Gegner mit dem Springer König und Turm gleichzeitig angreifen. Nur eins davon lässt sich retten.")
    }

    @Test func mateAllowedAndMissed() {
        let allowed = talk("rnbqkbnr/pppp1ppp/8/4p3/8/5P2/PPPPP1PP/RNBQKBNR w KQkq - 0 2", "g2g4", best: "e2e4", reply: "d8h4", .centipawns(-60), .mate(-1))
        #expect(allowed.problem.text == "Jetzt kann dein Gegner sofort matt setzen.")
        let missed = talk("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", "a1b1", best: "a1a8", reply: "h7h6", .mate(1), .centipawns(300))
        #expect(missed.problem.text == "Du hattest ein Matt in einem Zug auf dem Brett.")
        #expect(missed.better.text.contains("den Turm nach a8"))
        #expect(missed.better.text.hasSuffix("hättest du sofort matt gesetzt."))
    }

    /// Der bessere Zug steht im Konjunktiv, denn gespielt wurde er nicht.
    @Test func alternativesAreHypothetical() {
        let voice = Voice(isPlayer: true)
        let kinds: [Purpose.Kind] = [
            .mate(in: 1), .mate(in: 3), .tactic(.wins(.queen, on: Square("d5")!, isImmediate: true)),
            .tactic(.fork(by: .knight, targets: [], wins: .rook)), .tactic(.promotes), .tactic(.mate(in: 2)), .recapture, .escapesCheck, .castles,
            .rescues(.knight), .guards(.knight), .check, .develops(.knight), .attacks(.rook, on: Square("a8")!, by: .pawn), .openFile, .trade(.bishop), .freePawn, .pawnTension, .center,
            .freesPassedPawn, .activatesKing, .activates(.bishop), .preventsMate, .keeps(.queen), .keepsCastling,
            .next(.init(move: line("d5b7")[0], text: "kurz rochieren")),
        ]
        for kind in kinds {
            for variant in 0..<2 {
                #expect(Purpose.missed(kind, voice, variant: variant).contains("hättest du"))
                #expect(Purpose.missed(kind, Voice(isPlayer: false), variant: variant).contains("hätte er"))
                #expect(!Purpose.achieved(kind, voice, variant: variant).contains("hätte"))
            }
        }
    }

    /// Ein Matt in 17 Zügen ist keine Nachricht, der verlorene Springer schon.
    @Test func distantMateIsNotMentioned() {
        let result = talk("4k3/8/2p5/8/8/2N5/3PP3/4K3 w - - 0 1", "c3d5", best: "c3e4", reply: "c6d5", .centipawns(20), .mate(-17))
        #expect(result.problem.text.hasPrefix("Dein Springer steht dort ungedeckt."))
    }

    @Test func missedCapture() {
        let result = talk("4k3/7p/8/3q4/8/8/7P/3RK3 w - - 0 1", "h2h3", best: "d1d5", reply: "d5e6", .centipawns(500), .centipawns(-500))
        // Der eigene Turm hängt danach nicht, also bleibt die verpasste Chance.
        #expect(result.problem.text == "Du hättest die Dame schlagen können.")
    }

    @Test func unclearMistakeStaysHonest() {
        let result = talk(ChessGame.standardFEN, "f2f3", best: "e2e4", reply: "e7e5", .centipawns(30), .centipawns(-150))
        #expect(!result.isConcrete)
        #expect(result.problem.text == "Damit steht jetzt dein Gegner besser.")
        // Ein Pfeil, den der Text nicht erklärt, verwirrt nur.
        #expect(result.problem.annotation == .none)
    }

    /// Ein Abtausch, den der Spieler begonnen hat, ist kein Figurenverlust.
    @Test func ownCaptureCountsAgainstTheLoss() {
        let result = talk("4k3/8/2p5/3n4/8/4N3/8/4K3 w - - 0 1", "e3d5", best: "e3f5", reply: "c6d5 e1d2", .centipawns(0), .centipawns(-160))
        #expect(!result.isConcrete)
    }

    @Test func nudgeOnlyWhenItMatters() {
        func deserves(_ before: Int, _ after: Int) -> Bool {
            MoveFacts(before: ChessGame(), move: line("f2f3")[0], scoreBefore: .centipawns(before), scoreAfter: .centipawns(after),
                      best: line("e2e4"), reply: [])!.deservesNudge
        }
        #expect(deserves(30, -150))
        #expect(!deserves(30, 0))
        #expect(!deserves(1000, 600))
        #expect(!deserves(-900, -1000))
    }
}

@Suite struct LocalReportTests {
    /// 1. e4 d5 2. Dg4 Lxg4
    private func review() throws -> (GameReview, ChessGame) {
        let game = try ChessGame(moves: line("e2e4 d7d5 d1g4 c8g4"))
        func move(_ ply: Int, _ san: String, _ before: Int, _ after: Int, _ judgement: MoveJudgement, _ best: [String]) -> ReviewedMove {
            let side: Side = ply % 2 == 0 ? .white : .black, sign = side == .white ? 1 : -1
            let win = { WinProbability.percent(for: .centipawns($0 * sign)) }
            return ReviewedMove(ply: ply, side: side, san: san, move: game.moves[ply].move, scoreBefore: .centipawns(before), scoreAfter: .centipawns(after),
                                winBefore: win(before), winAfter: win(after), judgement: judgement, bestMove: nil, bestLine: best)
        }
        return (GameReview(moves: [
            move(0, "e4", 30, 30, .best, ["e4", "e5"]), move(1, "d5", 30, 60, .good, ["e5"]),
            move(2, "Qg4", 60, -900, .blunder, ["exd5", "Qxd5"]), move(3, "Bxg4", -900, -900, .best, ["Bxg4", "f3"]),
        ], accuracyWhite: 50, accuracyBlack: 95), game)
    }

    @Test func commentFitsPlayerAndOpponent() throws {
        let (review, game) = try review()
        func text(_ ply: Int, _ player: Side = .white) -> String { LocalCoach.comment(on: ply, of: review, in: game, player: player).text }
        #expect(text(0).hasSuffix("hast du mehr Raum im Zentrum gewonnen."))
        #expect(text(2) == "Deine Dame steht dort ungedeckt. Dein Gegner kann sie mit dem Läufer schlagen.")
        #expect(text(2, .black) == "Seine Dame steht dort ungedeckt. Du kannst sie mit dem Läufer schlagen.")
        #expect(text(3).hasSuffix("hat dein Gegner deine Dame gewonnen."))
        #expect(text(3, .black).hasSuffix("hast du die Dame gewonnen."))
        #expect(text(9).isEmpty)
    }

    /// Wie es weiterginge, mit Grund, und ob es so kam. Nach dem letzten Zug gibt es nichts mehr zu sagen.
    @Test func replySaysWhatComesNext() throws {
        let (review, game) = try review()
        func reply(_ ply: Int, _ player: Side = .white) -> CoachMessage? { LocalCoach.reply(on: ply, of: review, in: game, player: player) }
        #expect(reply(0)?.text == "Am stärksten ist für deinen Gegner jetzt, den Bauern nach e5 zu ziehen. Das nimmt Raum im Zentrum.")
        #expect(reply(0)?.annotation.arrows.map(\.tone) == [.bad])
        #expect(reply(0, .black)?.text == "Am stärksten ist jetzt, den Bauern nach e5 zu ziehen. Das nimmt Raum im Zentrum.")
        #expect(reply(1)?.text.hasPrefix("Am stärksten ist jetzt, mit deinem Bauern den Bauern auf d5 zu schlagen. ") == true)
        #expect(reply(1)?.annotation.arrows.map(\.tone) == [.good])
        #expect(reply(2) == nil && reply(2, .black) == nil, "Dass die Dame zu schlagen ist, steht schon im ersten Text")
        #expect(reply(3) == nil && reply(9) == nil)
    }

    /// Ein schwacher Zug des Gegners: Erst steht da, wem er nützt. „Damit stehst du besser“ läse sich wie Lob für einen eigenen Zug.
    @Test(arguments: [(30, -150, "Jetzt stehst du besser."), (-150, -300, "Dein Vorsprung wird noch größer."), (150, 0, "Für dich ist wieder mehr drin.")])
    func opponentsMistakeHelpsYou(before: Int, after: Int, rest: String) throws {
        let game = try ChessGame(moves: line("a2a3"))
        let win = { WinProbability.percent(for: .centipawns($0)) }
        let move = ReviewedMove(ply: 0, side: .white, san: "a3", move: game.moves[0].move, scoreBefore: .centipawns(before), scoreAfter: .centipawns(after),
                                winBefore: win(before), winAfter: win(after), judgement: .mistake, bestMove: nil, bestLine: [])
        let review = GameReview(moves: [move], accuracyWhite: 50, accuracyBlack: 50)
        #expect(LocalCoach.comment(on: 0, of: review, in: game, player: .black).text == "Das hilft dir: \(rest)")
    }

    /// Ein guter Zug, zu dem es einen etwas besseren gab: „Besser“ steht nie ohne den Grund, der Zug selbst bleibt der Antwort auf die Frage vorbehalten.
    @Test(arguments: [("a2a3", "e2e4", ["e4", "e5"], "gewonnen."), ("e2e4", "d2d4", ["d4", "d5"], "zeigt sich erst einige Züge später.")])
    func refinementSaysWhy(played: String, best: String, bestLine: [String], reason: String) throws {
        let game = try ChessGame(moves: line(played))
        let move = ReviewedMove(ply: 0, side: .white, san: String(played.suffix(2)), move: game.moves[0].move, scoreBefore: .centipawns(30), scoreAfter: .centipawns(5),
                                winBefore: 53, winAfter: 50.5, judgement: .good, bestMove: line(best)[0], bestLine: bestLine)
        let review = GameReview(moves: [move], accuracyWhite: 90, accuracyBlack: 90)
        let text = try #require(LocalCoach.report(for: game, review: review, player: .white).moments.first).message.text
        #expect(text.contains("Ein anderer Zug wäre aber noch etwas besser gewesen. "))
        #expect(text.hasSuffix(reason))
        #expect(!text.contains(String(best.suffix(2))))
        let comment = LocalCoach.comment(on: 0, of: review, in: game, player: .white).text
        #expect(comment.contains("Noch etwas besser wäre es gewesen, ") && comment.contains(String(best.suffix(2))))
        #expect(!(text + comment).contains("genau"))
    }

    /// Drei schwache Züge ohne greifbares Motiv in ähnlicher Lage: gleiche Aussage, aber nie zweimal derselbe Satz.
    @Test(arguments: [(-150, -250), (-20, -200), (500, 250), (20, -80)]) func highlightsInARowSoundDifferent(before: Int, after: Int) throws {
        let game = try ChessGame(moves: line("a2a3 a7a6 b2b3 b7b6 h2h3 h7h6"))
        let moves = game.moves.enumerated().map { ply, move in
            let isOwn = ply % 2 == 0, scores = isOwn ? (before, after) : (after, before)
            let win = { (score: Int) in WinProbability.percent(for: .centipawns(isOwn ? score : -score)) }
            return ReviewedMove(ply: ply, side: move.side, san: move.san, move: move.move, scoreBefore: .centipawns(scores.0), scoreAfter: .centipawns(scores.1),
                                winBefore: win(scores.0), winAfter: win(scores.1), judgement: isOwn ? .inaccuracy : .best, bestMove: nil, bestLine: [])
        }
        let review = GameReview(moves: moves, accuracyWhite: 50, accuracyBlack: 90)
        let texts = LocalCoach.report(for: game, review: review, player: .white).moments.map(\.message.text)
        #expect(texts.count == 3 && Set(texts).count == 3, "\(texts)")
        // Vor einer Aufgabe steht derselbe Satz wie nach ihr und beim Zurückblättern.
        #expect([0, 2, 4].map { LocalCoach.flaw(of: $0, in: review, game: game) } == texts)
        #expect([0, 2, 4].map { LocalCoach.comment(on: $0, of: review, in: game, player: .white).text } == texts)
        #expect(texts.allSatisfy { !MoveText.hasNotation($0) })
    }

    /// Fazit, Überschriften und Übung stehen ohne Brett da.
    @Test func reportIsReadableWithoutBoard() throws {
        let (review, game) = try review()
        let report = LocalCoach.report(for: game, review: review, player: .white)
        #expect(report.moments.map(\.ply) == review.highlights(for: .white).map(\.ply))
        #expect(report.moments.contains { $0.title == "Dame verloren" })
        #expect(!MoveText.hasNotation(([report.summary, report.training] + report.moments.map(\.title)).joined(separator: " ")))
        #expect(report.training.contains("angegriffen"))
    }
}

@Suite struct NotationTests {
    /// Für die zwei Zeilen unter dem Zug in der vollständigen Analyse: nur ganze Sätze, der erste immer.
    @Test func openingKeepsWholeSentences() {
        let text = "Damit entwickelst du eine Figur. Sie greift den Bauern auf e5 an.\n\nNoch etwas besser wäre es gewesen, gleich zu rochieren."
        #expect(CoachText.opening(text) == "Damit entwickelst du eine Figur. Sie greift den Bauern auf e5 an.")
        #expect(CoachText.opening(text, limit: 10) == "Damit entwickelst du eine Figur.")
        #expect(CoachText.opening("") == "")
    }

    @Test func squaresInText() {
        #expect(MoveText.squares(in: "Springer nach f3, dann Dxd8 und g1f3.") == Set(["f3", "d8", "g1"].compactMap(Square.init)))
        #expect(MoveText.squares(in: "Lob1 und a12 sind keine Felder").isEmpty)
        #expect(!MoveText.hasNotation("Du hast 60 Prozent genau gespielt."))
    }

    @Test func declension() {
        #expect(German.own("dein", .pawn, .accusative) == "deinen Bauern")
        #expect(German.own("sein", .queen, .dative) == "seiner Dame")
        #expect(German.the(.bishop, .dative) == "dem Läufer")
        #expect(German.list(["König", "Dame", "Turm"]) == "König, Dame und Turm")
    }
}
