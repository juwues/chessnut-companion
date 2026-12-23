/// Deutsche Figurenbuchstaben nur für die Anzeige. Intern bleibt SAN englisch.
public enum GermanNotation {
    private static let letters: [Character: Character] = ["N": "S", "B": "L", "R": "T", "Q": "D"]

    public static func display(_ san: String) -> String {
        String(san.map { letters[$0] ?? $0 })
    }
}
