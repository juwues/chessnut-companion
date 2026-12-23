import Foundation

public enum PGN {
    /// `comments` ordnet dem Halbzug-Index (0 = erster Zug) einen Kommentar zu.
    public static func write(_ game: ChessGame, tags: [(String, String)], comments: [Int: String] = [:]) -> String {
        let result = game.outcome?.pgnResult ?? "*"
        var allTags = tags.filter { $0.0 != "Result" && $0.0 != "FEN" && $0.0 != "SetUp" }
        allTags.append(("Result", result))
        if game.startFEN != ChessGame.standardFEN {
            allTags.append(("SetUp", "1"))
            allTags.append(("FEN", game.startFEN))
        }
        let header = allTags.map { "[\($0.0) \"\(escape($0.1))\"]" }.joined(separator: "\n")

        var tokens: [String] = []
        var needsNumber = true
        for (index, played) in game.moves.enumerated() {
            if played.side == .white {
                tokens.append("\(played.number).")
            } else if needsNumber {
                tokens.append("\(played.number)...")
            }
            tokens.append(played.san)
            needsNumber = false
            if let comment = comments[index] {
                tokens.append("{ \(comment.replacingOccurrences(of: "}", with: ")").replacingOccurrences(of: "\n", with: " ")) }")
                needsNumber = true
            }
        }
        tokens.append(result)
        return header + "\n\n" + tokens.joined(separator: " ") + "\n"
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
