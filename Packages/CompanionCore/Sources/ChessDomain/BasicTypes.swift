import Foundation

public enum Side: String, Codable, Sendable, CaseIterable, Hashable {
    case white, black
    public var opposite: Side { self == .white ? .black : .white }
}

public enum PieceKind: String, Codable, Sendable, CaseIterable, Hashable {
    case pawn = "p", knight = "n", bishop = "b", rook = "r", queen = "q", king = "k"

    public static let promotions: [PieceKind] = [.queen, .rook, .bishop, .knight]
}

public struct Piece: Codable, Hashable, Sendable {
    public var side: Side
    public var kind: PieceKind

    public init(_ side: Side, _ kind: PieceKind) {
        self.side = side
        self.kind = kind
    }

    public init?(fenCharacter: Character) {
        guard let kind = PieceKind(rawValue: fenCharacter.lowercased()) else { return nil }
        self.init(fenCharacter.isUppercase ? .white : .black, kind)
    }

    public var fenCharacter: Character {
        Character(side == .white ? kind.rawValue.uppercased() : kind.rawValue)
    }
}

/// Feld 0...63, a1 = 0, h1 = 7, h8 = 63.
public struct Square: Hashable, Sendable, Comparable, CaseIterable, Codable, CustomStringConvertible {
    public let index: Int

    public init?(index: Int) {
        guard (0..<64).contains(index) else { return nil }
        self.index = index
    }

    /// `file` und `rank` zählen ab 0 (a-Linie bzw. erste Reihe).
    public init?(file: Int, rank: Int) {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        index = rank * 8 + file
    }

    public init?(_ name: String) {
        let bytes = Array(name.utf8)
        guard bytes.count == 2 else { return nil }
        self.init(file: Int(bytes[0]) - 97, rank: Int(bytes[1]) - 49)
    }

    public var file: Int { index % 8 }
    public var rank: Int { index / 8 }
    public var isLight: Bool { (file + rank) % 2 == 1 }
    public var name: String { "\(Character(UnicodeScalar(UInt8(97 + file))))\(rank + 1)" }
    public var description: String { name }

    public static let allCases: [Square] = (0..<64).map { Square(index: $0)! }
    public static func < (a: Square, b: Square) -> Bool { a.index < b.index }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let name = try container.decode(String.self)
        guard let square = Square(name) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Kein Feld: \(name)")
        }
        self = square
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}

/// Zug in UCI-Koordinaten, z. B. `e2e4` oder `e7e8q`. Rochade ist der Königszug.
public struct ChessMove: Hashable, Sendable, Codable, CustomStringConvertible {
    public var from: Square
    public var to: Square
    public var promotion: PieceKind?

    public init(from: Square, to: Square, promotion: PieceKind? = nil) {
        self.from = from
        self.to = to
        self.promotion = promotion
    }

    public init?(uci: String) {
        guard (4...5).contains(uci.count),
              let from = Square(String(uci.prefix(2))),
              let to = Square(String(uci.dropFirst(2).prefix(2)))
        else { return nil }
        var promotion: PieceKind?
        if uci.count == 5 {
            guard let kind = PieceKind(rawValue: String(uci.suffix(1))), PieceKind.promotions.contains(kind) else { return nil }
            promotion = kind
        }
        self.init(from: from, to: to, promotion: promotion)
    }

    public var uci: String { from.name + to.name + (promotion?.rawValue ?? "") }
    public var description: String { uci }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let uci = try container.decode(String.self)
        guard let move = ChessMove(uci: uci) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Kein UCI-Zug: \(uci)")
        }
        self = move
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(uci)
    }
}
