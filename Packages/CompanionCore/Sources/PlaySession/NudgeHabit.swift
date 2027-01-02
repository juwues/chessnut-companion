/// Wie jemand mit den Meldungen des Live-Coachs umgeht. Wer sie immer nur wegklickt, den fragt der Coach ein einziges Mal, ob sie stören.
public struct NudgeHabit: Codable, Equatable, Sendable {
    public enum Reaction: Sendable {
        case read
        /// Ungelesen weggeklickt. Nach dem Lesen zu schließen ist der normale Weg und zählt nicht.
        case closed
    }

    /// In einer Partie fallen meist zwei bis drei an. So entscheidet selten eine allein, und vorher hat man den Coach erlebt.
    private static let limit = 4

    private var closedInARow = 0
    private var hasAsked = false

    public init() {}

    /// Ob der Coach jetzt fragen soll.
    public mutating func note(_ reaction: Reaction) -> Bool {
        guard !hasAsked else { return false }
        closedInARow = reaction == .closed ? closedInARow + 1 : 0
        hasAsked = closedInARow >= Self.limit
        return hasAsked
    }
}
