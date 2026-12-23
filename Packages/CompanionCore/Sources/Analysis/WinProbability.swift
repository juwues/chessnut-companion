import ChessDomain
import EngineKit
import Foundation

/// Gewinnwahrscheinlichkeit nach Lichess (A1), immer aus Sicht der Seite, der die Bewertung gehört.
public enum WinProbability {
    /// -1...1
    public static func winningChances(for score: Score) -> Double {
        switch score {
        case .centipawns(let value):
            let cp = Double(min(max(value, -1000), 1000))
            return 2 / (1 + exp(-0.00368208 * cp)) - 1
        case .mate(let moves):
            return moves > 0 ? 1 : -1
        }
    }

    /// 0...100
    public static func percent(for score: Score) -> Double { 50 + 50 * winningChances(for: score) }
}

/// Einstufung eines Zugs (A2). Die Mattregeln folgen lilas `MateAdvice`.
public enum MoveClassifier {
    /// Beide Bewertungen aus Sicht der ziehenden Seite. Ein Zug, der selbst matt setzt, muss `isBest` sein
    /// oder als `.mate(1)` übergeben werden, denn `.mate(0)` bedeutet „ist matt“.
    public static func judgement(before: Score, after: Score, isBest: Bool) -> MoveJudgement {
        if isBest { return .best }
        switch (before, after) {
        case (.centipawns, .centipawns):
            let loss = WinProbability.percent(for: before) - WinProbability.percent(for: after)
            if loss >= 15 { return .blunder }
            if loss >= 10 { return .mistake }
            return loss >= 5 ? .inaccuracy : .good
        case (.centipawns(let old), .mate(let moves)) where moves <= 0:
            return old < -999 ? .inaccuracy : old < -700 ? .mistake : .blunder
        case (.mate(let previous), .centipawns(let new)) where previous > 0:
            return new > 999 ? .inaccuracy : new > 700 ? .mistake : .blunder
        case (.mate(let previous), .mate(let moves)) where previous > 0 && moves <= 0:
            return .blunder
        default:
            return .good
        }
    }
}

/// Genauigkeit wie bei Lichess (A3, `AccuracyPercent.scala`).
public enum Accuracy {
    public static func move(winBefore: Double, winAfter: Double) -> Double {
        guard winAfter < winBefore else { return 100 }
        let raw = 103.1668100711649 * exp(-0.04354415386753951 * (winBefore - winAfter)) - 3.166924740191411
        // +1 wie bei lila: Zuschlag für die Ungenauigkeit der Analyse.
        return min(max(raw + 1, 0), 100)
    }

    /// `whiteWinPercents`: je Stellung eine Gewinnwahrscheinlichkeit aus Sicht von Weiß (Züge + 1).
    /// Eine Seite ohne Zug erhält 100.
    public static func game(whiteWinPercents wins: [Double], startSide: Side) -> (white: Double, black: Double) {
        guard wins.count > 1 else { return (100, 100) }
        let size = min(max((wins.count - 1) / 10, 2), 8)
        let first = Array(wins.prefix(size))
        var windows = Array(repeating: first, count: max(min(size, wins.count) - 2, 0))
        windows += (0...(wins.count - size)).map { Array(wins[$0..<($0 + size)]) }
        let weights = windows.map { min(max(standardDeviation($0), 0.5), 12) }

        var values: [Side: [(accuracy: Double, weight: Double)]] = [:]
        for index in 0..<min(wins.count - 1, weights.count) {
            let side = index % 2 == 0 ? startSide : startSide.opposite
            let (previous, next) = (wins[index], wins[index + 1])
            let accuracy = side == .white
                ? move(winBefore: previous, winAfter: next)
                : move(winBefore: next, winAfter: previous)
            values[side, default: []].append((accuracy, weights[index]))
        }

        func mean(_ side: Side) -> Double {
            guard let list = values[side] else { return 100 }
            let weighted = list.reduce(0) { $0 + $1.accuracy * $1.weight } / list.reduce(0) { $0 + $1.weight }
            let harmonic = Double(list.count) / list.reduce(0) { $0 + 1 / max($1.accuracy, 1) }
            return (weighted + harmonic) / 2
        }
        return (mean(.white), mean(.black))
    }

    private static func standardDeviation(_ values: [Double]) -> Double {
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
    }
}
