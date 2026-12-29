import Analysis
import ChessDomain
import Coach

/// Eine beendete Partie als kurzer Film zum Teilen: der Zeitraffer und was darüber und darunter steht.
/// Gelesen wird er von jemandem, der nicht dabei war. Deshalb spricht der Absender: „Ich“ statt „Du“.
public struct GameFilm: Sendable {
    public let reel: MoveReel
    /// „Ich gegen Computer“
    public let players: String
    /// Steht im ersten Bild und macht neugierig, ohne das Ende zu verraten.
    public let teaser: String
    /// „Schachmatt“, das große Wort im Schlussbild. Kurz, denn es füllt die ganze Breite.
    public let headline: String
    /// „im 34. Zug“
    public let timing: String
    /// Wer gegen wen gewonnen hat, bei Remis nur, wer gespielt hat.
    public let detail: String
    /// Bei Remis der Grund, dazu auf Wunsch die eigene Bilanz.
    public let note: String?

    public var title: String { "\(headline) \(timing)" }

    /// `nil`, solange die Partie läuft oder wenn niemand gezogen hat.
    public init?(record: GameRecord, showsStats: Bool, showsRemoteName: Bool, style: MoveReel.Style = .init()) {
        guard let outcome = record.outcome, let game = try? record.game(), !game.moves.isEmpty else { return nil }
        let count = (game.moves.count + 1) / 2
        let loser = outcome.winner?.opposite
        let highlight: Int? = switch outcome {
        case .win(_, .checkmate), .draw: nil
        case .win: record.review.flatMap { LocalCoach.decisiveMoment(of: game, review: $0) }.flatMap { Self.ply(of: $0, in: game) }
        }
        // Umgelegt wird der König beim Matt und bei der Aufgabe. Wer die Zeit überschreitet, gibt nicht auf.
        let falls: Side? = switch outcome {
        case .win(_, .checkmate), .win(_, .resignation): loser
        default: nil
        }
        reel = MoveReel(game: game, bottom: record.playerSide, highlight: highlight, falls: falls, style: style)

        func name(_ side: Side) -> String {
            if record.isTwoPlayer { return record.name(of: side) }
            if side == record.playerSide { return "Ich" }
            if record.opponent != nil { return "Computer" }
            return showsRemoteName ? record.remoteName ?? "Gegner" : "Gegner"
        }
        let first = record.isTwoPlayer ? Side.white : record.playerSide
        players = "\(name(first)) gegen \(name(first.opposite))"
        let moves = count == 1 ? "1 Zug" : "\(count) Züge"
        teaser = switch outcome {
        case .win(_, .checkmate): "\(moves) bis zum Matt"
        case .draw(.stalemate): "\(moves) bis zum Patt"
        default: moves
        }
        let after = "nach \(count == 1 ? "einem Zug" : "\(count) Zügen")"
        let side = loser == .white ? "Weiß" : "Schwarz"
        headline = switch outcome {
        case .win(_, .checkmate): "Schachmatt"
        case .win(_, .resignation): "\(side) gibt auf"
        case .win(_, .timeout): "Zeit abgelaufen"
        case .win: "\(side == "Weiß" ? "Schwarz" : "Weiß") gewinnt"
        case .draw(.stalemate): "Patt"
        case .draw: "Remis"
        }
        timing = switch outcome {
        case .win(_, .checkmate), .draw(.stalemate): "im \(count). Zug"
        default: after
        }
        // Die Stärke steht beim Computer, allein sagt die Zahl nichts.
        let strength = record.isTwoPlayer ? "" : record.opponent?.referenceElo.map { " mit \($0) Elo" } ?? ""
        detail = switch outcome {
        case .win(let winner, _):
            if record.isTwoPlayer {
                "\(name(winner)) gewinnt gegen \(name(winner.opposite))"
            } else if winner == record.playerSide {
                "Ich gewinne gegen \(record.opponent != nil ? "den Computer" : name(winner.opposite) == "Gegner" ? "meinen Gegner" : name(winner.opposite))\(strength)"
            } else {
                "\(record.opponent != nil ? "Der Computer" : name(winner) == "Gegner" ? "Mein Gegner" : name(winner))\(strength) gewinnt gegen mich"
            }
        case .draw: players + strength
        }

        let reason: String? = switch outcome {
        case .win: nil
        case .draw(.stalemate): "Kein Zug mehr möglich, also Remis"
        case .draw(.repetition): "Dreimal dieselbe Stellung"
        case .draw(.fiftyMoves): "50 Züge ohne Schlagen und ohne Bauernzug"
        case .draw(.insufficientMaterial): "Zu wenig Figuren für ein Matt"
        case .draw(.agreement): "Auf Remis geeinigt"
        case .draw(.timeout): "Zeit um, aber zu wenig Figuren für ein Matt"
        }
        let balance = showsStats ? Self.stats(of: record).map { "\(Int($0.accuracy.rounded())) % Genauigkeit, \($0.errors) Fehler" } : nil
        let notes = [reason, balance].compactMap { $0 }
        note = notes.isEmpty ? nil : notes.joined(separator: ", ")
    }

    /// Eigene Genauigkeit und Zahl der Fehler. Fehlt ohne Auswertung und zu zweit, denn dort erzählt der Film von beiden.
    public static func stats(of record: GameRecord) -> (accuracy: Double, errors: Int)? {
        guard let review = record.review, !record.isTwoPlayer else { return nil }
        let side = record.playerSide
        return (side == .white ? review.accuracyWhite : review.accuracyBlack, review.count(.mistake, for: side) + review.count(.blunder, for: side))
    }

    /// Eine schwache Bilanz teilt niemand gern. Dann ist sie erst auf Wunsch dabei.
    public static func suggestsStats(for record: GameRecord) -> Bool { stats(of: record).map { $0.errors <= 2 } ?? false }

    /// Nach einem Matt, einem Patt oder dem eigenen Sieg bietet die App den Film von selbst an. Sonst steht er nur unter „Mehr“:
    /// Wer gerade aufgegeben hat, will das nicht als Erstes teilen.
    public static func isWorthShowing(_ record: GameRecord) -> Bool {
        switch record.outcome {
        case .win(_, .checkmate), .draw(.stalemate): true
        case .win(let winner, _): record.moves.count >= 20 && (record.isTwoPlayer || winner == record.playerSide)
        default: false
        }
    }

    /// Beim Figurenverlust zählt der Zug, der sie schlägt, sonst der Fehler selbst.
    private static func ply(of moment: DecisiveMoment, in game: ChessGame) -> Int? {
        let candidates = game.moves.indices.filter { game.moves[$0].number == moment.number }
        if case .losesPiece = moment.event, let capture = candidates.first(where: { game.moves[$0].isCapture && game.moves[$0].side != moment.side }) { return capture }
        return candidates.first { game.moves[$0].side == moment.side }
    }
}
