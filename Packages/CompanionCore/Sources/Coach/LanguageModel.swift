import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Was ein Sprachmodell für den Coach formuliert. Die Kennzeichen kennt auch die Funktion hinter dem Einladungscode.
enum CoachTask: Sendable {
    case hints, mistake, report
    case question(CoachQuestion)

    var name: String {
        switch self {
        case .hints: "hints"
        case .mistake: "mistake"
        case .report: "report"
        case .question(let question): question.rawValue
        }
    }

    var instructions: String {
        switch self {
        case .hints: Prompts.hints
        case .mistake: Prompts.mistake
        case .report: Prompts.report
        case .question(let question): Prompts.answer(to: question)
        }
    }

    var schema: JSONValue {
        switch self {
        case .hints: Prompts.hintSchema
        case .mistake: Prompts.mistakeSchema
        case .report: Prompts.reportSchema
        case .question: Prompts.messageSchema
        }
    }
}

/// Die eine Korrekturrunde: der erste Entwurf und was die App daran widerlegt hat.
struct Correction: Sendable {
    var draft: String
    var complaint: String
}

/// Ein Zugang zu einem Sprachmodell. Was gefragt und wie die Antwort geprüft wird, entscheidet `ModelCoach`, gleich für jeden Zugang.
protocol LanguageModel: Sendable {
    var hasAccess: Bool { get }
    /// JSON nach `task.schema`.
    func answer(_ task: CoachTask, facts: String, correcting: Correction?) async throws -> Data
}

extension HTTPClient {
    /// Übersetzt, was schon vor einer Antwort scheitert, in `CoachError`.
    func sendToCoach(_ request: URLRequest) async throws -> HTTPResponse {
        // Ohne eigene Angaben schickt iOS App-Name, Systemversion und die Sprachen des Geräts mit. Das hat der Nutzer nicht erlaubt.
        var request = request
        request.setValue("coach", forHTTPHeaderField: "user-agent")
        request.setValue("de", forHTTPHeaderField: "accept-language")
        do {
            return try await send(request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut, .cannotConnectToHost: throw CoachError.overloaded
            default: throw CoachError.offline
            }
        }
    }
}
