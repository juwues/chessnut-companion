import ChessDomain

extension GameRecord {
    /// Wie die Partie ausging, als ganzer Satz ohne Punkt: „Du hast nach einem Zug aufgegeben“.
    /// Ein Stichwort wie „Aufgabe“ liest sich neben dem Ergebnis wie eine Übungsaufgabe.
    public var resultText: String? {
        guard let outcome else { return nil }
        let count = (moves.count + 1) / 2
        let span = count == 1 ? "einem Zug" : "\(Self.inWords(count)) Zügen"
        let after = count == 0 ? "vor dem ersten Zug" : "nach \(span)"
        switch outcome {
        case .win(let side, .checkmate): return isYou(side.opposite) ? "\(subject(side)) dich in \(span) mattgesetzt" : "\(subject(side)) in \(span) mattgesetzt"
        case .win(let side, .resignation): return "\(subject(side.opposite)) \(after) aufgegeben"
        case .win(let side, .timeout): return "\(time(of: side.opposite)) ist \(after) abgelaufen"
        case .win(let side, .abandoned): return "\(subject(side.opposite)) die Partie \(after) verlassen"
        case .win(_, .unknown): return "Die Partie endete \(after) ohne Matt"
        case .draw(.stalemate): return "Patt \(after)"
        case .draw(.repetition): return "Dieselbe Stellung kam zum dritten Mal, \(after)"
        case .draw(.fiftyMoves): return "50 Züge ohne Schlagen und ohne Bauernzug, \(after)"
        case .draw(.insufficientMaterial): return "Zu wenig Figuren für ein Matt, \(after)"
        case .draw(.agreement): return "Ihr habt euch \(after) auf Remis geeinigt"
        case .draw(.timeout): return "Zeit \(after) abgelaufen, aber zu wenig Figuren für ein Matt"
        }
    }

    private func isYou(_ side: Side) -> Bool { !isTwoPlayer && side == playerSide }

    /// Mit dem passenden Hilfsverb, weil „du“ anders gebeugt wird.
    private func subject(_ side: Side) -> String { isYou(side) ? "Du hast" : "\(opponentName ?? name(of: side)) hat" }

    private func time(of side: Side) -> String {
        if isYou(side) { return "Deine Zeit" }
        return isTwoPlayer || online != nil ? "Die Zeit von \(name(of: side))" : "Die Zeit deines Gegners"
    }

    /// Im Satz braucht der Computer ein Fürwort. Alle anderen haben einen Namen.
    private var opponentName: String? { opponent == nil ? nil : "Dein Gegner" }

    /// Bis zwölf schreibt man Zahlen im Fließtext aus.
    private static func inWords(_ count: Int) -> String {
        let words = ["zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf"]
        return words.indices.contains(count - 2) ? words[count - 2] : "\(count)"
    }
}
