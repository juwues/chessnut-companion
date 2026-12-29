import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIResponse: Decodable, Sendable {
    var content: [JSONValue]
    var stopReason: String?
    var usage: Usage?
    enum CodingKeys: String, CodingKey { case content, stopReason = "stop_reason", usage }

    struct Usage: Decodable, Sendable {
        var input: Int?
        var output: Int?
        var cacheRead: Int?
        var cacheWrite: Int?
        enum CodingKeys: String, CodingKey {
            case input = "input_tokens", output = "output_tokens", cacheRead = "cache_read_input_tokens", cacheWrite = "cache_creation_input_tokens"
        }
    }
}

/// Ein Aufruf der Messages-API. Der Schlüssel taucht in keinem Fehler auf.
struct ClaudeAPI: LanguageModel {
    /// Bewusst keine Auswahl: Haiku nannte im Test in 8 von 12 Tipps nicht den besten Zug, Sonnet immer.
    static let model = "claude-sonnet-5-6"

    let apiKey: @Sendable () -> String?
    let http: any HTTPClient

    var hasAccess: Bool { apiKey()?.isEmpty == false }

    func answer(_ task: CoachTask, facts: String, correcting: Correction?) async throws -> Data {
        var messages = [Self.message(facts)]
        if let correcting { messages += [Self.message(correcting.draft, role: "assistant"), Self.message(correcting.complaint)] }
        for _ in 0..<2 {
            let response = try await send(system: task.instructions, messages: messages, schema: task.schema)
            switch response.stopReason {
            // Nur diese Absage kann beim zweiten Mal gelingen.
            case "schema_enforcement_failed": continue
            case "refusal": throw CoachError.refused
            case "max_tokens": throw CoachError.unusableAnswer
            default:
                guard let text = response.content.last(where: { $0["type"]?.string == "text" })?["text"]?.string else { throw CoachError.unusableAnswer }
                return Data(text.utf8)
            }
        }
        throw CoachError.unusableAnswer
    }

    private static func message(_ text: String, role: String = "user") -> JSONValue {
        .object(["role": .string(role), "content": .string(text)])
    }

    /// `extra`: weitere Felder der Anfrage, etwa Werkzeuge.
    func send(system: String, messages: [JSONValue], schema: JSONValue, extra: [String: JSONValue] = [:]) async throws -> APIResponse {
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
        body.merge(extra) { $1 }
        request.httpBody = try JSONEncoder().encode(JSONValue.object(body))

        let response = try await http.sendToCoach(request)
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
