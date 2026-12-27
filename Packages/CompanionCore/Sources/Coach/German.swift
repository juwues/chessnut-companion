import ChessDomain

/// Beugung der Figurennamen. Nur die Dame ist weiblich.
enum German {
    enum Case { case nominative, dative, accusative }

    /// „der Springer“, „dem Turm“, „die Dame“
    static func the(_ kind: PieceKind, _ grammar: Case) -> String {
        let article = switch (grammar, kind == .queen) {
        case (.nominative, false): "der"
        case (.dative, false): "dem"
        case (.accusative, false): "den"
        case (.dative, true): "der"
        case (_, true): "die"
        }
        return "\(article) \(noun(kind, grammar))"
    }

    /// `stem`: „dein“, „sein“ oder „ein“. Ergibt „deinen Springer“, „seiner Dame“.
    static func own(_ stem: String, _ kind: PieceKind, _ grammar: Case) -> String {
        let ending = switch (grammar, kind == .queen) {
        case (.nominative, false): ""
        case (.dative, false): "em"
        case (.accusative, false): "en"
        case (.dative, true): "er"
        case (_, true): "e"
        }
        return "\(stem)\(ending) \(noun(kind, grammar))"
    }

    static func pronoun(_ kind: PieceKind, _ grammar: Case) -> String {
        switch (grammar, kind == .queen) {
        case (.nominative, false): "er"
        case (.dative, false): "ihm"
        case (.accusative, false): "ihn"
        case (.dative, true): "ihr"
        case (_, true): "sie"
        }
    }

    /// „König und Turm“, „König, Dame und Turm“
    static func list(_ items: [String]) -> String {
        guard let last = items.last, items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " und " + last
    }

    /// „einmal“, „zweimal“
    static func times(_ count: Int) -> String {
        let words = ["nullmal", "einmal", "zweimal", "dreimal", "viermal", "fünfmal", "sechsmal"]
        return words.indices.contains(count) ? words[count] : "\(count)-mal"
    }

    static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    private static func noun(_ kind: PieceKind, _ grammar: Case) -> String {
        kind == .pawn && grammar != .nominative ? "Bauern" : kind.germanName
    }
}
