import ChessDomain
import EngineKit

/// Analysiert eine ganze Partie, jede Stellung genau einmal.
public struct GameReviewer: Sendable {
    private let analyzer: any PositionAnalyzer
    private let predictor: (any HumanMovePredictor)?
    private let limit: SearchLimit
    private let multiPV: Int

    /// Knoten statt fester Zeit, damit die Einstufung nicht vom Tempo des Geräts abhängt: Bei wenigen tausend
    /// Knoten galt in der Opernpartie das Läuferopfer vor dem Matt als Patzer. Die Zeit ist nur die Notbremse.
    public static let defaultLimit = SearchLimit(moveTimeMilliseconds: 1000, nodes: 150_000)

    public init(analyzer: any PositionAnalyzer, predictor: (any HumanMovePredictor)?,
                limit: SearchLimit = GameReviewer.defaultLimit, multiPV: Int = 2) {
        self.analyzer = analyzer
        self.predictor = predictor
        self.limit = limit
        self.multiPV = multiPV
    }

    /// `ReviewedMove.scoreBefore/After` aus Sicht von Weiß. Ein gesetztes Matt steht dort als
    /// `.mate(1)` (Weiß gewinnt) bzw. `.mate(-1)`, weil `.mate(0)` die Seite nicht erkennen ließe.
    public func review(_ game: ChessGame, playerElo: Int,
                       progress: @Sendable (Double) -> Void) async throws -> GameReview {
        guard var replay = ChessGame(fen: game.startFEN) else { throw ChessGameError.illegalMove(game.startFEN) }
        let startSide = replay.sideToMove
        let total = game.moves.count
        var games = [replay]
        for played in game.moves {
            try replay.play(played.move)
            games.append(replay)
        }

        var evaluations: [PositionEvaluation] = []
        for ply in 0...total {
            try Task.checkCancellation()
            // Die Endstellung folgt aus den Regeln; dort braucht es keine Engine.
            if ply == total, let score = Self.terminalScore(game) {
                evaluations.append(PositionEvaluation(lines: [EngineLine(score: score, pv: [], depth: 0)]))
            } else {
                let position = EnginePosition(startFEN: game.startFEN, moves: Array(game.uciMoves.prefix(ply)))
                evaluations.append(try await analyzer.evaluate(position, limit: limit, multiPV: multiPV))
            }
            progress(Double(ply + 1) / Double(total + 1))
        }

        var whiteScores: [Score] = []
        for (ply, evaluation) in evaluations.enumerated() {
            guard let score = evaluation.best?.score else { throw EngineError.failed("Keine Bewertung") }
            let side = games[ply].sideToMove
            if score == .mate(0) {
                whiteScores.append(.mate(side == .white ? -1 : 1))
            } else {
                whiteScores.append(side == .white ? score : score.negated)
            }
        }
        let whiteWins = whiteScores.map(WinProbability.percent(for:))

        var moves: [ReviewedMove] = []
        for (ply, played) in game.moves.enumerated() {
            try Task.checkCancellation()
            let side = played.side
            let white = side == .white
            let best = evaluations[ply].best
            let bestMove = best?.pv.first.flatMap(ChessMove.init(uci:))
            let onlyMove = games[ply].legalMoves.count == 1
            let (before, after) = (whiteScores[ply], whiteScores[ply + 1])
            var likelihood: Double?
            if let predictor {
                let position = EnginePosition(startFEN: game.startFEN, moves: Array(game.uciMoves.prefix(ply)))
                // Maia ist nur Beiwerk: Ein Ausfall darf die Auswertung nicht verhindern.
                if let probabilities = try? await predictor.probabilities(for: position, elo: playerElo),
                   !probabilities.isEmpty {
                    likelihood = probabilities[played.move] ?? 0
                }
            }
            moves.append(ReviewedMove(
                ply: ply, side: side, san: played.san, move: played.move,
                scoreBefore: before, scoreAfter: after,
                winBefore: white ? whiteWins[ply] : 100 - whiteWins[ply],
                winAfter: white ? whiteWins[ply + 1] : 100 - whiteWins[ply + 1],
                judgement: MoveClassifier.judgement(
                    before: white ? before : before.negated, after: white ? after : after.negated,
                    isBest: onlyMove || bestMove == played.move),
                bestMove: bestMove,
                bestLine: games[ply].san(forLine: best?.pv ?? []),
                humanLikelihood: likelihood,
                alternativeLoss: Self.alternativeLoss(evaluations[ply])
            ))
        }
        let accuracy = Accuracy.game(whiteWinPercents: whiteWins, startSide: startSide)
        return GameReview(moves: moves, accuracyWhite: accuracy.white, accuracyBlack: accuracy.black)
    }

    /// Eine einzelne Stellung mit derselben Suchgrenze, damit sich das Ergebnis mit der Auswertung vergleichen lässt.
    /// Bewertung aus Sicht der Seite am Zug.
    public func evaluate(_ game: ChessGame, lines: Int = 1) async throws -> PositionEvaluation {
        if let score = Self.terminalScore(game) { return PositionEvaluation(lines: [EngineLine(score: score, pv: [], depth: 0)]) }
        return try await analyzer.evaluate(EnginePosition(game), limit: limit, multiPV: lines)
    }

    /// Wie wahrscheinlich Menschen dieser Stärke die einzelnen Züge spielen. `nil` ohne Maia.
    public func likelihoods(in game: ChessGame, elo: Int) async -> [ChessMove: Double]? {
        guard let found = try? await predictor?.probabilities(for: EnginePosition(game), elo: elo), !found.isEmpty else { return nil }
        return found
    }

    private static func alternativeLoss(_ evaluation: PositionEvaluation) -> Double? {
        guard evaluation.lines.count > 1 else { return nil }
        return max(0, WinProbability.percent(for: evaluation.lines[0].score) - WinProbability.percent(for: evaluation.lines[1].score))
    }

    private static func terminalScore(_ game: ChessGame) -> Score? {
        switch game.outcome {
        case .win(_, .checkmate): .mate(0)
        case .draw(let reason) where reason != .agreement: .centipawns(0)
        default: nil
        }
    }
}
