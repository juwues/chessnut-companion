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
    public init(accessToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.expiresAt = expiresAt
    }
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

    static func request(_ path: String, method: String = "GET", token: String? = nil, form: [(String, String)]? = nil) throws -> URLRequest {
        guard let url = host?.appendingPathComponent(path) else { throw LichessError.invalidResponse }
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
        do {
            response = try await http.send(request)
        } catch is CancellationError {
            throw LichessError.cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw LichessError.cancelled
        } catch {
            throw LichessError.offline
        }
        switch response.status {
        case 200..<300: return response.body
        case 401, 403: throw LichessError.unauthorized
        case 429: throw LichessError.rateLimited
        default: throw LichessError.server(response.status)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw LichessError.invalidResponse }
    }
}
