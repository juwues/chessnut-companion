import Foundation

/// Bretter, die die App beim Namen kennt. Ein Modell verrät sich nur durch seinen Namen, die Bluetooth-Dienste sind bei allen gleich.
public enum BoardModel: String, CaseIterable, Codable, Sendable {
    case go, air, airPlus, pro, move

    public init?(name: String) {
        guard let words = Self.words(of: name) else { return nil }
        switch words {
        case _ where words.hasPrefix("go"): self = .go
        case _ where words.hasPrefix("air+") || words.hasPrefix("air plus"): self = .airPlus
        case _ where words.hasPrefix("air"): self = .air
        case _ where words.hasPrefix("pro"): self = .pro
        case _ where words.hasPrefix("move"): self = .move
        default: return nil
        }
    }

    public var title: String {
        switch self {
        case .go: "Chessnut Go"
        case .air: "Chessnut Air"
        case .airPlus: "Chessnut Air+"
        case .pro: "Chessnut Pro"
        case .move: "Chessnut Move"
        }
    }

    /// Nach Herstellerangaben eingebaut, aber noch nicht an einem echten Brett geprüft.
    public var isBeta: Bool { self != .go }

    /// Für das Move ist beides nicht dokumentiert.
    public var hasTones: Bool { self != .move }
    public var recordsGames: Bool { self != .move }

    /// Welchem der Namen ein Gerät gehört, mit dem die App sprechen kann, aufgeräumt für die Anzeige. iOS kennt oft zwei, den gesendeten und einen gemerkten.
    /// Unbekannte Namen des Herstellers zählen mit, das Evo nicht: Es ist ein eigenes Android-Gerät.
    public static func supportedName(among names: [String?]) -> String? {
        let ours = names.compactMap(\.self).filter { words(of: $0) != nil }
        guard !ours.contains(where: { words(of: $0)?.hasPrefix("evo") == true }) else { return nil }
        // Das Air hängt an seinen Namen einen Zeilenumbruch, das Go schreibt sich auch „GO“.
        return ours.compactMap(BoardModel.init(name:)).first?.title ?? ours.first?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Was nach dem Hersteller kommt, klein geschrieben. `nil`, wenn das Gerät nicht von ihm ist.
    private static func words(of name: String) -> String? {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), maker = ChessnutCodec.namePrefix.lowercased()
        guard text.hasPrefix(maker) else { return nil }
        return text.dropFirst(maker.count).trimmingCharacters(in: .whitespaces)
    }
}
