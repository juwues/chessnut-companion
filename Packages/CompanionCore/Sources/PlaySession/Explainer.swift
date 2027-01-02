/// Was sich nicht von selbst erschließt und deshalb beim ersten Mal eine Karte erklärt (P22).
public enum Explainer: String, Codable, Hashable, Sendable, CaseIterable {
    /// Gegen den Computer am Bluetooth-Schachbrett: ihn nachziehen und einen Zug zurücknehmen.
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
        // Zu zweit zieht jeder selbst, da ist am Brett nichts anders als sonst.
        if isAtBoard, !isTwoPlayer, !seen.contains(.board) { return .board }
        // Auf dem Bildschirm steht quer das Brett, keine Uhr (P25).
        if clock.control != nil, servesAsClock(isAtBoard: isAtBoard), !seen.contains(.clock) { return .clock }
        return nil
    }
}
