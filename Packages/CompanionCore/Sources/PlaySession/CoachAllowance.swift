import Coach
import Foundation

/// Wie oft man Jess ohne das Zusatzpaket zu einer Meldung etwas fragen kann.
/// Die ersten Partien haben keine Grenze, damit man weiß, was die weiteren Fragen bringen.
public struct CoachAllowance: Codable, Equatable, Sendable {
    private static let gameCount = 2

    /// Die ersten Partien, in denen jemand gefragt hat. Wer den Coach erst spät entdeckt, hat sie also noch vor sich.
    private var games: Set<UUID> = []

    public init() {}

    public func isUnlimited(in record: GameRecord) -> Bool { !Self.isLimited(record) || games.contains(record.id) || games.count < Self.gameCount }

    /// In dieser Partie hat jemand nachgefragt.
    public mutating func count(_ record: GameRecord) {
        if Self.isLimited(record), games.count < Self.gameCount { games.insert(record.id) }
    }

    /// Neben der Schachuhr kostete ein Angebot Bedenkzeit, und zu zweit liest der andere mit.
    private static func isLimited(_ record: GameRecord) -> Bool { record.mode == .computer && record.clock?.control == nil }

    /// Der bessere Zug ist nie gesperrt, sonst bekäme ihn nicht zu sehen, wer zuerst etwas anderes gefragt hat.
    static func isFree(_ question: TalkQuestion, after asked: [TalkQuestion]) -> Bool { asked.isEmpty || question == .better }
}
