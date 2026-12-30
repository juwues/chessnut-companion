import Analysis
import ChessDomain

/// Welche Züge die vollständige Analyse zeigt. Gilt für die Liste und die Punkte im Verlauf, die Pfeile halten davon nur bei den eigenen (A9).
public struct MoveFilter: Hashable, Sendable {
    public enum Kind: Hashable, Sendable, CaseIterable {
        case all, highlights
        /// Auch die kleinen: ab Ungenauigkeit.
        case errors
        case strengths
    }

    public var kind: Kind
    public var ownOnly: Bool

    public init(_ kind: Kind = .all, ownOnly: Bool = false) {
        self.kind = kind
        self.ownOnly = ownOnly
    }

    /// Ob überhaupt etwas ausgelassen wird.
    public var isActive: Bool { self != MoveFilter() }

    /// Passende Halbzüge in Partiereihenfolge. `side`: aus wessen Sicht die Auswertung spricht.
    public func plies(in review: GameReview, highlights: [Highlight], side: Side) -> [Int] {
        review.moves.filter { move in
            if ownOnly, move.side != side { return false }
            return switch kind {
            case .all: true
            case .highlights: highlights.contains { $0.ply == move.ply }
            case .errors: [.inaccuracy, .mistake, .blunder].contains(move.judgement)
            case .strengths: review.isStrength(move)
            }
        }.map(\.ply)
    }
}

extension ReviewSession {
    /// Züge, die ein Filter zeigt.
    public func plies(matching filter: MoveFilter) -> [Int] {
        record.review.map { filter.plies(in: $0, highlights: highlights, side: side) } ?? []
    }

    /// Halbzüge, an denen die Pfeile halten: die eigenen, so weit der Filter sie zeigt. Zu zweit gehört die Partie beiden, dann zählen beide Seiten.
    /// Ohne Einschränkung auf eine Art endet der Weg mit der Schlussstellung, auch wenn der Gegner zuletzt zog. Sonst fehlte ausgerechnet das Matt.
    public func steps(through filter: MoveFilter) -> [Int] {
        if record.isTwoPlayer { return plies(matching: filter) }
        let own = plies(matching: MoveFilter(filter.kind, ownOnly: true))
        guard filter.kind == .all, let last = plies(matching: MoveFilter()).last, own.last != last else { return own }
        return own + [last]
    }
}
