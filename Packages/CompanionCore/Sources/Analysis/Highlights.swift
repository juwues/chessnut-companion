import ChessDomain

/// Ein Zug, bei dem sich das Hinsehen lohnt. Coach-Texte und „Nächstes Highlight“ benutzen dieselbe Liste.
public struct Highlight: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case mistake
        /// Der Gegner hatte gerade gepatzt, die Antwort gab den Vorteil wieder her.
        case missedChance
        case strength
        /// Kleine Verbesserung: Ungenauigkeit oder guter Zug, zu dem es einen etwas besseren gab.
        case refinement
    }

    /// Index in `GameReview.moves`.
    public var ply: Int
    public var kind: Kind
    public var id: Int { ply }

    public init(ply: Int, kind: Kind) { self.ply = ply; self.kind = kind }
}

extension GameReview {
    /// Höchstens `limit` Highlights einer Seite in Partiereihenfolge.
    public func highlights(for side: Side, limit: Int = 6) -> [Highlight] {
        guard limit > 0 else { return [] }
        // Lob soll neben den Fehlern Platz haben, sie aber nicht verdrängen.
        let strengths = moves.filter { $0.side == side && isStrength($0) }
            .sorted { ($0.alternativeLoss ?? 0) > ($1.alternativeLoss ?? 0) }
            .prefix(min(2, limit))
            .map { Highlight(ply: $0.ply, kind: .strength) }
        // Kleinigkeiten füllen nur auf, sonst gehen die wichtigen Stellen zwischen ihnen unter.
        let errors = lessons([.mistake, .blunder], side, limit - strengths.count)
            .map { Highlight(ply: $0.ply, kind: answersError($0) ? .missedChance : .mistake) }
        var refinements = lessons([.inaccuracy], side, min(4, limit) - strengths.count - errors.count)
        refinements += lessons([.good], side, min(3, limit) - strengths.count - errors.count - refinements.count)
        return (strengths + errors + refinements.map { Highlight(ply: $0.ply, kind: .refinement) }).sorted { $0.ply < $1.ply }
    }

    /// Fehler und Patzer einer Seite in Partiereihenfolge. In bereits verlorener Stellung zählt keiner mehr.
    public func errors(of side: Side) -> [ReviewedMove] {
        moves.filter { $0.side == side && [.mistake, .blunder].contains($0.judgement) && $0.winBefore >= 5 }
    }

    /// Züge mit dem größten Verlust. In bereits verlorener Stellung gibt es nichts mehr zu lernen.
    private func lessons(_ judgements: Set<MoveJudgement>, _ side: Side, _ count: Int) -> [ReviewedMove] {
        Array(moves.filter { $0.side == side && judgements.contains($0.judgement) && $0.winBefore >= 5 && $0.winLoss >= 2 }
            .sorted { $0.winLoss > $1.winLoss }
            .prefix(max(count, 0)))
    }

    /// Gewinnchance einer Seite von der Ausgangsstellung bis zum Ende, ein Wert mehr als Züge.
    public func winChances(for side: Side) -> [Double] {
        guard let first = moves.first else { return [50] }
        func own(_ value: Double, _ mover: Side) -> Double { mover == side ? value : 100 - value }
        return [own(first.winBefore, first.side)] + moves.map { own($0.winAfter, $0.side) }
    }

    /// Stark ist ein Zug, wenn er der beste war und jede Alternative spürbar schlechter gewesen wäre.
    private func isStrength(_ move: ReviewedMove) -> Bool {
        guard move.judgement == .best, let gap = move.alternativeLoss, gap >= 12, move.winAfter >= 30 else { return false }
        let isRecapture = previous(move).map { $0.move.to == move.move.to } ?? false
        return !isRecapture
    }

    private func answersError(_ move: ReviewedMove) -> Bool {
        previous(move).map { [.mistake, .blunder].contains($0.judgement) } ?? false
    }

    private func previous(_ move: ReviewedMove) -> ReviewedMove? { moves.first { $0.ply == move.ply - 1 } }
}

/// Kennzahlen einer Seite für die Übersicht.
public struct SideStats: Hashable, Sendable {
    /// 0...100
    public var accuracy: Double
    public var moves: Int
    public var bestMoves: Int
    public var inaccuracies: Int
    /// Fehler und Patzer zusammen, gezählt wie in `GameReview.errors(of:)`. Sonst nennt die Tabelle einen Fehler, über den der Coach nicht spricht.
    public var errors: Int
    /// Fehler der Gegenseite, auf die noch geantwortet werden konnte, und wie viele davon der Vorteil hielt.
    public var chances: Int
    public var chancesUsed: Int
}

extension GameReview {
    public func stats(for side: Side) -> SideStats {
        let own = moves.filter { $0.side == side }
        let answers = own.filter(answersError)
        return SideStats(
            accuracy: side == .white ? accuracyWhite : accuracyBlack,
            moves: own.count,
            bestMoves: count(.best, for: side),
            inaccuracies: count(.inaccuracy, for: side),
            errors: errors(of: side).count,
            chances: answers.count,
            chancesUsed: answers.count { [.best, .good].contains($0.judgement) }
        )
    }
}
