import ChessDomain
import EngineKit

/// Was der Coach nachrechnet, bevor er einen Zug empfiehlt. Die beste Variante zeigt nur die beste Antwort des Gegners.
/// Ein Mensch sieht aber zuerst das Zurückschlagen, und genau dazu schweigt sie.
public struct Study: Sendable {
    /// Eine Antwort des Gegners und wie es danach weitergeht. `score` aus Sicht des Spielers.
    struct Answer: Sendable { var move: ChessMove; var line: [ChessMove]; var score: Score }

    /// Beste Antwort auf den besten Zug und wie es danach weitergeht, schon gerechnet.
    private var expected: (line: [ChessMove], score: Score)?
    /// Beste Variante. Hält der erste Fund genauerer Rechnung nicht stand, steht hier der bessere.
    var best: [ChessMove]
    var bestScore: Score
    /// Antwort auf den gespielten Zug, tiefer gerechnet. Leer bei einem Tipp.
    var reply: [ChessMove] = []
    /// Der Gegner schlägt die Figur, die der beste Zug gerade hingestellt hat.
    var retaliation: Answer?
    /// Dieselbe Antwort, die den gespielten Zug bestraft, nach dem besten Zug.
    var retry: Answer?

    init(best: [ChessMove], bestScore: Score, reply: [ChessMove] = [], retaliation: Answer? = nil, retry: Answer? = nil) {
        self.best = best; self.bestScore = bestScore; self.reply = reply; self.retaliation = retaliation; self.retry = retry
    }

    /// Ohne nachzurechnen: nur, was die Prüfung des Zugs schon ergeben hat.
    public init(_ facts: MoveFacts) { self.init(best: facts.best, bestScore: facts.scoreBefore, reply: facts.reply) }

    /// Der Zug, zu dem die Nachrechnung rät.
    public var move: ChessMove? { best.first }

    /// Hält der erste Fund nicht stand, steht der bessere vorn.
    public func checked(_ evaluation: PositionEvaluation) -> PositionEvaluation {
        guard best.first?.uci != evaluation.best?.pv.first else { return evaluation }
        var result = evaluation
        result.lines.insert(EngineLine(score: bestScore, pv: best.map(\.uci), depth: 0), at: 0)
        return result
    }

    /// Stellung, nachdem der Gegner die angebotene Figur geschlagen hat.
    public func retaliated(in game: ChessGame) -> Placement? {
        guard var next = ChessGame(fen: game.fen), let first = best.first, let retaliation,
              (try? next.play(first)) != nil, (try? next.play(retaliation.move)) != nil else { return nil }
        return next.placement
    }

    // MARK: - Rechnen

    private static let quick = SearchLimit(moveTimeMilliseconds: 300, nodes: 100_000)
    private static let normal = SearchLimit(moveTimeMilliseconds: 500, nodes: 200_000)
    /// Nur im Zweifel, siehe `verified`.
    private static let deep = SearchLimit(moveTimeMilliseconds: 800, nodes: 450_000)
    /// So viel schlechter (in Hundertstelbauern) darf der beste Zug nach dem Ausführen aussehen, bevor der Coach noch einmal sucht.
    /// Gemessen an 135 Meldungen: trifft vier davon.
    private static let doubt = 70

    public static func of(_ evaluation: PositionEvaluation, in game: ChessGame, engine: some PositionAnalyzer) async -> Study? {
        guard let line = evaluation.best else { return nil }
        return await study(line.pv.compactMap(ChessMove.init(uci:)), line.score, in: game, reply: nil, engine)
    }

    public static func of(_ facts: MoveFacts, engine: some PositionAnalyzer) async -> Study? {
        await study(facts.best, facts.scoreBefore, in: facts.before, reply: facts, engine)
    }

    private static func study(_ best: [ChessMove], _ score: Score, in game: ChessGame, reply facts: MoveFacts?, _ engine: some PositionAnalyzer) async -> Study? {
        guard let checked = await verified(best, score, in: game, engine), let first = checked.best.first else { return nil }
        var result = checked
        if let facts {
            let deeper = await answer(in: facts.after, normal, engine)
            // Steht die gezogene Figur zum Schlagen da, ist das die Antwort, die der Spieler selbst sieht, auch wenn ein anderer Zug noch stärker wäre.
            let isPlain = facts.reply.first?.to == facts.move.to && deeper?.line.first?.to != facts.move.to
            result.reply = isPlain ? facts.reply : deeper?.line ?? facts.reply
        }
        var next = game
        guard (try? next.play(first)) != nil else { return result }
        if let capture = natural(first, in: game, after: next) {
            result.retaliation = await answer(capture, in: next, known: result.expected, normal, engine)
        }
        if let idea = result.reply.first, idea != result.retaliation?.move, first != facts?.move, next.isLegal(idea) {
            result.retry = await answer(idea, in: next, known: result.expected, quick, engine)
        }
        return result
    }

    /// Sieht der beste Zug nach dem Ausführen deutlich schlechter aus als davor, war die erste Suche zu flach.
    private static func verified(_ best: [ChessMove], _ score: Score, in game: ChessGame, _ engine: some PositionAnalyzer) async -> Study? {
        guard let first = best.first, var next = ChessGame(fen: game.fen), (try? next.play(first)) != nil else { return nil }
        guard !next.isOver, let after = await answer(in: next, normal, engine) else { return Study(best: best, bestScore: score) }
        if value(score) - value(after.score.negated) > doubt, let line = await answer(in: game, deep, engine), let found = line.line.first {
            var study = Study(best: line.line, bestScore: line.score)
            if found == first { study.expected = after }
            return study
        }
        // Eine kurze Variante belegt nichts, die Fortsetzung ist ohnehin gerade gerechnet.
        var study = Study(best: best.count < 5 && after.line.count + 1 > best.count ? [first] + after.line : best, bestScore: score)
        study.expected = after
        return study
    }

    private static func value(_ score: Score) -> Int {
        switch score {
        case .centipawns(let value): min(max(value, -1500), 1500)
        case .mate(let count): count > 0 ? 1500 : -1500
        }
    }

    private static func answer(in game: ChessGame, _ limit: SearchLimit, _ engine: some PositionAnalyzer) async -> (line: [ChessMove], score: Score)? {
        guard !game.isOver, let line = try? await engine.evaluate(EnginePosition(game), limit: limit, multiPV: 1).best, !line.pv.isEmpty else { return nil }
        return (line.pv.compactMap(ChessMove.init(uci:)), line.score)
    }

    private static func answer(_ move: ChessMove, in game: ChessGame, known: (line: [ChessMove], score: Score)?, _ limit: SearchLimit, _ engine: some PositionAnalyzer) async -> Answer? {
        // Schlägt der Gegner ohnehin am besten zurück, ist die Antwort schon gerechnet.
        if let known, known.line.first == move, known.line.count > 4 { return Answer(move: move, line: Array(known.line.dropFirst()), score: known.score.negated) }
        var next = game
        guard (try? next.play(move)) != nil, let found = await answer(in: next, limit, engine) else { return nil }
        return Answer(move: move, line: found.line, score: found.score)
    }

    /// Das Zurückschlagen, das ein Mensch zuerst sieht: mit der billigsten Figur. `nil`, wenn der Zug gar nicht nach Verlust aussieht.
    static func natural(_ move: ChessMove, in game: ChessGame, after: ChessGame) -> ChessMove? {
        let before = game.placement, board = after.placement
        guard let piece = before[move.from], piece.kind != .king else { return nil }
        func price(_ move: ChessMove) -> Int { board[move.from].map { $0.kind == .king ? 100 : Motif.value($0.kind) } ?? 100 }
        guard let capture = after.legalMoves.filter({ $0.to == move.to }).min(by: { (price($0), $0.uci) < (price($1), $1.uci) }) else { return nil }
        let given = Motif.value(piece.kind) - (before[move.to].map { Motif.value($0.kind) } ?? 0)
        guard given >= 2 else { return nil }
        // Sichtbar gedeckt: Dann rechnet jeder den einfachen Rücktausch mit. Die Dame herzugeben sieht trotzdem falsch aus.
        let isBacked = !Attacks.attackers(of: move.to, by: piece.side, in: board).isEmpty
        return isBacked && piece.kind != .queen && given - price(capture) < 2 ? nil : capture
    }
}
