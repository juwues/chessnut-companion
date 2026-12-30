import Analysis
import ChessDomain
import Foundation

/// Gliederung von Coach-Texten. Ein Gedanke je Satz, höchstens zwei Sätze je Absatz.
public enum CoachText {
    /// Absätze zur Anzeige. Eigene Umbrüche des Textes gelten; längere Absätze werden an Satzgrenzen geteilt.
    public static func paragraphs(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .flatMap { paragraph -> [String] in
                let sentences = sentences(paragraph)
                guard sentences.count > 2 else { return [paragraph] }
                return stride(from: 0, to: sentences.count, by: 2).map { sentences[$0..<min($0 + 2, sentences.count)].joined(separator: " ") }
            }
    }

    /// So viele ganze Sätze vom Anfang, wie in `limit` Zeichen passen, mindestens einer.
    public static func opening(_ text: String, limit: Int = 90) -> String {
        let all = paragraphs(text).flatMap(sentences)
        var result = all.first ?? ""
        for sentence in all.dropFirst() {
            guard result.count + 1 + sentence.count <= limit else { break }
            result += " " + sentence
        }
        return result
    }

    /// Modelle liefern gelegentlich Platzhalter oder brechen mitten im Satz ab.
    static func isComplete(_ text: String) -> Bool {
        text.contains(where: \.isLetter) && text.trimmingCharacters(in: .whitespacesAndNewlines).last.map { ".!?“\"".contains($0) } ?? false
    }

    /// Manche Modelle wiederholen die Überschrift am Anfang des Textes.
    static func withoutTitle(_ text: String, _ title: String) -> String {
        guard !title.isEmpty else { return text }
        // „Moment 34: Matt übersehen“ in einer eigenen Zeile
        if let end = text.firstIndex(where: \.isNewline), text[..<end].contains(title), text[..<end].count <= title.count + 15 {
            return text[end...].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for prefix in ["Titel: \(title)", title] where text.hasPrefix(prefix) {
            let rest = text.dropFirst(prefix.count).drop { !$0.isLetter && $0 != "„" }
            // „Matt übersehen hast du …“ ist ein Satz, keine wiederholte Überschrift.
            if rest.first.map({ $0.isUppercase || $0 == "„" }) ?? false { return String(rest) }
        }
        return text
    }

    static func allSentences(_ text: String) -> [String] { paragraphs(text).flatMap(sentences) }

    static func join(_ paragraphs: [String?]) -> String {
        paragraphs.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Satzende heißt: Satzzeichen, Leerzeichen, Großbuchstabe. „z. B.“ und „14. Zug“ sind keins.
    static func sentences(_ text: String) -> [String] {
        let characters = Array(text)
        var result: [String] = [], start = 0
        for index in characters.indices where ".!?".contains(characters[index]) {
            var next = index + 1
            while next < characters.count, "“\"»)".contains(characters[next]) { next += 1 }
            guard next + 1 < characters.count, characters[next] == " ", "„\"«".contains(characters[next + 1]) || characters[next + 1].isUppercase else { continue }
            if characters[index] == "." {
                let word = characters[start..<index].reversed().prefix { !$0.isWhitespace }
                if word.count <= 1 || word.allSatisfy(\.isNumber) { continue }
            }
            result.append(String(characters[start..<next]))
            start = next + 1
        }
        if start < characters.count { result.append(String(characters[start...])) }
        return result
    }

    /// Der bessere Zug ist die Antwort auf „Was wäre besser gewesen?“ und darf nicht schon im ersten Text stehen.
    /// Was nach der ersten verräterischen Stelle kommt, begründet meist den Zug und fällt mit weg.
    static func withoutBetterMove(_ text: String, _ move: ReviewedMove, in game: ChessGame) -> (text: String, isCut: Bool) {
        guard let best = move.bestMove, best != move.move, let before = ChessGame(fen: game.fen(atPly: move.ply)) else { return (text, false) }
        var kept: [String] = []
        for paragraph in text.split(whereSeparator: \.isNewline).map(String.init) {
            let all = sentences(paragraph), open = all.prefix { !givesAway($0, best, in: before) }
            if !open.isEmpty { kept.append(open.joined(separator: " ")) }
            if open.count < all.count { return (join(kept), true) }
        }
        return (text, false)
    }

    /// Ob ein Satz den besseren Zug empfiehlt. Das Ziel zu nennen reicht dafür nicht: „Der Läufer auf d5 stand ungedeckt.“
    static func givesAway(_ sentence: String, _ best: ChessMove, in before: ChessGame) -> Bool {
        func has(_ words: String) -> Bool { sentence.range(of: "(?i)\\b(\(words))\\b", options: .regularExpression) != nil }
        let compares = has("besser|stärker|genauer|richtig|stattdessen")
        let supposes = has("wäre[nst]*|hätte[nst]*|könnte[nst]*|würde[nst]*|konntest|solltest")
        return compares && supposes || (compares || supposes) && MoveText.reveals(sentence, move: best, in: before)
    }

    /// Frühere Fassungen klebten Züge als Etikett in den Satz: „Besser wäre Läufer schlägt den Bauern auf b7 gewesen“.
    static func gluesMoves(_ text: String) -> Bool {
        text.range(of: "(?i)\\b(wäre|war|nach|mit|durch|statt)( es)?:? (König|Dame|Turm|Läufer|Springer|Bauer) (nach|schlägt|von)\\b", options: .regularExpression) != nil
    }
}
