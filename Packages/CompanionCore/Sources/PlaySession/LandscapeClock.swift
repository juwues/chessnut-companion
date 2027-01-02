// Was quer zu sehen ist (P25): das Brett neben allem anderen oder nur die große Schachuhr.
extension GameSession {
    /// In dieser Partie wird das quer liegende Gerät zur Schachuhr. Auf dem Bildschirm zieht man, da gehört der Platz dem Brett. Am echten Brett
    /// gegen den Computer ohne Bedenkzeit zählt sein Zug, nicht die Zeit.
    /// `isAtBoard`: Gespielt wird am Bluetooth-Schachbrett.
    public func servesAsClock(isAtBoard: Bool) -> Bool {
        isAtBoard && !showsResult && (clock.control != nil || isTwoPlayer)
    }

    /// Solange aufgebaut wird oder der Coach etwas erklärt, steht die Uhr, und man braucht das Brett.
    public func showsClock(isAtBoard: Bool) -> Bool {
        servesAsClock(isAtBoard: isAtBoard) && phase != .settingUp && talk?.isOpen != true && !offersSilence
    }
}
