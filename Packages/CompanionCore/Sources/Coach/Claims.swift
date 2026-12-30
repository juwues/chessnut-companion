import ChessDomain
import Foundation

/// Prüft, was ein Text über Figuren und Felder behauptet (C3). Sprachmodelle verwechseln Seiten,
/// stellen Figuren auf falsche Felder oder erfinden Züge. Das lässt sich ohne Sprachverständnis nachrechnen.
struct Claims {
    /// Stellungen, von denen der Text handeln darf: die gezeigte und alle aus den Varianten.
    private var spots: [(board: Placement, moves: [ChessMove], isCheck: Bool)] = []
    let player: Side
    private let line: Line?

    /// Was in den Varianten passiert. Ohne diese Angabe bleiben Aussagen über Gewinn, Matt und Schach ungeprüft.
    struct Line { var stakes: Set<PieceKind>; var knowsMate: Bool }

    init(_ positions: [ChessGame], player: Side, line: Line? = nil) {
        self.player = player
        self.line = line
        for position in positions { add(position) }
    }

    mutating func add(_ position: ChessGame) {
        // Auch Züge der Seite, die gerade nicht dran ist: „Dein Springer kann später nach f3“.
        let moves = position.legalMoves + (FactPack.flipped(position)?.legalMoves ?? [])
        spots.append((position.placement, moves, position.checkedKing != nil))
    }

    private static let pattern = try? NSRegularExpression(pattern:
        "(?:\\b(dein|sein|gegnerisch|weiß|schwarz)(?:e|en|em|er|es)?\\s+)?"
        + "\\b(König|Dame|Turm|Läufer|Springer|Bauer)(?:s|es|n)?\\s+(?:(deines|des|vom) Gegners?\\s+)?(?:(?:auf|von|aus|nach)\\s+)?([a-h][1-8])\\b"
        + "(?:\\s+(?:nach|auf)\\s+([a-h][1-8])\\b)?", options: .caseInsensitive)
    private static let kinds: [String: PieceKind] = ["könig": .king, "dame": .queen, "turm": .rook, "läufer": .bishop, "springer": .knight, "bauer": .pawn]

    /// Falsche Aussagen als kurze Sätze, wie man sie dem Modell zurückgeben kann. Leer, wenn alles stimmt.
    func errors(in text: String) -> [String] {
        guard let pattern = Self.pattern else { return [] }
        var result: [String] = []
        for sentence in CoachText.sentences(text) {
            let matches = pattern.matches(in: sentence, range: NSRange(sentence.startIndex..., in: sentence))
            for match in matches {
                func group(_ index: Int) -> String? { Range(match.range(at: index), in: sentence).map { sentence[$0].lowercased() } }
                guard let kind = group(2).flatMap({ Self.kinds[$0] }), let square = group(4).flatMap({ Square($0) }) else { continue }
                let side: Side? = switch group(3) == nil ? group(1) : "gegnerisch" {
                case "dein": player
                case "sein", "gegnerisch": player.opposite
                case "weiß": .white
                case "schwarz": .black
                default: nil
                }
                if let target = group(5).flatMap({ Square($0) }) {
                    if !canMove(kind, side, from: square, to: target) { result.append("\(name(kind, side)) kann nicht von \(square) nach \(target).") }
                } else if !stands(kind, side, on: square), !canMove(kind, side, from: nil, to: square) {
                    result.append("\(name(kind, side)) steht nicht auf \(square) und kommt dort auch nicht hin.")
                } else if matches.count == 1, claimsBare(sentence), stands(kind, side, on: square), !isBare(kind, side, square) {
                    result.append("\(name(kind, side)) auf \(square) ist gedeckt.")
                }
            }
            if let line { result += lineErrors(in: sentence, line) }
        }
        return result
    }

    // MARK: - Varianten

    private static let object = try? NSRegularExpression(pattern:
        "(?<!\\b(?:gegen|für|durch|ohne|um|auf|an|über)\\s)\\b(den|deinen|seinen|einen|die|deine|seine|eine)\\s+(König|Dame|Turm|Läufer|Springer|Bauern)\\b", options: .caseInsensitive)
    private static let tool = try? NSRegularExpression(pattern:
        "\\bmit\\s+(?:dem|der|deinem|deiner|seinem|seiner|einem|einer)\\s+(?:anderen\\s+)?(König|Dame|Turm|Läufer|Springer|Bauern)\\b", options: .caseInsensitive)

    private func lineErrors(in sentence: String, _ line: Line) -> [String] {
        func has(_ words: String, in text: String) -> Bool { text.range(of: "(?i)\\b(\(words))\\b", options: .regularExpression) != nil }
        func kinds(_ pattern: NSRegularExpression?, _ group: Int, in text: String) -> [PieceKind] {
            (pattern?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap { match in
                Range(match.range(at: group), in: text).flatMap { Self.kinds[text[$0].lowercased().replacingOccurrences(of: "bauern", with: "bauer")] }
            }
        }
        var result: [String] = []
        if has("matt", in: sentence), !line.knowsMate { result.append("In den Varianten gibt es kein Matt.") }
        if has("Schach", in: sentence), !spots.contains(where: \.isCheck) { result.append("In den Varianten gibt es kein Schach.") }
        // Wer was schlägt oder gewinnt, steht im selben Teilsatz.
        for clause in sentence.replacingOccurrences(of: " und ", with: ",").split(whereSeparator: { ",:;–".contains($0) }).map(String.init) {
            let named = kinds(Self.object, 2, in: clause)
            // „deine Dame“ kann auch die Handelnde sein. Steht noch ein Ziel daneben, ist sie es.
            let objects = named.contains { $0 != .queen } ? named.filter { $0 != .queen } : named
            if has("gewinn\\w*|gewonnen|gewänn\\w*|verlier\\w*|verloren|kostet\\w*|kosten", in: clause) {
                result += objects.filter { !line.stakes.contains($0) }.map { "\(German.capitalized(German.the($0, .nominative))) geht in keiner Variante vom Brett." }
            }
            if has("(zurück|heraus)?(zu)?(ge)?schl[aä]g\\w*", in: clause) {
                let tools = kinds(Self.tool, 1, in: clause)
                for victim in objects where !captures(tools.first, victim) && !(victim == .queen && tools.isEmpty && captures(.queen, nil)) {
                    result.append("\(tools.first.map { "Mit \(German.the($0, .dative))" } ?? "Hier") lässt sich \(German.the(victim, .nominative)) nicht schlagen.")
                }
            }
        }
        return result
    }

    /// Ob irgendwo eine Figur der einen Art eine der anderen schlagen kann. `nil` heißt beliebig.
    private func captures(_ kind: PieceKind?, _ victim: PieceKind?) -> Bool {
        spots.contains { spot in
            spot.moves.contains { move in
                guard let piece = spot.board[move.from], kind == nil || piece.kind == kind else { return false }
                guard let taken = spot.board[move.to] else { return piece.kind == .pawn && move.from.file != move.to.file && (victim ?? .pawn) == .pawn }
                return victim == nil || taken.kind == victim
            }
        }
    }

    private func matches(_ piece: Piece?, _ kind: PieceKind, _ side: Side?) -> Bool {
        piece.map { $0.kind == kind && (side == nil || $0.side == side) } ?? false
    }

    private func stands(_ kind: PieceKind, _ side: Side?, on square: Square) -> Bool {
        spots.contains { matches($0.board[square], kind, side) }
    }

    private func canMove(_ kind: PieceKind, _ side: Side?, from: Square?, to: Square) -> Bool {
        spots.contains { spot in
            spot.moves.contains { $0.to == to && (from == nil || $0.from == from) && matches(spot.board[$0.from], kind, side) }
        }
    }

    private func claimsBare(_ sentence: String) -> Bool {
        sentence.range(of: "(?i)\\b(ist|steht|bleibt|war|stand) [^.,]*\\b(ungedeckt|ungeschützt|nicht gedeckt|nicht geschützt)\\b", options: .regularExpression) != nil
    }

    private func isBare(_ kind: PieceKind, _ side: Side?, _ square: Square) -> Bool {
        spots.contains { spot in
            guard let piece = spot.board[square], matches(piece, kind, side) else { return false }
            // Wer nur von einer gefesselten Figur gedeckt ist, darf ungedeckt heißen.
            let pinned = Attacks.pinned(piece.side, in: spot.board).map(\.piece)
            return Attacks.attackers(of: square, by: piece.side, in: spot.board).allSatisfy(pinned.contains)
        }
    }

    private func name(_ kind: PieceKind, _ side: Side?) -> String {
        guard let side else { return German.capitalized(German.own("ein", kind, .nominative)) }
        return German.capitalized(side == player ? German.own("dein", kind, .nominative) : German.own("sein", kind, .nominative))
    }
}
