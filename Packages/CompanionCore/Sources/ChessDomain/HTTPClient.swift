import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPResponse: Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data
    public init(status: Int, headers: [String: String] = [:], body: Data) {
        self.status = status
        self.headers = headers
        self.body = body
    }
}

/// Netzwerkzugriff hinter einem Protokoll, damit Dienste ohne Internet testbar sind.
public protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

public struct URLSessionHTTPClient: HTTPClient {
    public init() {}

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (key, value) in http?.allHeaderFields ?? [:] { headers["\(key)".lowercased()] = "\(value)" }
        return HTTPResponse(status: http?.statusCode ?? 0, headers: headers, body: data)
    }
}

/// Antworten, die über lange Zeit Zeile für Zeile eintreffen.
public protocol HTTPLineClient: Sendable {
    /// Kehrt zurück, sobald der Status da ist. Danach kommt jede nicht leere Zeile einzeln.
    /// Wer aufhört zu lesen, beendet die Verbindung.
    func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, any Error>)
}

#if !canImport(FoundationNetworking)
extension URLSessionHTTPClient: HTTPLineClient {
    public func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, any Error>) {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let lines = AsyncThrowingStream<String, any Error> { continuation in
            let reader = Task {
                do {
                    for try await line in bytes.lines where !line.isEmpty { continuation.yield(line) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                reader.cancel()
                bytes.task.cancel()
            }
        }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, lines)
    }
}
#endif
