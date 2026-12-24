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

    static func join(_ paragraphs: [String?]) -> String {
        paragraphs.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Satzende heißt: Satzzeichen, Leerzeichen, Großbuchstabe. „z. B.“ und „14. Zug“ sind keins.
    private static func sentences(_ text: String) -> [String] {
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

    /// Frühere Fassungen klebten Züge als Etikett in den Satz: „Besser wäre Läufer schlägt den Bauern auf b7 gewesen“.
    static func gluesMoves(_ text: String) -> Bool {
        text.range(of: "(?i)\\b(wäre|war|nach|mit|durch|statt)( es)?:? (König|Dame|Turm|Läufer|Springer|Bauer) (nach|schlägt|von)\\b", options: .regularExpression) != nil
    }
}
