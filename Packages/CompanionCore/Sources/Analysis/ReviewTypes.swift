import ChessDomain
import EngineKit

public enum MoveJudgement: String, Codable, Sendable, CaseIterable, Hashable {
    case best, good, inaccuracy, mistake, blunder
}

public struct ReviewedMove: Hashable, Sendable, Codable {
    /// Index des Halbzugs, 0 = erster Zug.
    public var ply: Int
    public var side: Side
    public var san: String
    public var move: ChessMove
    /// Bewertungen immer aus Sicht von Weiß.
    public var scoreBefore: Score
    public var scoreAfter: Score
    /// Gewinnwahrscheinlichkeit 0...100 aus Sicht der ziehenden Seite.
    public var winBefore: Double
    public var winAfter: Double
    public var judgement: MoveJudgement
    public var bestMove: ChessMove?
    /// Beste Variante ab der Stellung vor dem Zug, in SAN.
    public var bestLine: [String]
    /// Maia: Wie wahrscheinlich spielt ein Mensch dieser Stärke den Zug (0...1).
    public var humanLikelihood: Double?
    /// Prozentpunkte, die der zweitbeste Zug gegenüber dem besten gekostet hätte. `nil` ohne zweiten Zug
    /// und bei Auswertungen, die vor diesem Feld gespeichert wurden.
    public var alternativeLoss: Double?

    public init(ply: Int, side: Side, san: String, move: ChessMove, scoreBefore: Score, scoreAfter: Score,
                winBefore: Double, winAfter: Double, judgement: MoveJudgement, bestMove: ChessMove?,
                bestLine: [String], humanLikelihood: Double? = nil, alternativeLoss: Double? = nil) {
        self.ply = ply; self.side = side; self.san = san; self.move = move
        self.scoreBefore = scoreBefore; self.scoreAfter = scoreAfter
        self.winBefore = winBefore; self.winAfter = winAfter
        self.judgement = judgement; self.bestMove = bestMove; self.bestLine = bestLine
        self.humanLikelihood = humanLikelihood
        self.alternativeLoss = alternativeLoss
    }

    public var winLoss: Double { max(0, winBefore - winAfter) }
}

public struct GameReview: Hashable, Sendable, Codable {
    public var moves: [ReviewedMove]
    /// 0...100
    public var accuracyWhite: Double
    public var accuracyBlack: Double

    public init(moves: [ReviewedMove], accuracyWhite: Double, accuracyBlack: Double) {
        self.moves = moves
        self.accuracyWhite = accuracyWhite
        self.accuracyBlack = accuracyBlack
    }

    public func count(_ judgement: MoveJudgement, for side: Side) -> Int {
        moves.count { $0.side == side && $0.judgement == judgement }
    }
}
