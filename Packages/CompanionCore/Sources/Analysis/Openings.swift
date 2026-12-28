import ChessDomain
import Foundation

public struct Opening: Hashable, Sendable {
    /// „Italienische Partie, Evans-Gambit“
    public var name: String
    /// Halbzüge, bis die Partie zuletzt in einer bekannten Stellung stand.
    public var knownPlies: Int

    public init(name: String, knownPlies: Int) { self.name = name; self.knownPlies = knownPlies }
}

/// Kurze Erklärung zu einer Eröffnung, aus `Resources/opening-notes.tsv`.
public struct OpeningNote: Hashable, Sendable, Identifiable {
    /// Wovon die Erklärung handelt. Eine Variante ohne eigene führt zu der ihrer Eröffnung.
    public let name: String
    /// Züge in englischer Kurzschreibweise.
    public let moves: [String]
    /// Was die Eröffnung will.
    public let idea: String
    /// Worauf beide Seiten danach spielen.
    public let plan: String

    public var id: String { name }

    /// Die Eröffnungszüge, nachgespielt.
    public var game: ChessGame? { try? ChessGame(refereed: moves) }
}

/// Eröffnungen nach den Namen von Lichess, gebaut mit `scripts/openings.py`.
public enum OpeningBook {
    /// Stellung und Seite am Zug. Leer ist der Name, wenn die Stellung nur zu einer benannten führt.
    private static let names: [Substring: Substring] = rows(of: "openings").reduce(into: [:]) { names, fields in
        if fields.count == 2 { names[fields[0]] = fields[1] }
    }

    /// Von Hand geschrieben, je Zeile Name, Züge, Idee und Plan. Seltene Eröffnungen fehlen.
    static let notes: [String: OpeningNote] = rows(of: "opening-notes").reduce(into: [:]) { notes, fields in
        guard fields.count == 4 else { return }
        let name = String(fields[0])
        notes[name] = OpeningNote(name: name, moves: fields[1].split(separator: " ").map(String.init), idea: String(fields[2]), plan: String(fields[3]))
    }

    private static func rows(of resource: String) -> [[Substring]] {
        guard let url = Bundle.module.url(forResource: resource, withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false) }
    }

    /// Tiefer reicht keine benannte Variante.
    private static let deepest = 40
    /// Ein oder zwei Halbzüge sind noch keine Eröffnung.
    private static let shortest = 3

    /// Verglichen werden Stellungen statt Züge, damit eine andere Reihenfolge zur selben Eröffnung führt.
    public static func opening(of game: ChessGame) -> Opening? {
        guard game.startFEN == ChessGame.standardFEN else { return nil }
        var opening: Opening?
        for (index, move) in game.moves.prefix(deepest).enumerated() {
            guard let name = name(after: move) else { continue }
            opening = Opening(name: name.isEmpty ? opening?.name ?? "" : String(name), knownPlies: index + 1)
        }
        return opening.flatMap { $0.knownPlies >= shortest && !$0.name.isEmpty ? $0 : nil }
    }
    /// Leer, wenn die Stellung nur zu einer benannten führt, `nil`, wenn die Sammlung sie nicht kennt.
    static func name(after move: PlayedMove) -> Substring? {
        names[move.fenAfter.split(separator: " ").prefix(2).joined(separator: " ")[...]]
    }

    /// Erklärung zu einem Namen aus `opening(of:)`. Varianten ohne eigene erben die ihrer Eröffnung.
    public static func note(for name: String) -> OpeningNote? {
        if let note = notes[name] { return note }
        guard let comma = name.range(of: ", ", options: .backwards) else { return nil }
        return note(for: String(name[..<comma.lowerBound]))
    }
}
