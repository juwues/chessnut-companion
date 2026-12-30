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

    /// „einen Turm“, „zwei Bauern“
    static func some(_ count: Int, _ kind: PieceKind) -> String {
        guard count > 1 else { return own("ein", kind, .accusative) }
        let words = [2: "zwei", 3: "drei", 4: "vier", 5: "fünf"]
        return "\(words[count] ?? "\(count)") \(plural(kind))"
    }

    static func plural(_ kind: PieceKind) -> String {
        switch kind {
        case .queen: "Damen"
        case .rook: "Türme"
        case .pawn: "Bauern"
        case .king: "Könige"
        default: kind.germanName
        }
    }

    static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    private static func noun(_ kind: PieceKind, _ grammar: Case) -> String {
        kind == .pawn && grammar != .nominative ? "Bauern" : kind.germanName
    }
}
