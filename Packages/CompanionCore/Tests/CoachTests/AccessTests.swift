import ChessDomain
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing
@testable import Coach

private func result(_ value: Any) -> HTTPResponse { HTTPResponse(status: 200, body: Data(object(["result": value]).utf8)) }
private func refusal(_ status: Int, _ reason: String) -> HTTPResponse { HTTPResponse(status: status, body: Data(object(["error": reason]).utf8)) }
private let knownCode = refusal(400, "aufgabe_unbekannt")

private final class MemoryStore: CoachSecretStore {
    private let secrets: Mutex<[CoachAccess: String]>
    private let isBroken: Bool
    init(_ secrets: [CoachAccess: String] = [:], isBroken: Bool = false) { self.secrets = Mutex(secrets); self.isBroken = isBroken }
    func secret(for access: CoachAccess) -> String? { secrets.withLock { $0[access] } }
    func setSecret(_ secret: String?, for access: CoachAccess) throws {
        if isBroken { throw CocoaError(.fileWriteUnknown) }
        secrets.withLock { $0[access] = secret }
    }
}

@Suite struct InvitationTests {
    private func coach(_ http: FakeHTTP) -> ModelCoach {
        ModelCoach(model: InvitationAPI(url: URL(string: "https://coach.example")!, code: { "geheim" }, http: http), analyzer: FakeAnalyzer())
    }

    private func hints(_ http: FakeHTTP) async throws -> HintSet {
        try await coach(http).hints(following: CoachMessage(text: "Was fehlt noch?"), for: opening(), evaluation: openingEvaluation, player: .white, playerElo: 1200)
    }

    private func ask(_ http: FakeHTTP) async throws -> CoachMessage {
        try await coach(http).answer(.keyPoint, on: 1, of: kingWalkReview(), in: kingWalk(), player: .white, playerElo: 1200)
    }

    /// Anweisungen und Schema liegen bei der Funktion, gesendet werden nur Kennzeichen und Fakten.
    @Test func sendsTaskAndFacts() async throws {
        let http = FakeHTTP([result(["idee": "Denk an deine Leichtfiguren.", "loesung": "Springer nach f3 entwickelt eine Figur."])])
        #expect(try await hints(http).idea.text == "Denk an deine Leichtfiguren.")
        let request = await http.requests[0], body = await http.body(0)
        #expect(request.url?.absoluteString == "https://coach.example")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-pilot-code") == "geheim")
        // Sonst setzte iOS App-Name, Systemversion und Sprachen des Geräts ein.
        #expect(request.value(forHTTPHeaderField: "user-agent") == "coach")
        #expect(request.value(forHTTPHeaderField: "accept-language") == "de")
        #expect(Set(body.keys) == ["task", "facts"])
        #expect(body["task"] as? String == "hints")
        #expect((body["facts"] as? String)?.contains("Was fehlt noch?") == true)
    }

    @Test func tasksHaveTheNamesTheServiceKnows() {
        let tasks = [CoachTask.hints, .mistake, .report] + CoachQuestion.allCases.map(CoachTask.question)
        #expect(tasks.map(\.name) == ["hints", "mistake", "report", "warningSign", "opponentIdea", "keyPoint"])
    }

    /// Dieselbe Prüfung wie mit Claude: Der falsche Entwurf geht einmal samt Einwand zurück.
    @Test func correctionCarriesDraftAndComplaint() async throws {
        let wrong = "Der Turm auf d4 steht gut."
        let http = FakeHTTP([result(["text": wrong, "arrows": [], "marks": []]), result(["text": "Entwickle deine Figuren.", "arrows": [], "marks": []])])
        #expect(try await ask(http).text == "Entwickle deine Figuren.")
        let first = await http.body(0), second = await http.body(1)
        #expect(second["task"] as? String == "keyPoint")
        #expect(second["facts"] as? String == first["facts"] as? String)
        let retry = second["retry"] as? [String: String]
        #expect(retry?["draft"] == wrong)
        #expect(retry?["complaint"]?.hasPrefix("Das stimmt so nicht") == true)
    }

    @Test(arguments: [
        (refusal(401, "code_ungueltig"), CoachError.invalidKey), (refusal(429, "limit_person"), .dailyLimit), (refusal(429, "limit_gesamt"), .dailyLimit),
        (refusal(429, "too many requests"), .overloaded), (refusal(502, "antwort_leer"), .unusableAnswer), (refusal(503, "nicht_erreichbar"), .overloaded),
        (HTTPResponse(status: 404, body: Data()), .server(404, "")), (HTTPResponse(status: 200, body: Data("kaputt".utf8)), .unusableAnswer),
    ])
    func errors(response: HTTPResponse, expected: CoachError) async {
        await #expect(throws: expected) { _ = try await hints(FakeHTTP([response])) }
    }

    /// Ein träger Dienst ist keine fehlende Internetverbindung.
    @Test func timeoutIsNotOffline() async {
        await #expect(throws: CoachError.overloaded) { _ = try await hints(FakeHTTP(failure: URLError(.timedOut))) }
        await #expect(throws: CoachError.offline) { _ = try await hints(FakeHTTP(failure: URLError(.notConnectedToInternet))) }
    }
}

@MainActor @Suite struct CoachAccountTests {
    private func account(_ store: MemoryStore, _ http: FakeHTTP = FakeHTTP(), host: String? = "coach.example") -> CoachAccount {
        CoachAccount(host: host, store: store, http: http)
    }

    @Test func withoutAccessThereIsNoCoach() {
        let account = account(MemoryStore())
        #expect(account.access == nil)
        #expect(account.coach(analyzer: FakeAnalyzer()) == nil)
    }

    /// Wer schon mit eigenem Schlüssel verbunden war, bleibt es.
    @Test func keepsAnEarlierKey() {
        let account = account(MemoryStore([.claude: "sk-geheim"]))
        #expect(account.access == .claude)
        #expect(account.coach(analyzer: FakeAnalyzer()) != nil)
    }

    @Test func checksTheCodeAndReplacesTheKey() async throws {
        let store = MemoryStore([.claude: "sk-geheim"]), http = FakeHTTP([knownCode]), account = account(store, http)
        try await account.connect(.invitation, secret: " code \n")
        #expect(account.access == .invitation && !account.isConnecting)
        #expect(store.secret(for: .invitation) == "code")
        #expect(store.secret(for: .claude) == nil)
        // Ohne Aufgabe und ohne Fakten, sonst zählte die Prüfung zum Tageslimit.
        #expect(await http.body(0).isEmpty)
    }

    @Test(arguments: [(refusal(401, "code_ungueltig"), CoachError.invalidKey), (refusal(400, "bad request"), .server(400, "bad request"))])
    func refusedCodeChangesNothing(response: HTTPResponse, expected: CoachError) async {
        let store = MemoryStore([.claude: "sk-geheim"]), account = account(store, FakeHTTP([response]))
        await #expect(throws: expected) { try await account.connect(.invitation, secret: "falsch") }
        #expect(account.access == .claude && !account.isConnecting)
        #expect(store.secret(for: .invitation) == nil)
    }

    @Test func ownKeyIsStoredWithoutRequest() async throws {
        let store = MemoryStore([.invitation: "code"]), http = FakeHTTP(), account = account(store, http)
        #expect(account.access == .invitation)
        try await account.connect(.claude, secret: "sk-geheim")
        #expect(account.access == .claude)
        #expect(store.secret(for: .invitation) == nil)
        #expect(await http.requests.isEmpty)
    }

    /// Eine laufende Partie hält ihren Coach fest. Getrennt darf er trotzdem nichts mehr senden.
    @Test func disconnectingStopsRunningCoaches() async throws {
        let http = FakeHTTP(), account = account(MemoryStore([.invitation: "code"]), http)
        let coach = try #require(account.coach(analyzer: FakeAnalyzer()))
        try account.disconnect()
        #expect(account.access == nil)
        await #expect(throws: CoachError.missingKey) {
            _ = try await coach.hints(following: CoachMessage(text: "?"), for: opening(), evaluation: openingEvaluation, player: .white, playerElo: 1200)
        }
        #expect(await http.requests.isEmpty)
    }

    @Test func failingStoreStaysDisconnected() async {
        let account = account(MemoryStore(isBroken: true))
        await #expect(throws: CocoaError.self) { try await account.connect(.claude, secret: "sk-geheim") }
        #expect(account.access == nil)
    }

    /// Ohne Adresse im Build zählt auch ein gespeicherter Code nicht.
    @Test(arguments: [nil, ""]) func withoutHostOnlyTheOwnKeyCounts(host: String?) {
        #expect(!account(MemoryStore(), host: host).offersInvitation)
        #expect(account(MemoryStore([.invitation: "code", .claude: "sk-geheim"]), host: host).access == .claude)
        #expect(account(MemoryStore([.invitation: "code"]), host: host).access == nil)
    }
}
