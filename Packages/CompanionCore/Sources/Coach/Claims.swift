import ChessDomain
import Foundation

/// Prüft, was ein Text über Figuren und Felder behauptet (C3). Sprachmodelle verwechseln Seiten,
/// stellen Figuren auf falsche Felder oder erfinden Züge. Das lässt sich ohne Sprachverständnis nachrechnen.
struct Claims {
    /// Stellungen, von denen der Text handeln darf: die gezeigte und alle aus den Varianten.
    private var spots: [(board: Placement, moves: [ChessMove])] = []
    let player: Side

    init(_ positions: [ChessGame], player: Side) {
        self.player = player
        for position in positions { add(position) }
    }

    mutating func add(_ position: ChessGame) {
        // Auch Züge der Seite, die gerade nicht dran ist: „Dein Springer kann später nach f3“.
        let moves = position.legalMoves + (FactPack.flipped(position)?.legalMoves ?? [])
        spots.append((position.placement, moves))
    }

    private static let pattern = try? NSRegularExpression(pattern:
        "(?:\\b(dein|gegnerisch|weiß|schwarz)(?:e|en|em|er|es)?\\s+)?"
        + "\\b(König|Dame|Turm|Läufer|Springer|Bauer)(?:s|es|n)?\\s+(?:(?:auf|von|aus|nach)\\s+)?([a-h][1-8])\\b"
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
                guard let kind = group(2).flatMap({ Self.kinds[$0] }), let square = group(3).flatMap({ Square($0) }) else { continue }
                let side: Side? = switch group(1) {
                case "dein": player
                case "gegnerisch": player.opposite
                case "weiß": .white
                case "schwarz": .black
                default: nil
                }
                if let target = group(4).flatMap({ Square($0) }) {
                    if !canMove(kind, side, from: square, to: target) { result.append("\(name(kind, side)) kann nicht von \(square) nach \(target).") }
                } else if !stands(kind, side, on: square), !canMove(kind, side, from: nil, to: square) {
                    result.append("\(name(kind, side)) steht nicht auf \(square) und kommt dort auch nicht hin.")
                } else if matches.count == 1, claimsBare(sentence), stands(kind, side, on: square), !isBare(kind, side, square) {
                    result.append("\(name(kind, side)) auf \(square) ist gedeckt.")
                }
            }
        }
        return result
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
