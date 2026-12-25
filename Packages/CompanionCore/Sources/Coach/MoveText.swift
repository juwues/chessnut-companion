import Analysis
import ChessDomain
import Foundation

/// Züge im Fließtext finden und prüfen (C3, C4).
enum MoveText {
    private static let pattern = try? NSRegularExpression(pattern:
        "(?<![\\p{L}\\p{N}])(?:[O0]-[O0](?:-[O0])?"
        + "|[KDTLSQRBN][a-h]?[1-8]?[x:]?[a-h][1-8](?:=[DTLSQRBN])?"
        + "|[a-h]x[a-h][1-8](?:=[DTLSQRBN])?"
        + "|[a-h][1-8]=[DTLSQRBN]"
        + "|[a-h][1-8][-–]?[a-h][1-8][qrbn]?)[+#]?(?![\\p{L}\\p{N}])")

    static func tokens(in text: String) -> [String] {
        guard let pattern else { return [] }
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// Englische SAN ohne Zusätze; deutsche Figurenbuchstaben sind eindeutig übersetzbar.
    static func normalize(_ token: String) -> String {
        let letters: [Character: Character] = ["D": "Q", "T": "R", "L": "B", "S": "N", "0": "O", ":": "x"]
        let plain = token.filter { !"+#!?".contains($0) }
        if plain.hasPrefix("O") || plain.hasPrefix("0-") { return String(plain.map { letters[$0] ?? $0 }) }
        return String(plain.map { $0.isNumber ? $0 : letters[$0] ?? $0 })
    }

    /// Legaler Zug zu einer Angabe in SAN (deutsch oder englisch) oder UCI.
    static func move(_ token: String, in game: ChessGame) -> ChessMove? {
        let uci = token.filter { !"-–+#!? ".contains($0) }.lowercased()
        if let move = ChessMove(uci: uci), game.isLegal(move) { return move }
        return game.move(san: normalize(token))
    }

    /// Züge im Text, die weder bekannt noch in der besprochenen Variante legal sind.
    static func unknownMoves(in text: String, known: Set<String>, positions: [ChessGame]) -> [String] {
        let bases = positions.flatMap { [$0, FactPack.flipped($0)].compactMap { $0 } }
        var line: ChessGame?
        var unknown: [String] = []
        for token in tokens(in: text) {
            var next: ChessGame?
            for start in [line].compactMap({ $0 }) + bases {
                if let move = move(token, in: start) {
                    var copy = start
                    if (try? copy.play(move)) != nil { next = copy }
                    break
                }
            }
            if let next { line = next } else if !known.contains(normalize(token)) { unknown.append(token) }
        }
        return unknown
    }

    /// Verrät der Text den Zug? Geprüft: SAN deutsch und englisch, UCI, Zielfeld samt Figur.
    static func reveals(_ text: String, move: ChessMove, in game: ChessGame) -> Bool {
        guard let piece = game.placement[move.from], let san = game.san(forLine: [move.uci]).first else { return false }
        let plain = normalize(san)
        let lowered = text.lowercased()
        let found = tokens(in: text).map(normalize)
        func short(_ san: String) -> String {
            // Ohne Unterscheidungsangabe und Schlagzeichen: Nbxd2 -> Nd2.
            guard let first = san.first, "KQRBN".contains(first) else { return san }
            return String(first) + san.suffix(2)
        }
        if found.contains(where: { $0 == plain || short($0) == short(plain) }) { return true }
        if lowered.filter({ !"-– ".contains($0) }).contains(move.uci) { return true }
        if plain.hasPrefix("O") { return lowered.contains("rochade") || lowered.contains("rochier") }
        let square = move.to.name
        let mentionsSquare = lowered.range(of: "(?<![a-zäöü])\(square)(?![0-9])", options: .regularExpression) != nil
        guard mentionsSquare else { return false }
        // Beim Bauern ist das Feld selbst schon der Zug.
        return piece.kind == .pawn || lowered.contains(piece.kind.germanName.lowercased())
    }

    /// Alle im Text genannten Felder, auch innerhalb von Zügen.
    static func squares(in text: String) -> Set<Square> {
        var result: Set<Square> = []
        let characters = Array(text)
        for index in characters.indices.dropLast() {
            // „a1“ in „Aufgabe1“ ist kein Feld; vor einem Feld stehen höchstens x, Figur oder ein anderes Feld.
            if index > 0, characters[index - 1].isLowercase, characters[index - 1] != "x" { continue }
            if index + 2 < characters.count, characters[index + 2].isNumber { continue }
            if let square = Square(String(characters[index...index + 1])) { result.insert(square) }
        }
        return result
    }

    /// Felder oder Zugkürzel, unter denen sich ohne Brett niemand etwas vorstellen kann.
    static func hasNotation(_ text: String) -> Bool { !squares(in: text).isEmpty || !tokens(in: text).isEmpty }
}

extension CoachReport {
    /// Berichte früherer Fassungen nennen im Fazit noch Züge wie „Lxd5“ oder kleben Züge als Etikett in den Satz.
    public var isUpToDate: Bool {
        !MoveText.hasNotation(summary) && !MoveText.hasNotation(training) && !moments.contains { CoachText.gluesMoves($0.message.text) }
    }

    /// Gespeicherte Berichte früherer Fassungen verraten manchmal den besseren Zug. Gekürzt statt neu angefragt, das kostet nichts.
    public func withoutBetterMoves(_ review: GameReview, in game: ChessGame) -> CoachReport {
        var result = self
        result.moments = moments.compactMap { moment in
            guard review.moves.indices.contains(moment.ply) else { return moment }
            let (text, isCut) = CoachText.withoutBetterMove(moment.message.text, review.moves[moment.ply], in: game)
            guard isCut else { return moment }
            // Bleibt nichts übrig, übernimmt der Text aus `LocalCoach`. Die Überschrift hat den Zug oft mit angedeutet.
            var kept = moment
            kept.title = ""
            kept.message.text = text
            return text.isEmpty ? nil : kept
        }
        return result
    }
}
