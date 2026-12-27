import ChessDomain

/// Wem der Live-Coach zu zweit hilft. Hängt am Menschen statt an der Farbe, damit es nach der Revanche mit getauschten Farben noch stimmt.
public enum CoachAudience: String, Codable, Hashable, Sendable, CaseIterable {
    case nobody, both
    /// `own` sitzt auf `GameRecord.playerSide`, `partner` gegenüber.
    case own, partner

    public func includes(_ side: Side, ownSide: Side) -> Bool {
        switch self {
        case .nobody: false
        case .both: true
        case .own: side == ownSide
        case .partner: side != ownSide
        }
    }
}
