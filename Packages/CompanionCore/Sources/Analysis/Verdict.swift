import ChessDomain

/// Fazit einer Partie in Alltagssprache. Es steht ohne Brett da und nennt deshalb weder Felder noch Zugnummern.
/// Das Ergebnis steht auf jeder Seite schon darüber. Die Überschrift wiederholt es nicht, sondern sagt, wie es dazu kam.
public struct Verdict: Hashable, Sendable {
    /// Wie die Partie verlaufen ist, aus Sicht des Spielers.
    public enum Story: Sendable, Hashable, CaseIterable {
        case steadyWin, comeback, closeWin, winByEarlyResignation, winOnTime
        case gaveAwayWin, oneMistake, outplayed, resignedEarly, lostOnTime
        case evenDraw, missedWinDraw, savedDraw
        /// Ohne bekanntes Ergebnis, etwa aus dem Speicher des Bretts.
        case openBetter, openWorse, openEven

        /// Das Fazit sagt ausdrücklich, dass kein einzelner Zug die Partie entschied. Dann darf auch sonst nirgends von einem Wendepunkt die Rede sein.
        public var rulesOutTurningPoint: Bool { self == .outplayed || self == .evenDraw }
    }

    public var story: Story
    public var title: String
    /// Nur der Verlauf, für Stellen mit wenig Platz.
    public var course: String
    public var text: String
}

extension GameReview {
    public func verdict(for player: Side, in game: ChessGame) -> Verdict {
        let chances = winChances(for: player)
        let story = story(chances, outcome: game.outcome, player: player)
        let turning = moves.filter { $0.side == player }.max { $0.winLoss < $1.winLoss }
        let when = turning.map { Phase(ply: $0.ply, in: game).text } ?? ""
        let (title, course) = switch story {
        case .steadyWin: ("Alles im Griff", "Du bist nie ernsthaft in Gefahr geraten.")
        case .comeback: ("Stark zurückgekommen", "Du standest zwischendurch auf Verlust und hast die Partie noch gedreht.")
        case .closeWin: ("Es war knapp", "Es ging hin und her, am Ende hattest du die besseren Antworten.")
        case .winByEarlyResignation: ("Dein Gegner gab früh auf", "In der Schlussstellung war für deinen Gegner noch etwas drin.")
        case .winOnTime: ("Auf dem Brett war noch nichts entschieden", "In der Schlussstellung war für deinen Gegner noch etwas drin.")
        case .gaveAwayWin: ("Da war mehr drin", "Du standest zwischendurch klar besser. Der Vorteil ging \(when) verloren.")
        case .oneMistake: ("Ein Moment hat entschieden", "Die Partie war offen, bis sie \(when) durch einen einzigen Zug gekippt ist.")
        case .outplayed: ("Zug um Zug unter Druck", "Es lag nicht an einem einzelnen Zug. Dein Gegner kam nach und nach in Vorteil.")
        case .resignedEarly: ("Zu früh aufgegeben", "In der Schlussstellung war für dich noch etwas drin.")
        case .lostOnTime: ("Auf dem Brett war noch nichts entschieden", "In der Schlussstellung war für dich noch etwas drin.")
        case .evenDraw: ("Ausgeglichene Partie", "Keiner von euch kam entscheidend in Vorteil.")
        case .missedWinDraw: ("Da war mehr drin", "Du standest zwischendurch klar besser. Der Vorteil ging \(when) verloren.")
        case .savedDraw: ("Noch einmal davongekommen", "Du standest zwischendurch auf Verlust und hast dich noch ins Remis gerettet.")
        case .openBetter: ("Du standest am Ende besser", "In der letzten Stellung lagst du vorn.")
        case .openWorse: ("Dein Gegner stand am Ende besser", "In der letzten Stellung lag dein Gegner vorn.")
        case .openEven: ("Am Ende war alles offen", "Die letzte Stellung war ausgeglichen.")
        }
        return Verdict(story: story, title: title, course: course, text: "\(course) \(takeaway(for: player))")
    }

    private func story(_ chances: [Double], outcome: GameOutcome?, player: Side) -> Verdict.Story {
        guard let outcome else {
            let last = chances.last ?? 50
            return last >= 70 ? .openBetter : last <= 30 ? .openWorse : .openEven
        }
        let best = chances.max() ?? 50
        // Die Schlussstellung ist bei einer Niederlage immer schlecht und sagt nichts über den Verlauf.
        let worst = chances.dropLast().min() ?? 50
        guard let winner = outcome.winner else { return best >= 75 ? .missedWinDraw : worst <= 25 ? .savedDraw : .evenDraw }
        // Wer noch etwas in der Hand hatte und aufgibt oder keine Zeit mehr hat, schenkt den Sieg her. Der Verlauf erklärt ihn dann nicht.
        if winner == player, let last = chances.last, last <= 70 {
            if case .win(_, .resignation) = outcome { return .winByEarlyResignation }
            if case .win(_, .timeout) = outcome { return .winOnTime }
        }
        if winner == player { return worst <= 25 ? .comeback : worst < 40 ? .closeWin : .steadyWin }
        if let last = chances.last, last >= 30 {
            if case .win(_, .resignation) = outcome { return .resignedEarly }
            if case .win(_, .timeout) = outcome { return .lostOnTime }
        }
        if best >= 75 { return .gaveAwayWin }
        let losses = moves.filter { $0.side == player }.sorted { $0.winLoss > $1.winLoss }
        guard let biggest = losses.first, biggest.winLoss >= 20, biggest.winBefore >= 40 else { return .outplayed }
        return biggest.winLoss >= 2 * (losses.dropFirst().first?.winLoss ?? 0) ? .oneMistake : .outplayed
    }

    /// Ein Satz zur eigenen Leistung, nur aus gezählten Werten.
    private func takeaway(for player: Side) -> String {
        let own = stats(for: player), other = stats(for: player.opposite)
        if own.chances >= 2, own.chancesUsed == own.chances { return "Die Fehler deines Gegners hast du alle genutzt." }
        if own.chances >= 2, own.chancesUsed * 2 < own.chances { return "Dein Gegner hat dir Chancen gelassen, die du öfter nutzen kannst." }
        if own.errors == 0 { return "Einen echten Fehler hast du dir nicht erlaubt." }
        if own.accuracy >= other.accuracy + 5 { return "Insgesamt waren deine Züge besser als die deines Gegners." }
        if own.accuracy <= other.accuracy - 5 { return "Insgesamt waren die Züge deines Gegners besser als deine." }
        return "Insgesamt waren eure Züge ähnlich gut."
    }
}

/// Partiephase, grob nach Zugzahl und verbliebenen Figuren.
private enum Phase {
    case opening, middle, ending

    init(ply: Int, in game: ChessGame) {
        let values: [PieceKind: Int] = [.queen: 9, .rook: 5, .bishop: 3, .knight: 3]
        let material = Placement(fen: game.fen(atPly: ply))?.pieces.reduce(0) { $0 + (values[$1.piece.kind] ?? 0) } ?? 62
        // Nach Zugnummer, denn eine Partie kann auch mitten in einer anderen beginnen.
        let number = game.moves.indices.contains(ply) ? game.moves[ply].number : ply / 2 + 1
        self = material <= 26 ? .ending : number <= 10 ? .opening : .middle
    }

    var text: String {
        switch self {
        case .opening: "schon in der Eröffnung"
        case .middle: "im Mittelspiel"
        case .ending: "im Endspiel"
        }
    }
}
