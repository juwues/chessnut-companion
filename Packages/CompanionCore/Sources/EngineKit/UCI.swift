import ChessDomain

public struct UCIInfo: Equatable, Sendable {
    public var depth: Int
    public var multiPV: Int
    public var score: Score
    public var pv: [String]

    public init(depth: Int, multiPV: Int, score: Score, pv: [String]) {
        self.depth = depth
        self.multiPV = multiPV
        self.score = score
        self.pv = pv
    }
}

public enum UCIMessage: Equatable, Sendable {
    case info(UCIInfo)
    /// `nil` bei `(none)`.
    case bestMove(ChessMove?)
    case uciOK, readyOK
    case engineError(String)
}

public enum UCIParser {
    /// `nil` für alles, was die App nicht braucht.
    public static func parse(_ line: String) -> UCIMessage? {
        let errorPrefix = "info string StockfishEmbedded error"
        if line.hasPrefix(errorPrefix) {
            return .engineError(String(line.dropFirst(errorPrefix.count).drop { $0 == ":" || $0 == " " }))
        }
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        switch words.first {
        case "uciok": return .uciOK
        case "readyok": return .readyOK
        case "bestmove": return words.count > 1 ? .bestMove(ChessMove(uci: words[1])) : nil
        case "info": return info(words)
        default: return nil
        }
    }

    private static func info(_ words: [String]) -> UCIMessage? {
        var depth: Int?
        var multiPV = 1
        var score: Score?
        var pv: [String] = []
        var index = 1
        while index < words.count {
            let next = index + 1 < words.count ? words[index + 1] : ""
            switch words[index] {
            case "string", "lowerbound", "upperbound": return nil
            case "depth": depth = Int(next); index += 1
            case "multipv": multiPV = Int(next) ?? 1; index += 1
            case "score":
                guard index + 2 < words.count, let value = Int(words[index + 2]) else { return nil }
                if next == "cp" { score = .centipawns(value) } else if next == "mate" { score = .mate(value) }
                index += 2
            case "pv":
                pv = Array(words[(index + 1)...])
                index = words.count
            default: break
            }
            index += 1
        }
        guard let depth, let score, !pv.isEmpty else { return nil }
        return .info(UCIInfo(depth: depth, multiPV: multiPV, score: score, pv: pv))
    }
}

/// Zeilenkanal zu einer UCI-Engine. `lines` bleibt über `stop` und erneutes `start` derselbe Strom.
public protocol UCITransport: Sendable {
    var lines: AsyncStream<String> { get }
    func start() async
    func send(_ command: String) async
    func stop() async
}
