import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum LichessError: Error, Equatable, Sendable {
    case unauthorized
    case rateLimited
    case offline
    case server(Int)
    case cancelled
    case invalidResponse
}

public struct LichessToken: Codable, Hashable, Sendable {
    public var accessToken: String
    public var expiresAt: Date
    /// Fehlt bei Anmeldungen aus der Zeit, als die App nur Partien gespeichert hat.
    public var scopes: [String]?
    public init(accessToken: String, expiresAt: Date, scopes: [String]? = nil) {
        self.accessToken = accessToken
        self.expiresAt = expiresAt
        self.scopes = scopes
    }

    public var canPlay: Bool { scopes?.contains(LichessOAuth.playScope) ?? false }
}

public struct LichessAccount: Codable, Hashable, Sendable {
    public var id: String
    public var username: String
    public init(id: String, username: String) {
        self.id = id
        self.username = username
    }
}

public struct LichessImport: Codable, Hashable, Sendable {
    public var id: String
    public var url: URL
    public init(id: String, url: URL) {
        self.id = id
        self.url = url
    }
}

enum LichessHTTP {
    static let host = URL(string: "https://lichess.org")

    static func request(_ path: String, method: String = "GET", token: String? = nil, query: [(String, String)] = [], form: [(String, String)]? = nil) throws -> URLRequest {
        guard var url = host?.appendingPathComponent(path) else { throw LichessError.invalidResponse }
        if !query.isEmpty { url.append(queryItems: query.map { URLQueryItem(name: $0.0, value: $0.1) }) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let form {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(form.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&").utf8)
        }
        return request
    }

    /// Nur die unreservierten ASCII-Zeichen bleiben stehen; `CharacterSet.alphanumerics` ließe auch Umlaute durch.
    private static func encode(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func send(_ request: URLRequest, with http: any HTTPClient) async throws -> Data {
        let response: HTTPResponse
        do { response = try await http.send(request) } catch { throw connectionError(error) }
        try check(response.status)
        return response.body
    }

    /// Hält die Verbindung offen und übersetzt jede Zeile mit `read`. Zeilen, die niemand braucht, liefern dort `nil`.
    static func stream<T: Sendable>(_ request: URLRequest, with http: any HTTPLineClient,
                                    read: @escaping @Sendable (Data) -> T?) async throws -> AsyncThrowingStream<T, any Error> {
        var request = request
        // Lichess meldet sich alle paar Sekunden mit einer leeren Zeile. Bleibt die aus, ist die Verbindung tot.
        request.timeoutInterval = 25
        let response: (status: Int, lines: AsyncThrowingStream<String, any Error>)
        do { response = try await http.lines(request) } catch { throw connectionError(error) }
        try check(response.status)
        let lines = response.lines
        return AsyncThrowingStream { continuation in
            let reader = Task {
                do {
                    for try await line in lines { if let value = read(Data(line.utf8)) { continuation.yield(value) } }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: connectionError(error))
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
    }

    private static func connectionError(_ error: any Error) -> LichessError {
        error is CancellationError || (error as? URLError)?.code == .cancelled ? .cancelled : .offline
    }

    private static func check(_ status: Int) throws {
        switch status {
        case 200..<300: break
        // 403 verbietet nur diese eine Anfrage, die Anmeldung gilt weiter.
        case 401: throw LichessError.unauthorized
        case 429: throw LichessError.rateLimited
        default: throw LichessError.server(status)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw LichessError.invalidResponse }
    }
}
