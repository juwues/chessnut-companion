import ChessDomain
import EngineKit
import Testing
@testable import Analysis

/// Kurzform: Einstufung und Gewinnchance der ziehenden Seite vor und nach dem Zug.
private func moves(_ list: [(MoveJudgement, Double, Double)], gaps: [Int: Double] = [:], uci: [Int: String] = [:]) -> [ReviewedMove] {
    list.enumerated().map { ply, entry in
        ReviewedMove(ply: ply, side: ply % 2 == 0 ? .white : .black, san: "", move: ChessMove(uci: uci[ply] ?? (ply % 2 == 0 ? "a2a3" : "h7h6"))!,
                     scoreBefore: .centipawns(0), scoreAfter: .centipawns(0), winBefore: entry.1, winAfter: entry.2,
                     judgement: entry.0, bestMove: nil, bestLine: [], alternativeLoss: gaps[ply])
    }
}

private func review(_ moves: [ReviewedMove]) -> GameReview { GameReview(moves: moves, accuracyWhite: 80, accuracyBlack: 60) }

@Suite struct HighlightTests {
    @Test func kindsInGameOrder() {
        let review = review(moves([
            (.best, 50, 50), (.blunder, 50, 20),
            (.mistake, 80, 65), (.good, 35, 35),
            (.best, 65, 65), (.good, 35, 35),
            (.blunder, 65, 30),
        ], gaps: [0: 1, 4: 25]))
        #expect(review.highlights(for: .white) == [
            Highlight(ply: 2, kind: .missedChance), Highlight(ply: 4, kind: .strength), Highlight(ply: 6, kind: .mistake),
        ])
        #expect(review.highlights(for: .black).map(\.ply) == [1])
    }

    /// Zurückschlagen ist selbstverständlich, auch wenn alles andere verliert.
    @Test func recaptureIsNoStrength() {
        let list = moves([(.good, 50, 50), (.best, 50, 50)], gaps: [1: 40], uci: [0: "d4e5", 1: "d6e5"])
        #expect(review(list).highlights(for: .black).isEmpty)
    }

    @Test func limitKeepsBiggestLossesAndRoomForStrengths() {
        var list: [(MoveJudgement, Double, Double)] = []
        for loss in [6.0, 30, 12, 25, 18, 40, 20] { list += [(.mistake, 60, 60 - loss), (.best, 50, 50)] }
        list.append((.best, 50, 50))
        let found = review(moves(list, gaps: [14: 20])).highlights(for: .white, limit: 4)
        #expect(found.map(\.ply) == [2, 6, 10, 14])
        #expect(review(moves(list)).highlights(for: .white, limit: 0).isEmpty)
    }

    /// Eine saubere Partie soll trotzdem etwas zu zeigen haben, aber nichts Erfundenes.
    @Test func cleanGameFallsBackToRefinements() {
        let list = moves([(.good, 60, 56.5), (.best, 50, 50), (.good, 60, 59.5), (.best, 50, 50)])
        #expect(review(list).highlights(for: .white) == [Highlight(ply: 0, kind: .refinement)])
        #expect(review(list).highlights(for: .black).isEmpty)
    }

    /// Ungenauigkeiten sind keine Fehler und füllen höchstens auf vier Stellen auf.
    @Test func inaccuraciesOnlyFillUp() {
        var list: [(MoveJudgement, Double, Double)] = []
        for loss in [20.0, 6, 7, 8, 9, 5] { list += [(loss > 10 ? .blunder : .inaccuracy, 60, 60 - loss), (.best, 50, 50)] }
        #expect(review(moves(list)).highlights(for: .white) == [
            Highlight(ply: 0, kind: .mistake), Highlight(ply: 4, kind: .refinement),
            Highlight(ply: 6, kind: .refinement), Highlight(ply: 8, kind: .refinement),
        ])
    }

    @Test func lostPositionTeachesNothing() {
        #expect(review(moves([(.mistake, 4, 0)])).highlights(for: .white).isEmpty)
    }

    @Test func winChancesFromBothSides() {
        let review = review(moves([(.good, 50, 45), (.good, 55, 40)]))
        #expect(review.winChances(for: .white) == [50, 45, 60])
        #expect(review.winChances(for: .black) == [50, 55, 40])
    }
}

@Suite struct AlternativeLossTests {
    @Test func gapToSecondLine() async throws {
        let analyzer = TwoLineAnalyzer()
        let game = try ChessGame(moves: [ChessMove(uci: "e2e4")!])
        let result = try await GameReviewer(analyzer: analyzer, predictor: nil).review(game, playerElo: 1000) { _ in }
        let gap = try #require(result.moves[0].alternativeLoss)
        #expect(abs(gap - (WinProbability.percent(for: .centipawns(200)) - 50)) < 0.001)
    }
}

/// Eine reine Zeitgrenze macht die Einstufung vom Gerät abhängig.
@Suite struct ReviewLimitTests {
    @Test func searchesByNodesWithTimeAsBrake() async throws {
        let analyzer = LimitRecorder()
        _ = try await GameReviewer(analyzer: analyzer, predictor: nil).review(ChessGame(moves: [ChessMove(uci: "e2e4")!]), playerElo: 1000) { _ in }
        let limit = try #require(await analyzer.limit)
        #expect((limit.nodes ?? 0) >= 100_000 && limit.moveTimeMilliseconds != nil)
    }
}

private actor LimitRecorder: PositionAnalyzer {
    private(set) var limit: SearchLimit?
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        self.limit = limit
        return PositionEvaluation(lines: [EngineLine(score: .centipawns(0), pv: [], depth: 1)])
    }
}

private struct TwoLineAnalyzer: PositionAnalyzer {
    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        PositionEvaluation(lines: [EngineLine(score: .centipawns(200), pv: ["e2e4"], depth: 1), EngineLine(score: .centipawns(0), pv: ["d2d4"], depth: 1)])
    }
}

@Suite struct SideStatsTests {
    @Test func countsAndChances() {
        let review = review(moves([
            (.best, 50, 50), (.blunder, 50, 20),
            (.good, 80, 78), (.mistake, 22, 10),
            (.mistake, 90, 75), (.best, 25, 25),
            (.inaccuracy, 75, 69), (.blunder, 31, 5),
        ]))
        let white = review.stats(for: .white)
        #expect(white.accuracy == 80)
        #expect(white.moves == 4)
        #expect(white.bestMoves == 1)
        #expect(white.errors == 1)
        #expect(white.inaccuracies == 1)
        // Der letzte Patzer von Schwarz blieb ohne Antwort und zählt deshalb nicht als Chance.
        #expect(white.chances == 2)
        #expect(white.chancesUsed == 1)
        #expect(review.stats(for: .black).errors == 3)
    }

    /// Die Tabelle zählt nur Fehler, über die der Coach auch spricht.
    @Test func lostPositionHasNoErrors() {
        let review = review(moves([(.blunder, 3, 0), (.best, 100, 100)]))
        #expect(review.stats(for: .white).errors == 0)
        #expect(review.highlights(for: .white).isEmpty)
    }
}

@Suite struct VerdictTests {
    /// `wins`: Gewinnchance von Weiß nach jedem Halbzug, ausgehend von 50.
    private func verdict(_ wins: [Double], _ outcome: GameOutcome?, player: Side = .white) throws -> Verdict {
        let (review, game) = try played(wins, outcome)
        return review.verdict(for: player, in: game)
    }

    private func shared(_ wins: [Double], _ outcome: GameOutcome?) throws -> Verdict {
        let (review, game) = try played(wins, outcome)
        return review.verdict(in: game) { $0 == .white ? "Weiß" : "Schwarz" }
    }

    private func played(_ wins: [Double], _ outcome: GameOutcome?) throws -> (GameReview, ChessGame) {
        var game = ChessGame()
        let shuffle = ["g1f3", "g8f6", "f3g1", "f6g8", "b1c3", "b8c6", "c3b1", "c6b8"]
        var list: [ReviewedMove] = []
        var before = 50.0
        for (ply, after) in wins.enumerated() {
            let white = ply % 2 == 0
            let move = ChessMove(uci: shuffle[ply])!
            try game.play(move)
            let (old, new) = white ? (before, after) : (100 - before, 100 - after)
            let judgement: MoveJudgement = old - new >= 15 ? .blunder : old - new >= 10 ? .mistake : .good
            list.append(ReviewedMove(ply: ply, side: white ? .white : .black, san: "", move: move, scoreBefore: .centipawns(0),
                                     scoreAfter: .centipawns(0), winBefore: old, winAfter: new, judgement: judgement, bestMove: nil, bestLine: []))
            before = after
        }
        game.restore(outcome: outcome)
        return (review(list), game)
    }

    /// Wo wenig Platz ist, steht nur der Verlauf. Er muss für sich allein stimmen.
    @Test func courseBeginsTheText() throws {
        let verdict = try verdict([52, 50, 20, 18, 10], .win(.black, .resignation))
        #expect(verdict.course.hasPrefix("Die Partie war offen") && verdict.course.hasSuffix("gekippt ist."))
        #expect(verdict.text.hasPrefix(verdict.course + " ") && verdict.text.count > verdict.course.count + 1)
    }

    @Test func storyFollowsTheGame() throws {
        let win = GameOutcome.win(.white, .resignation), loss = GameOutcome.win(.black, .resignation)
        #expect(try verdict([55, 60, 62, 75, 80], win).story == .steadyWin)
        #expect(try verdict([15, 18, 16, 80, 85], win).story == .comeback)
        #expect(try verdict([52, 85, 30, 20, 15], loss).story == .gaveAwayWin)
        #expect(try verdict([52, 50, 20, 18, 10], loss).story == .oneMistake)
        #expect(try verdict([45, 43, 36, 34, 26, 24], loss).story == .outplayed)
        #expect(try verdict([52, 60, 80, 78], loss).story == .resignedEarly)
        #expect(try verdict([52, 60, 80, 78], .win(.black, .timeout)).story == .lostOnTime)
        #expect(try verdict([52, 60, 80, 78], .win(.black, .timeout), player: .black).story == .winOnTime)
        #expect(try verdict([52, 50, 52, 50], .draw(.agreement)).story == .evenDraw)
        #expect(try verdict([52, 85, 50], .draw(.agreement)).story == .missedWinDraw)
        #expect(try verdict([15, 12, 14, 50], .draw(.agreement)).story == .savedDraw)
        // Die andere Seite gibt auf, obwohl sie noch gut steht: weder souverän noch knapp gewonnen.
        #expect(try verdict([52, 50, 52, 30], win).story == .winByEarlyResignation)
        #expect(try verdict([52, 20, 22, 60], win).story == .winByEarlyResignation)
        #expect(try verdict([52, 60, 80, 78], loss, player: .black).story == .winByEarlyResignation)
        #expect(try verdict([52, 50, 52, 30], .win(.white, .checkmate)).story != .winByEarlyResignation)
        // Dieselbe Partie aus Sicht von Schwarz.
        #expect(try verdict([52, 85, 30, 20, 15], loss, player: .black).story == .comeback)
    }

    /// Aus dem Brettspeicher kommt kein Ergebnis mit. Dann zählt die Schlussstellung, und niemand hat „remis“ gespielt.
    @Test func openResult() throws {
        #expect(try verdict([52, 85, 80, 78], nil).story == .openBetter)
        #expect(try verdict([52, 85, 80, 78], nil, player: .black).story == .openWorse)
        #expect(try verdict([52, 85, 45, 50], nil).story == .openEven)
    }

    /// Zu zweit lesen beide dasselbe Fazit: kein „du“, kein „dein Gegner“, und wer gemeint ist, steht da.
    @Test func twoPlayersShareOneVerdict() throws {
        let win = GameOutcome.win(.white, .checkmate), loss = GameOutcome.win(.black, .checkmate), draw = GameOutcome.draw(.agreement)
        #expect(try shared([52, 85, 30, 20, 15], loss).text.hasPrefix("Weiß stand zwischendurch klar besser. Der Vorteil ging schon in der Eröffnung verloren."))
        #expect(try shared([52, 50, 20, 18, 10], loss).text.hasPrefix("Die Partie war offen, bis sie schon in der Eröffnung durch einen einzigen Zug von Weiß gekippt ist."))
        #expect(try shared([45, 43, 36, 34, 26, 24], loss).text.hasPrefix("Es lag nicht an einem einzelnen Zug. Schwarz kam nach und nach in Vorteil."))
        #expect(try shared([45, 36, 38, 45, 55, 66, 74], win).story == .closeWin)
        #expect(try shared([52, 60, 80, 78], .win(.black, .resignation)).text.hasPrefix("In der Schlussstellung war für Weiß noch etwas drin."))
        #expect(try shared([52, 15, 50], draw).text.hasPrefix("Schwarz stand zwischendurch klar besser."))
        #expect(try shared([52, 85, 15, 50], draw).text.hasPrefix("Beide standen zwischendurch klar besser"))
        #expect(try shared([52, 50, 52, 50], draw).story == .evenDraw)
        #expect(try shared([52, 85, 80, 78], nil).title == "Weiß stand am Ende besser")
        #expect(try shared([52, 15, 20, 22], nil).title == "Schwarz stand am Ende besser")
        #expect(try shared([52, 85, 45, 50], nil).story == .openEven)
    }

    /// Nennt die Partienliste einen Wendepunkt, darf das Fazit keinen ausschließen, und umgekehrt (`DecisiveMoment` fragt den Verlierer).
    @Test func sharedVerdictAgreesWithTheLoser() throws {
        for wins in [[55.0, 60, 62, 75, 80], [15, 18, 16, 80, 85], [52, 85, 30, 20, 15], [52, 50, 20, 18, 10], [45, 43, 36, 34, 26, 24], [45, 36, 38, 45, 55, 66, 74]] {
            for winner in Side.allCases {
                let both = try shared(wins, .win(winner, .checkmate)).story, loser = try verdict(wins, .win(winner, .checkmate), player: winner.opposite).story
                #expect(both == loser || both == .closeWin && loser == .outplayed)
            }
        }
    }

    /// „Genauer gespielt“ versteht nur, wer die Messgröße der Engine kennt.
    @Test func comparisonInPlainWords() throws {
        let texts = try [[52.0, 50, 20, 18, 10], [45, 43, 36, 34, 26, 24]].flatMap { wins in
            try Side.allCases.map { try verdict(wins, .win(.black, .checkmate), player: $0).text }
        }
        #expect(texts.contains { $0.contains("Züge") })
        #expect(!texts.contains { $0.contains("genau") })
    }

    /// Das Fazit steht ohne Brett da: keine Felder, keine Kürzel, keine Zugnummern.
    @Test func textNeedsNoBoard() throws {
        for outcome in [GameOutcome.win(.white, .checkmate), .win(.black, .checkmate), .win(.white, .resignation), .win(.black, .resignation), .draw(.stalemate), nil] {
            for wins in [[55.0, 60, 62, 75, 80], [15, 18, 16, 80, 85], [52, 85, 30, 20, 15], [52, 50, 20, 18, 10], [45, 43, 36, 34, 26, 24], [50, 50]] {
                let both = try shared(wins, outcome)
                #expect("\(both.title) \(both.text)".firstMatch(of: /\b([Dd](u|ein\w*|ir|ich)|[Ee]u(ch|re?\w*))\b/) == nil, "\(both.title) \(both.text)")
                for verdict in try Side.allCases.map({ try verdict(wins, outcome, player: $0) }) + [both] {
                    #expect(!verdict.title.isEmpty && !verdict.text.isEmpty)
                    // Das Ergebnis steht auf der Seite schon darüber, die Überschrift erzählt den Verlauf.
                    #expect(verdict.title.firstMatch(of: /[Gg]ewonnen|[Vv]erloren|Remis/) == nil, "\(verdict.title)")
                    #expect(verdict.text.firstMatch(of: /[a-h][1-8]|\d/) == nil, "\(verdict.text)")
                }
            }
        }
    }
}
