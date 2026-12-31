import Analysis
import ChessDomain
import Coach

/// Eine beendete Partie als kurzer Film zum Teilen: der Zeitraffer und was darüber und darunter steht.
/// Gelesen wird er von jemandem, der nicht dabei war. Deshalb spricht der Absender: „Ich“ statt „Du“.
public struct GameFilm: Sendable {
    public struct Fact: Hashable, Sendable {
        public var value: String
        public var label: String
    }

    public let reel: MoveReel
    /// „Meine Partie“, zu zweit „Unsere Partie“.
    public let owner: String
    /// Steht im ersten Bild und macht neugierig, ohne das Ende zu verraten.
    public let teaser: String
    /// „Schachmatt im 34. Zug“
    public let title: String
    /// Wer gewonnen hat, bei Remis der Grund, zu zweit immer mit beiden Namen.
    public let detail: String
    public let facts: [Fact]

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
        var facts: [Fact] = []
        if let elo = record.opponent?.referenceElo { facts.append(Fact(value: "\(elo)", label: "Elo Computer")) }
        if showsStats, let stats = Self.stats(of: record) {
            facts.append(Fact(value: "\(Int(stats.accuracy.rounded())) %", label: "Genauigkeit"))
            facts.append(Fact(value: "\(stats.errors)", label: "Fehler"))
        }
        self.facts = facts

        // Ohne Eckdaten ist die Fläche für das Ergebnis niedriger. Das Brett rückt halb nach, so ist oben und unten gleich viel Luft.
        var style = style
        if facts.isEmpty { style.final.middle -= 0.1 }
        reel = MoveReel(game: game, bottom: record.playerSide, highlight: highlight, falls: falls, style: style)

        func name(_ side: Side) -> String {
            if record.isTwoPlayer { return record.name(of: side) }
            if side == record.playerSide { return "Ich" }
            if record.opponent != nil { return "Computer" }
            return showsRemoteName ? record.remoteName ?? "Gegner" : "Gegner"
        }
        owner = record.isTwoPlayer ? "Unsere Partie" : "Meine Partie"
        let moves = count == 1 ? "1 Zug" : "\(count) Züge"
        teaser = switch outcome {
        case .win(_, .checkmate): "\(moves) bis zum Matt"
        case .draw(.stalemate): "\(moves) bis zum Patt"
        default: moves
        }
        let after = "nach \(count == 1 ? "einem Zug" : "\(count) Zügen")"
        let side = loser == .white ? "Weiß" : "Schwarz"
        title = switch outcome {
        case .win(_, .checkmate): "Schachmatt im \(count). Zug"
        case .win(_, .resignation): "\(side) gibt \(after) auf"
        case .win(_, .timeout): "Zeit abgelaufen \(after)"
        case .win: "\(side == "Weiß" ? "Schwarz" : "Weiß") gewinnt \(after)"
        case .draw(.stalemate): "Patt im \(count). Zug"
        case .draw: "Remis \(after)"
        }
        detail = switch outcome {
        case .win(let winner, _) where record.isTwoPlayer: "\(name(winner)) gewinnt gegen \(name(winner.opposite))"
        case .draw where record.isTwoPlayer: "\(name(.white)) gegen \(name(.black))"
        case .win(let winner, _):
            name(winner) == "Ich" ? "Ich gewinne gegen \(record.opponent != nil ? "den Computer" : name(winner.opposite) == "Gegner" ? "meinen Gegner" : name(winner.opposite))"
                : "\(record.opponent != nil && !record.isTwoPlayer ? "Der Computer" : name(winner) == "Gegner" ? "Mein Gegner" : name(winner)) gewinnt"
        case .draw(.stalemate): "Kein Zug mehr möglich, also Remis"
        case .draw(.repetition): "Dreimal dieselbe Stellung"
        case .draw(.fiftyMoves): "50 Züge ohne Schlagen und ohne Bauernzug"
        case .draw(.insufficientMaterial): "Zu wenig Figuren für ein Matt"
        case .draw(.agreement): "Auf Remis geeinigt"
        case .draw(.timeout): "Zeit um, aber zu wenig Figuren für ein Matt"
        }
    }

    /// Eigene Genauigkeit und Zahl der Fehler. Fehlt ohne Auswertung und zu zweit, denn dort erzählt der Film von beiden.
    public static func stats(of record: GameRecord) -> (accuracy: Double, errors: Int)? {
        guard let review = record.review, !record.isTwoPlayer else { return nil }
        let side = record.playerSide
        return (side == .white ? review.accuracyWhite : review.accuracyBlack, review.count(.mistake, for: side) + review.count(.blunder, for: side))
    }

    /// Ob der Name des Gegners im Film stehen kann. Bei Remis steht dort nur der Grund, zu zweit an einem Gerät stehen die Namen immer da.
    public static func canNameOpponent(_ record: GameRecord) -> Bool { record.remoteName != nil && record.outcome?.winner != nil }

    /// Eine schwache Bilanz teilt niemand gern. Dann ist sie erst auf Wunsch dabei.
    public static func suggestsStats(for record: GameRecord) -> Bool { stats(of: record).map { $0.errors <= 2 } ?? false }

    /// Ob es zu dieser Partie einen Film gibt, ohne ihn schon zu bauen.
    public static func exists(for record: GameRecord) -> Bool { record.outcome != nil && !record.moves.isEmpty }

    /// Nach einem Matt, einem Patt oder dem eigenen Sieg bietet die App das Teilen von selbst an. Sonst steht nur das Zeichen in der Kopfleiste:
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
