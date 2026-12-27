import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Spricht mit der Funktion, die das Modell für eingeladene Nutzer anfragt. Anweisungen und Schemata liegen dort,
/// deshalb gehen nur Kennzeichen und Fakten hinaus. Der Code taucht in keinem Fehler auf.
struct InvitationAPI: LanguageModel {
    let url: URL
    let code: @Sendable () -> String?
    let http: any HTTPClient

    var hasAccess: Bool { code()?.isEmpty == false }

    func answer(_ task: CoachTask, facts: String, correcting: Correction?) async throws -> Data {
        var body: [String: JSONValue] = ["task": .string(task.name), "facts": .string(facts)]
        if let correcting {
            body["retry"] = .object(["draft": .string(correcting.draft), "complaint": .string(correcting.complaint)])
        }
        let response = try await post(body)
        guard response.status == 200 else { throw Self.error(response) }
        guard let result = Self.json(response)?["result"], let data = try? JSONEncoder().encode(result) else { throw CoachError.unusableAnswer }
        return data
    }

    /// Fragt ohne Aufgabe an: Die Funktion prüft zuerst den Code und lehnt dann ab, bevor sie etwas auf das Tageslimit bucht.
    func checkCode() async throws {
        let response = try await post([:])
        guard response.status == 400, Self.reason(response) == "aufgabe_unbekannt" else { throw Self.error(response) }
    }

    private func post(_ body: [String: JSONValue]) async throws -> HTTPResponse {
        guard let code = code(), !code.isEmpty else { throw CoachError.missingKey }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        // So lange darf die Funktion höchstens laufen, sie fragt das Modell notfalls zweimal.
        request.timeoutInterval = 150
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(code, forHTTPHeaderField: "x-pilot-code")
        request.httpBody = try JSONEncoder().encode(JSONValue.object(body))
        return try await http.sendToCoach(request)
    }

    private static func json(_ response: HTTPResponse) -> JSONValue? { try? JSONDecoder().decode(JSONValue.self, from: response.body) }
    private static func reason(_ response: HTTPResponse) -> String { json(response)?["error"]?.string ?? "" }

    private static func error(_ response: HTTPResponse) -> CoachError {
        let reason = reason(response)
        return switch response.status {
        case 401: .invalidKey
        case 429 where reason.hasPrefix("limit_"): .dailyLimit
        // Ohne diesen Grund stammt die Absage vom Betreiber der Funktion, der gerade zu viele Anfragen hat.
        case 429, 503, 504: .overloaded
        case 502 where reason == "antwort_leer": .unusableAnswer
        case 502: .overloaded
        default: .server(response.status, reason)
        }
    }
}
