import ChessDomain

/// Wie zwei Menschen vor einem Bildschirm sitzen (P26).
public enum Seating: String, Codable, Hashable, Sendable, CaseIterable {
    /// Beide sehen den Bildschirm von derselben Seite. Das Brett dreht sich zu dem, der zieht.
    case beside
    /// Das Gerät liegt flach zwischen ihnen. Das Brett liegt still, und jeder hat seine Figuren richtig herum vor sich.
    case across
}

extension GameSession {
    /// So lange bleibt das Brett nach einem Zug noch liegen: Erst sieht man ihn, dann dreht es sich. Wer in dieser Zeit schon antwortet, den stört es nicht.
    public var turnPause: Duration {
        // Nach einer Umwandlung steht erst dann die neue Figur.
        .seconds(0.8) + (game.lastMove?.move.promotion == nil ? .zero : PieceExchange.landing - .milliseconds(300))
    }

    /// Beide ziehen auf diesem Bildschirm. Nur dann zählt, wie sie sitzen; am Bluetooth-Schachbrett haben sie das echte vor sich.
    public func sharesScreen(isAtBoard: Bool) -> Bool { record.mode == .shared && !isAtBoard }

    /// Wessen Figuren unten liegen, wenn sich das Brett mitdreht. `shown`: wessen gerade unten liegen.
    public func sideToFace(from shown: Side) -> Side {
        // Wie es ausging, sieht man besser, wenn nichts mehr in Bewegung ist.
        if isEnded { return shown }
        // Die Erklärung liest der, den Jess meint, auch wenn er schon gezogen hat.
        if let talk, talk.isOpen { return talk.side }
        return game.sideToMove
    }

    /// Wem gilt, was Jess gerade zeigt. `nil`, wenn nichts zu lesen ist.
    public var addressee: Side? { talk?.side ?? remark?.side }
}
