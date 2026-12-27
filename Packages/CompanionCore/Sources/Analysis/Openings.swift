import ChessDomain
import Foundation

public struct Opening: Hashable, Sendable {
    /// „Italienische Partie, Evans-Gambit“
    public var name: String
    /// Halbzüge, bis die Partie zuletzt in einer bekannten Stellung stand.
    public var knownPlies: Int

    public init(name: String, knownPlies: Int) { self.name = name; self.knownPlies = knownPlies }
}

/// Eröffnungen nach den Namen von Lichess, gebaut mit `scripts/openings.py`.
public enum OpeningBook {
    /// Stellung und Seite am Zug. Leer ist der Name, wenn die Stellung nur zu einer benannten führt.
    private static let names: [Substring: Substring] = {
        guard let url = Bundle.module.url(forResource: "openings", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        return text.split(separator: "\n").reduce(into: [:]) { names, line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            if fields.count == 2 { names[fields[0]] = fields[1] }
        }
    }()

    /// Tiefer reicht keine benannte Variante.
    private static let deepest = 40
    /// Ein oder zwei Halbzüge sind noch keine Eröffnung.
    private static let shortest = 3

    /// Verglichen werden Stellungen statt Züge, damit eine andere Reihenfolge zur selben Eröffnung führt.
    public static func opening(of game: ChessGame) -> Opening? {
        guard game.startFEN == ChessGame.standardFEN else { return nil }
        var opening: Opening?
        for (index, move) in game.moves.prefix(deepest).enumerated() {
            let key = move.fenAfter.split(separator: " ").prefix(2).joined(separator: " ")
            guard let name = names[key[...]] else { continue }
            opening = Opening(name: name.isEmpty ? opening?.name ?? "" : String(name), knownPlies: index + 1)
        }
        return opening.flatMap { $0.knownPlies >= shortest && !$0.name.isEmpty ? $0 : nil }
    }
}
