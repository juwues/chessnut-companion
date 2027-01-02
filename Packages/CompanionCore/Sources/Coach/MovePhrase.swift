import ChessDomain

/// Ein Zug als beugbarer Satzteil. `MoveWording` ist das Etikett neben der Figur, das hier gehört in einen Satz.
struct MovePhrase {
    /// Alles vor dem Verb: „mit dem Läufer den Bauern auf b7“, „den Bauern nach c3“, „kurz“
    private let object: String
    private let verb: (infinitive: String, participle: String, imperative: String)
    private let promotion: PieceKind?

    /// `nil`, wenn der Zug in der Stellung nicht erlaubt ist.
    init?(_ move: ChessMove, in game: ChessGame, _ voice: Voice = Voice(isPlayer: true)) {
        guard let wording = MoveWording(move, in: game) else { return nil }
        let kind = wording.piece.kind
        promotion = move.promotion
        if kind == .king, abs(move.from.file - move.to.file) == 2 {
            object = move.to.file == 6 ? "kurz" : "lang"
            verb = ("rochieren", "rochiert", "Rochiere")
            return
        }
        let origin = wording.namesOrigin ? " von \(move.from)" : ""
        if let captured = wording.captured {
            // „mit der Dame die Dame schlagen“ ließe offen, welche welche ist.
            let own = captured == kind && voice.isPlayer ? voice.own(kind, .dative) : German.the(kind, .dative)
            object = "mit \(own)\(origin) \(voice.other(captured, .accusative)) auf \(move.to)"
            verb = ("schlagen", "geschlagen", "Schlag")
        } else {
            object = "\(German.the(kind, .accusative))\(origin) nach \(move.to)"
            verb = ("ziehen", "gezogen", "Zieh")
        }
    }

    /// „mit dem Läufer den Bauern auf b7 zu schlagen“
    var toInfinitive: String { "\(object) zu \(verb.infinitive)" + also("zu holen") }
    /// „den Bauern nach c3 ziehen“, für Sätze mit „können“ und „sollen“
    var infinitive: String { "\(object) \(verb.infinitive)" + also("holen") }
    /// „den Bauern nach c3 gezogen“, für Sätze mit „hätte“
    var participle: String { "\(object) \(verb.participle)" + also("geholt") }
    /// „Zieh den Bauern nach c3“
    var imperative: String { "\(verb.imperative) \(object)" + (promotion.map { " und hol dir \(German.own("ein", $0, .accusative))" } ?? "") }

    /// „Ziehst du den Bauern nach c3“, für Sätze, die mit der Folge weitergehen
    var ifYou: String {
        let start = switch verb.infinitive { case "schlagen": "Schlägst"; case "rochieren": "Rochierst"; default: "Ziehst" }
        return "\(start) du \(object)" + (promotion.map { " und holst dir \(German.own("ein", $0, .accusative))" } ?? "")
    }

    private func also(_ verb: String) -> String {
        promotion.map { " und \(German.own("ein", $0, .accusative)) \(verb)" } ?? ""
    }

    // MARK: - Ganze Sätze

    /// Welches Satzmuster kommt, hängt nur vom Zug ab: abwechslungsreich über die Partie, gleich beim Zurückblättern.
    static func variant(_ move: ChessMove, of count: Int) -> Int {
        (move.from.file * 5 + move.from.rank + move.to.file + move.to.rank * 3) % count
    }

    func better(_ voice: Voice, variant: Int) -> String {
        guard voice.isPlayer else { return "Dein Gegner hätte besser \(participle)." }
        return switch variant {
        case 0: "Besser wäre es gewesen, \(toInfinitive)."
        case 1: "Du hättest besser \(participle)."
        case 2: "Stärker wäre es gewesen, \(toInfinitive)."
        default: "Hier hättest du \(infinitive) sollen."
        }
    }

    static let betterVariants = 4
}
