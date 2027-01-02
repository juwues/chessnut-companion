import ChessDomain
import Foundation

extension GameRecord {
    /// Welche Partie das ist, in einer Zeile: „Verloren gegen den Computer“.
    public var resultTitle: String { [resultHeadline, pairingText].compactMap(\.self).joined(separator: " ") }

    /// Name ihrer Seite: „Partie von gestern“, „Partie vom 28. Dez.“. Ergebnis und Gegner stehen dort schon groß, der Tag unterscheidet sie von den anderen.
    /// `isShort` lässt „Partie vom“ weg, wo die Schrift dafür zu groß ist.
    public func pageTitle(isShort: Bool = false, now: Date = .now, calendar: Calendar = .current) -> String {
        // Wann gespielt wurde, weiß das Brett nicht.
        guard !isImported else { return isShort ? "Vom Brett" : "Partie vom Brett" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: shownDate), to: calendar.startOfDay(for: now)).day ?? 0
        if days == 0 { return isShort ? "Heute" : "Partie von heute" }
        if days == 1 { return isShort ? "Gestern" : "Partie von gestern" }
        var day = Date.FormatStyle(locale: Locale(identifier: "de_DE"), calendar: calendar, timeZone: calendar.timeZone).day()
        // Ohne Jahr nur, solange es eindeutig ist. In der Kopfleiste ist wenig Platz.
        day = days < 300 ? day.month(.abbreviated) : day.month(.twoDigits).year(.twoDigits)
        return (isShort ? "" : "Partie vom ") + shownDate.formatted(day)
    }

    /// Der Tag, unter dem man die Partie wiedererkennt.
    public var shownDate: Date { isInterrupted ? lastPlayedAt : startedAt }

    /// Nur das Ergebnis: „Verloren“. Zu zweit aus keiner der beiden Sichten: „Anna gewinnt“.
    public var resultHeadline: String {
        if isInterrupted { return "Unterbrochene Partie" }
        guard let outcome else { return "Ergebnis offen" }
        guard let winner = outcome.winner else { return "Remis" }
        return isTwoPlayer ? "\(name(of: winner)) gewinnt" : winner == playerSide ? "Gewonnen" : "Verloren"
    }

    /// Gegen wen, passend zu `resultHeadline`: „gegen den Computer“. Fehlt, wo es nichts Neues sagt: „Weiß gewinnt gegen Schwarz“.
    public var pairingText: String? {
        guard isInterrupted || outcome != nil else { return nil }
        guard isTwoPlayer else { return "gegen \(opponentText)" }
        guard names != nil else { return nil }
        guard let winner = outcome?.winner else { return "zwischen \(name(of: .white)) und \(name(of: .black))" }
        return "gegen \(name(of: winner.opposite))"
    }

    /// Wie die Partie ausging, als ganzer Satz ohne Punkt: „Du hast nach einem Zug aufgegeben“.
    /// Ein Stichwort wie „Aufgabe“ liest sich neben dem Ergebnis wie eine Übungsaufgabe.
    public var resultText: String? {
        guard let outcome else { return nil }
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
        case .draw(.agreement) where opponent != nil: return "Der Computer hat dein Remis \(after) angenommen"
        case .draw(.agreement): return "Ihr habt euch \(after) auf Remis geeinigt"
        case .draw(.timeout): return "Zeit \(after) abgelaufen, aber zu wenig Figuren für ein Matt"
        }
    }

    /// Wie und wann sie endete, für die Zeile unter dem Ergebnis: „Matt nach 17 Zügen“. Wer gewonnen hat, steht dort schon.
    public var endingText: String? {
        switch outcome {
        case .win(_, .checkmate): "Matt \(after)"
        case .win(_, .timeout): "Zeit \(after) abgelaufen"
        case .win(let side, .resignation) where isYou(side.opposite): "\(after.capitalizedStart) aufgegeben"
        case .draw(.agreement): "\(after.capitalizedStart) vereinbart"
        default: resultText
        }
    }

    /// Wo eine unterbrochene Partie steht: „Zug 7, du bist dran“.
    public var standText: String? {
        guard isInterrupted, let side = try? game().sideToMove else { return nil }
        let turn = isYou(side) ? "du bist" : "\(isTwoPlayer ? name(of: side) : opponent == nil ? "dein Gegner" : "der Computer") ist"
        return "Zug \(moves.count / 2 + 1), \(turn) dran"
    }

    /// „vier Zügen“, passend nach „in“ und „nach“.
    private var span: String {
        let count = (moves.count + 1) / 2
        return count == 1 ? "einem Zug" : "\(Self.inWords(count)) Zügen"
    }

    private var after: String { moves.isEmpty ? "vor dem ersten Zug" : "nach \(span)" }

    private var opponentText: String { remoteName ?? (nearby == nil ? "den Computer" : "dein Gegenüber") }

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

extension String {
    fileprivate var capitalizedStart: String { prefix(1).uppercased() + dropFirst() }
}
