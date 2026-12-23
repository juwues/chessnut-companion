import Analysis
import ChessDomain
import EngineKit
import Foundation

/// Die Fakten, auf die sich Claude stützen darf (C2). Figurenbuchstaben deutsch.
enum FactPack {
    static func text(game: ChessGame, evaluation: PositionEvaluation, player: Side, playerElo: Int) -> String {
        let board = game.placement
        let toMove = game.sideToMove
        var lines = [
            "Stellung (FEN): \(game.fen)",
            "Am Zug: \(name(toMove))",
            "Spieler: \(name(player)), Stärke etwa \(playerElo)",
            "Letzte Züge: \(recentMoves(game))",
            "Material: \(material(board))",
        ]
        for side in [player, player.opposite] {
            let hanging = Attacks.hanging(side, in: board).compactMap { square in
                board[square].map { "\(name($0.kind)) \(square)" }
            }
            if !hanging.isEmpty {
                lines.append("Angegriffen und ungedeckt (\(name(side))): \(hanging.joined(separator: ", "))")
            }
        }
        if let outcome = game.outcome {
            lines.append("Die Partie ist beendet: \(outcome.pgnResult)")
        }
        if game.checkedKing != nil { lines.append("\(name(toMove)) steht im Schach.") }
        lines += threats(game, player: player)
        if !evaluation.lines.isEmpty {
            lines.append("Beste Varianten (Bewertung in Bauern aus Sicht des Spielers):")
            for (index, line) in evaluation.lines.prefix(3).enumerated() {
                let score = describe(line.score, sideToMove: toMove, player: player)
                lines.append("\(index + 1). \(score): \(german(game.san(forLine: line.pv).prefix(8)))")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func describe(_ score: Score, sideToMove: Side, player: Side) -> String {
        let own = sideToMove == player
        switch score {
        case .centipawns(let value):
            let pawns = Double(own ? value : -value) / 100
            return String(format: "%+.2f", pawns).replacingOccurrences(of: ".", with: ",")
        case .mate(let moves):
            let forPlayer = (moves > 0) == own
            if moves == 0 { return own ? "du bist matt" : "Gegner ist matt" }
            return "Matt in \(abs(moves)) \(forPlayer ? "für dich" : "gegen dich")"
        }
    }

    static func german(_ san: some Sequence<String>) -> String {
        san.map(GermanNotation.display).joined(separator: " ")
    }

    static func name(_ side: Side) -> String { side == .white ? "Weiß" : "Schwarz" }

    static func name(_ kind: PieceKind) -> String {
        switch kind {
        case .pawn: "Bauer"
        case .knight: "Springer"
        case .bishop: "Läufer"
        case .rook: "Turm"
        case .queen: "Dame"
        case .king: "König"
        }
    }

    private static func recentMoves(_ game: ChessGame) -> String {
        let recent = game.moves.suffix(6)
        guard !recent.isEmpty else { return "keine" }
        return recent.map {
            "\($0.number)\($0.side == .white ? "." : "...") \(GermanNotation.display($0.san))"
        }.joined(separator: " ")
    }

    private static func material(_ board: Placement) -> String {
        let values: [PieceKind: Int] = [.pawn: 1, .knight: 3, .bishop: 3, .rook: 5, .queen: 9, .king: 0]
        let balance = board.pieces.reduce(0) {
            $0 + (values[$1.piece.kind] ?? 0) * ($1.piece.side == .white ? 1 : -1)
        }
        if balance == 0 { return "ausgeglichen" }
        return "\(name(balance > 0 ? .white : .black)) hat \(abs(balance)) Bauerneinheiten mehr"
    }

    /// Schach- und Mattmöglichkeiten der Seite am Zug und, was die Gegenseite als Nächstes droht.
    private static func threats(_ game: ChessGame, player: Side) -> [String] {
        var result: [String] = []
        for (position, isThreat) in [(ChessGame(fen: game.fen), false), (flipped(game), true)] {
            guard let position else { continue }
            let san = position.legalMoves.flatMap { position.san(forLine: [$0.uci]) }.sorted()
            let mates = san.filter { $0.hasSuffix("#") }
            let checks = san.filter { $0.hasSuffix("+") }
            let actor = position.sideToMove == player ? "Du" : "Gegner"
            let verb = actor == "Du" ? (isThreat ? "drohst" : "kannst") : (isThreat ? "droht" : "kann")
            let suffix = isThreat ? "" : " geben"
            if !mates.isEmpty { result.append("\(actor) \(verb) Matt\(suffix): \(german(mates))") }
            if !checks.isEmpty { result.append("\(actor) \(verb) Schach\(suffix): \(german(checks))") }
        }
        return result
    }

    /// Dieselbe Stellung mit der Gegenseite am Zug; `nil` bei Schach.
    static func flipped(_ game: ChessGame) -> ChessGame? {
        guard game.checkedKing == nil else { return nil }
        var fields = game.fen.split(separator: " ").map(String.init)
        guard fields.count == 6 else { return nil }
        fields[1] = fields[1] == "w" ? "b" : "w"
        fields[3] = "-"
        return ChessGame(fen: fields.joined(separator: " "))
    }
}
