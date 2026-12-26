import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIResponse: Decodable, Sendable {
    var content: [JSONValue]
    var stopReason: String?
    enum CodingKeys: String, CodingKey { case content, stopReason = "stop_reason" }
}

/// Ein Aufruf der Messages-API. Der Schlüssel taucht in keinem Fehler auf.
struct ClaudeAPI: Sendable {
    /// Bewusst keine Auswahl: Haiku nannte im Test in 8 von 12 Tipps nicht den besten Zug, Sonnet immer.
    static let model = "claude-sonnet-5-6"

    let apiKey: @Sendable () -> String?
    let http: any HTTPClient

    func send(system: String, messages: [JSONValue], schema: JSONValue, tools: [JSONValue]) async throws -> APIResponse {
        guard let key = apiKey(), !key.isEmpty else { throw CoachError.missingKey }
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else { throw CoachError.offline }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")

        var body: [String: JSONValue] = [
            "model": .string(Self.model),
            "max_tokens": .int(16000),
            "system": .string(system),
            "messages": .array(messages),
            "fallbacks": .string("default"),
            "output_config": .object([
                "effort": .string("low"),
                "format": .object(["type": .string("json_schema"), "schema": schema]),
            ]),
        ]
        if !tools.isEmpty {
            body["tools"] = .array(tools)
            // Nur die Werkzeugschleife schickt denselben Anfang mehrmals. Einzelanfragen würden den Aufschlag umsonst zahlen.
            body["cache_control"] = .object(["type": .string("ephemeral")])
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys  // gleiche Bytes, damit der Prompt-Cache greift
        request.httpBody = try encoder.encode(JSONValue.object(body))

        let response: HTTPResponse
        do {
            response = try await http.send(request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CoachError.offline
        }

        switch response.status {
        case 200:
            guard let decoded = try? JSONDecoder().decode(APIResponse.self, from: response.body) else {
                throw CoachError.unusableAnswer
            }
            return decoded
        case 401, 403: throw CoachError.invalidKey
        case 429: throw CoachError.rateLimited
        case 503, 529: throw CoachError.overloaded
        default:
            let error = try? JSONDecoder().decode(JSONValue.self, from: response.body)
            let message = error?["error"]?["message"]?.string ?? ""
            throw CoachError.server(response.status, message.replacingOccurrences(of: key, with: "***"))
        }
    }
}
