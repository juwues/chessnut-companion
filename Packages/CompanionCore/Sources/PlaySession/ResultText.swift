import ChessDomain

extension GameRecord {
    /// Welche Partie das ist, in einer Zeile: „Verloren gegen den Computer“. Zu zweit aus keiner der beiden Sichten.
    public var resultTitle: String {
        if isInterrupted {
            guard isTwoPlayer else { return "Unterbrochene Partie gegen \(opponentText)" }
            return names == nil ? "Unterbrochene Partie" : "Unterbrochene Partie zwischen \(name(of: .white)) und \(name(of: .black))"
        }
        guard let outcome else { return "Ergebnis offen" }
        guard isTwoPlayer else {
            let result = outcome.winner.map { $0 == playerSide ? "Gewonnen" : "Verloren" } ?? "Remis"
            return "\(result) gegen \(opponentText)"
        }
        guard let winner = outcome.winner else { return names == nil ? "Remis" : "Remis zwischen \(name(of: .white)) und \(name(of: .black))" }
        // „Weiß gewinnt gegen Schwarz“ sagt nichts Neues.
        return names == nil ? "\(name(of: winner)) gewinnt" : "\(name(of: winner)) gewinnt gegen \(name(of: winner.opposite))"
    }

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

    /// Wo eine unterbrochene Partie steht: „Zug 7, du bist dran“.
    public var standText: String? {
        guard isInterrupted, let side = try? game().sideToMove else { return nil }
        let turn = isYou(side) ? "du bist" : "\(isTwoPlayer ? name(of: side) : opponent == nil ? "dein Gegner" : "der Computer") ist"
        return "Zug \(moves.count / 2 + 1), \(turn) dran"
    }

    private var opponentText: String { remoteName ?? (nearby == nil ? "den Computer" : "deinen Mitspieler") }

    private func isYou(_ side: Side) -> Bool { !isTwoPlayer && side == playerSide }

    /// Mit dem passenden Hilfsverb, weil „du“ anders gebeugt wird.
    private func subject(_ side: Side) -> String { isYou(side) ? "Du hast" : "\(isTwoPlayer ? name(of: side) : "Dein Gegner") hat" }

    private func time(of side: Side) -> String {
        if isYou(side) { return "Deine Zeit" }
        return isTwoPlayer ? "Die Zeit von \(name(of: side))" : "Die Zeit deines Gegners"
    }

    /// Bis zwölf schreibt man Zahlen im Fließtext aus.
    private static func inWords(_ count: Int) -> String {
        let words = ["zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf"]
        return words.indices.contains(count - 2) ? words[count - 2] : "\(count)"
    }
}
