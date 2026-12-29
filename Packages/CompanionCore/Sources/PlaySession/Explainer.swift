/// Was sich nicht von selbst erschließt und deshalb beim ersten Mal eine Karte erklärt (P22).
public enum Explainer: String, Codable, Hashable, Sendable, CaseIterable {
    /// Am physischen Brett: den Gegner nachziehen und einen Zug zurücknehmen.
    case board
    /// Quer gelegt wird das Gerät zur Schachuhr.
    case clock
    /// Verlauf der Gewinnchance, Züge ausprobieren.
    case analysis
}

extension GameSession {
    /// Welche Karte jetzt kommt. Nur bevor es losgeht oder solange aufgebaut wird, und je Partie höchstens eine.
    public func explainer(seen: Set<Explainer>) -> Explainer? {
        // Am anderen Gerät wartet sonst jemand, und online läuft die Uhr.
        guard remote == nil, !isEnded, !hasExplained, phase == .settingUp || game.moves.count <= 1 else { return nil }
        if isAtBoard, !seen.contains(.board) { return .board }
        if clock.control != nil, !seen.contains(.clock) { return .clock }
        return nil
    }
}
