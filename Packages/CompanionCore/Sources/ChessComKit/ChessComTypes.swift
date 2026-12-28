import ChessDomain
import Foundation

// Antworten der öffentlichen Schnittstelle von Chess.com, auf das gekürzt, was die App braucht. Unbekanntes wird überlesen.

public struct ChessComPlayer: Decodable, Hashable, Sendable {
    public var username: String
    public var rating: Int?
    /// „win“ beim Sieger, sonst der Grund für Niederlage oder Remis.
    public var result: String
}

/// Eine beendete Partie aus dem Archiv eines Monats.
public struct ChessComGame: Decodable, Hashable, Sendable, Identifiable {
    /// Art und Nummer aus der Adresse, etwa „live/123456“. Beide zählen getrennt.
    public var id: String
    public var white: ChessComPlayer
    public var black: ChessComPlayer
    public var startedAt: Date
    public var endedAt: Date
    public var isRated: Bool
    /// Standardschach aus der Grundstellung, mit Zügen und nicht abgebrochen.
    public var isUsable: Bool
    /// In englischer Kurzschreibweise.
    public var moves: [String]
    /// Sekunden. `nil` bei Fernschach.
    public var clockInitial: Int?
    public var clockIncrement: Int
    /// Restzeit nach jedem Halbzug. Leer, wenn sie nicht zu jedem dabeisteht.
    public var clocks: [Duration]

    private enum CodingKeys: String, CodingKey {
        case url, pgn, white, black, rated, rules, initialSetup = "initial_setup", timeControl = "time_control", startTime = "start_time", endTime = "end_time"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let url = try container.decode(URL.self, forKey: .url)
        id = url.pathComponents.suffix(2).joined(separator: "/")
        white = try container.decode(ChessComPlayer.self, forKey: .white)
        black = try container.decode(ChessComPlayer.self, forKey: .black)
        isRated = try container.decodeIfPresent(Bool.self, forKey: .rated) ?? false
        // Bei Partien ohne Zug fehlt das PGN.
        let text = PGNText(try container.decodeIfPresent(String.self, forKey: .pgn) ?? "")
        moves = text.moves
        clocks = text.clocks
        endedAt = Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .endTime))
        // Den Beginn nennt nur Fernschach als Zahl.
        startedAt = try container.decodeIfPresent(Double.self, forKey: .startTime).map { Date(timeIntervalSince1970: $0) } ?? text.startedAt ?? endedAt
        // „600“, „600+5“ oder bei Fernschach „1/86400“.
        let control = try (container.decodeIfPresent(String.self, forKey: .timeControl) ?? "").split(separator: "+").map { Int($0) }
        clockInitial = control.first ?? nil
        clockIncrement = control.dropFirst().first.flatMap(\.self) ?? 0
        let start = try container.decodeIfPresent(String.self, forKey: .initialSetup) ?? ""
        isUsable = try container.decode(String.self, forKey: .rules) == "chess" && (start.isEmpty || start == ChessGame.standardFEN)
            && text.tags["FEN"].map { $0 == ChessGame.standardFEN } ?? true && !moves.isEmpty && white.result != "aborted"
    }

    public var outcome: GameOutcome {
        if white.result == "win" { return .win(.white, Self.reason(black.result)) }
        if black.result == "win" { return .win(.black, Self.reason(white.result)) }
        return switch white.result {
        case "stalemate": .draw(.stalemate)
        case "repetition": .draw(.repetition)
        case "50move": .draw(.fiftyMoves)
        case "insufficient": .draw(.insufficientMaterial)
        case "timevsinsufficient": .draw(.timeout)
        default: .draw(.agreement)
        }
    }

    /// `result`: was beim Verlierer steht.
    private static func reason(_ result: String) -> GameOutcome.WinReason {
        switch result {
        case "checkmated": .checkmate
        case "resigned": .resignation
        case "timeout": .timeout
        case "abandoned": .abandoned
        default: .unknown
        }
    }
}

/// Liest das PGN, wie Chess.com es schreibt: eine Hauptvariante, höchstens mit der Restzeit hinter jedem Zug.
struct PGNText {
    private(set) var tags: [String: String] = [:]
    private(set) var moves: [String] = []
    private(set) var clocks: [Duration] = []

    init(_ text: String) {
        var body = ""
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("[") {
                let parts = line.dropFirst().split(separator: "\"", omittingEmptySubsequences: false)
                if parts.count >= 2 { tags[parts[0].trimmingCharacters(in: .whitespaces)] = String(parts[1]) }
            } else {
                body += line + " "
            }
        }
        var rest = body[...]
        while let start = rest.firstIndex(of: "{") {
            read(rest[..<start])
            let end = rest[start...].firstIndex(of: "}") ?? rest.index(before: rest.endIndex)
            if let clock = Self.clock(in: rest[start...end]) { clocks.append(clock) }
            rest = rest[rest.index(after: end)...]
        }
        read(rest)
        if clocks.count != moves.count { clocks = [] }
    }

    private mutating func read(_ text: Substring) {
        for token in text.split(separator: " ") {
            // „1.“ und „1...“ stehen allein oder direkt vor dem Zug.
            let move = token.drop { $0.isNumber || $0 == "." }
            // Ergebnisse wie „1-0“ und „1/2-1/2“ beginnen danach mit einem Zeichen, das kein Zug hat.
            if let first = move.first, first.isLetter { moves.append(String(move)) }
        }
    }

    /// `[%clk 0:09:58.1]`
    private static func clock(in comment: Substring) -> Duration? {
        guard let mark = comment.range(of: "[%clk ") else { return nil }
        let parts = comment[mark.upperBound...].prefix { $0 != "]" }.split(separator: ":").map { Double($0) }
        guard parts.count == 3, let hours = parts[0], let minutes = parts[1], let seconds = parts[2] else { return nil }
        return .milliseconds(Int(((hours * 60 + minutes) * 60 + seconds) * 1000))
    }

    var startedAt: Date? {
        guard let date = tags["UTCDate"], let time = tags["UTCTime"] else { return nil }
        return try? Date("\(date.replacing(".", with: "-"))T\(time)Z", strategy: .iso8601)
    }
}
