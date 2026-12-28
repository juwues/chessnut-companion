import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ChessComError: Error, Equatable, Sendable {
    /// Unter diesem Namen gibt es kein Konto.
    case unknownPlayer
    case rateLimited
    case offline
    case cancelled
    case server(Int)
    case invalidResponse
}

/// Ein Monat, in dem ein Konto Partien beendet hat.
public struct ChessComMonth: Hashable, Sendable {
    public var year: Int
    public var month: Int
    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }
}

/// Die öffentliche Schnittstelle von Chess.com („Published Data API“). Sie kennt nur beendete Partien und nimmt keine Züge an,
/// braucht dafür aber weder Anmeldung noch Schlüssel. Anfragen gehen immer nacheinander, gleichzeitige weist Chess.com ab.
public struct ChessComClient: Sendable {
    private static let host = URL(string: "https://api.chess.com/pub/player")
    private let http: any HTTPClient

    public init(http: any HTTPClient = URLSessionHTTPClient()) { self.http = http }

    public static func isName(_ text: String) -> Bool {
        (2...30).contains(text.count) && text.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "_" || $0 == "-") }
    }

    /// Der Name in der Schreibweise, die das Konto selbst verwendet.
    public func name(of player: String) async throws -> String {
        struct Profile: Decodable { var username: String; var url: URL? }
        let profile = try await get(Profile.self, player)
        // `username` ist immer kleingeschrieben, nur die Adresse des Profils behält die Schreibweise.
        guard let spelled = profile.url?.lastPathComponent, spelled.lowercased() == profile.username.lowercased() else { return profile.username }
        return spelled
    }

    /// Monate mit Partien, der neueste zuerst.
    public func months(of player: String) async throws -> [ChessComMonth] {
        struct Archives: Decodable { var archives: [String] }
        let months = try await get(Archives.self, player, "games", "archives").archives.compactMap { address -> ChessComMonth? in
            let parts = address.split(separator: "/").suffix(2).compactMap { Int($0) }
            return parts.count == 2 ? ChessComMonth(year: parts[0], month: parts[1]) : nil
        }
        return months.sorted { ($0.year, $0.month) > ($1.year, $1.month) }
    }

    /// Partien eines Monats, zuletzt beendete zuerst.
    public func games(of player: String, in month: ChessComMonth) async throws -> [ChessComGame] {
        struct Entry: Decodable {
            var game: ChessComGame?
            init(from decoder: any Decoder) { game = try? ChessComGame(from: decoder) }
        }
        struct Games: Decodable { var games: [Entry] }
        let entries = try await get(Games.self, player, "games", String(month.year), (month.month < 10 ? "0" : "") + String(month.month)).games
        let games = entries.compactMap(\.game)
        // Eine einzelne unlesbare Partie fehlt einfach. Ist es jede, stimmt etwas mit der Antwort nicht.
        guard !games.isEmpty || entries.isEmpty else { throw ChessComError.invalidResponse }
        return games.sorted { $0.endedAt > $1.endedAt }
    }

    private func get<T: Decodable>(_ type: T.Type, _ player: String, _ path: String...) async throws -> T {
        guard Self.isName(player), let host = Self.host else { throw ChessComError.unknownPlayer }
        var request = URLRequest(url: path.reduce(host.appendingPathComponent(player.lowercased())) { $0.appendingPathComponent($1) })
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Chess.com weist Anfragen ab, die nicht sagen, von welcher App sie kommen.
        request.setValue("ChessnutCompanion/1.0", forHTTPHeaderField: "User-Agent")
        let response: HTTPResponse
        do { response = try await http.send(request) } catch {
            throw error is CancellationError || (error as? URLError)?.code == .cancelled ? ChessComError.cancelled : .offline
        }
        switch response.status {
        case 200..<300: break
        // 410: Das gab es einmal, es kommt aber nicht wieder.
        case 404, 410: throw ChessComError.unknownPlayer
        case 429: throw ChessComError.rateLimited
        default: throw ChessComError.server(response.status)
        }
        do { return try JSONDecoder().decode(type, from: response.body) } catch { throw ChessComError.invalidResponse }
    }
}
