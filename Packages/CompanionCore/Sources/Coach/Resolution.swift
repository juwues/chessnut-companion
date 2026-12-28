import Analysis
import ChessDomain

/// Art eines Fehlers, soweit die Engine-Varianten sie belegen.
public enum Lapse: Hashable, Sendable {
    case allowsMate, missesMate, losesPiece(PieceKind), allowsFork, missesPiece(PieceKind), allowsPromotion, unclear
}

public struct Slip: Hashable, Sendable {
    /// Index in `GameReview.moves`.
    public var ply: Int
    public var lapse: Lapse

    public init(ply: Int, lapse: Lapse) { self.ply = ply; self.lapse = lapse }
}

/// Eine Gewohnheit gegen eine Sorte Fehler. Der Coach empfiehlt sie nach der Partie und erinnert vor der nächsten daran.
public enum Resolution: Sendable, Hashable, CaseIterable {
    /// Bei Gleichstand geht vor, was hier zuerst steht: Matt kostet die ganze Partie.
    case guardKing, guardPieces, seeChances

    public func addresses(_ lapse: Lapse) -> Bool {
        switch lapse {
        case .allowsMate: self == .guardKing
        case .losesPiece, .allowsFork: self == .guardPieces
        case .missesPiece, .missesMate: self == .seeChances
        case .allowsPromotion, .unclear: false
        }
    }

    /// `nil`, wenn sich kein Fehler einer Gewohnheit zuordnen lässt.
    public static func mostNeeded(for lapses: [Lapse], atLeast minimum: Int = 1) -> Resolution? {
        let counts = allCases.map { resolution in (resolution, lapses.count(where: resolution.addresses)) }
        guard let most = counts.map(\.1).max(), most >= minimum else { return nil }
        return counts.first { $0.1 == most }?.0
    }

    public var advice: String {
        switch self {
        case .guardKing: "Schau vor jedem Zug kurz nach, welche Schachs dein Gegner geben kann."
        case .guardPieces: "Geh vor jedem Zug kurz durch, welche deiner Figuren angegriffen sind und wer sie deckt."
        case .seeChances: "Prüf in jeder Stellung zuerst Schachs und Schlagzüge."
        }
    }

    /// Bilanz einer Partie, verglichen mit denen davor. Ob der Gegner den Fehler genutzt hat, sagt sie nicht.
    public func tally(_ count: Int, before: [Int] = []) -> String {
        let object = switch self {
        case .guardKing: (none: "kein Matt zugelassen", some: "ein Matt zugelassen")
        case .guardPieces: (none: "keine Figur in Gefahr gebracht", some: "eine Figur in Gefahr gebracht")
        case .seeChances: (none: "keine große Chance ausgelassen", some: "eine große Chance ausgelassen")
        }
        let now = count == 0 ? "In dieser Partie hast du \(object.none)." : "In dieser Partie hast du \(German.times(count)) \(object.some)."
        guard before.count > 1 else { return now }
        let words = [2: "zwei", 3: "drei", 4: "vier"], total = before.reduce(0, +)
        let earlier = switch (total, count) {
        case (0, 0): "auch nicht"
        case (0, _): "kein einziges Mal"
        case (1, _): "war es einmal"
        default: "war es zusammen \(German.times(total))"
        }
        return "\(now) In den \(words[before.count] ?? "\(before.count)") Partien davor \(earlier)."
    }
}
