import Testing
import Foundation
import Synchronization
import ChessDomain
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import LichessKit

fileprivate final class FakeHTTP: HTTPClient {
    enum Reply: Sendable {
        case status(Int, String)
        case failure(URLError.Code)
    }

    private let state: Mutex<(replies: [Reply], requests: [URLRequest])>
    init(_ replies: [Reply] = []) { state = Mutex((replies, [])) }
    var requests: [URLRequest] { state.withLock { $0.requests } }
    func add(_ reply: Reply) { state.withLock { $0.replies.append(reply) } }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let reply = state.withLock { state -> Reply in
            state.requests.append(request)
            return state.replies.isEmpty ? .status(500, "") : state.replies.removeFirst()
        }
        switch reply {
        case .status(let code, let body): return HTTPResponse(status: code, body: Data(body.utf8))
        case .failure(let code): throw URLError(code)
        }
    }
}

private final class Clock: Sendable {
    private let date = Mutex(Date(timeIntervalSince1970: 1_000))
    var now: Date { date.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { date.withLock { $0 += seconds } }
}

private let imported = FakeHTTP.Reply.status(200, #"{"id":"abc","url":"https://lichess.org/abc"}"#)

private func body(_ request: URLRequest) -> String {
    String(decoding: request.httpBody ?? Data(), as: UTF8.self)
}

private func query(_ url: URL) -> [String: String] {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

@Suite struct OAuthTests {
    // Beispiel aus RFC 7636, Anhang B.
    let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"

    @Test func challengeAndURL() throws {
        let oauth = LichessOAuth(http: FakeHTTP(), verifier: verifier, state: "xyz")
        let url = oauth.authorizationURL
        #expect(url.host == "lichess.org" && url.path == "/oauth")
        #expect(query(url) == [
            "response_type": "code", "client_id": "io.github.juwues.chessnutcompanion",
            "redirect_uri": "io.github.juwues.chessnutcompanion://lichess", "code_challenge_method": "S256",
            "code_challenge": "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "state": "xyz", "scope": "board:play",
        ])
    }

    /// Wer sich vor den Online-Partien angemeldet hat, bleibt angemeldet, muss dem Spielen aber noch zustimmen.
    @Test func earlierTokenCannotPlay() throws {
        let earlier = try JSONDecoder().decode(LichessToken.self, from: Data(#"{"accessToken":"lio_t","expiresAt":150}"#.utf8))
        #expect(!earlier.canPlay)
        #expect(LichessToken(accessToken: "lio_t", expiresAt: Date(), scopes: ["board:play"]).canPlay)
    }

    @Test func randomValuesDiffer() {
        let a = LichessOAuth(http: FakeHTTP()), b = LichessOAuth(http: FakeHTTP())
        #expect(a.verifier != b.verifier && a.state != b.state)
        #expect(a.verifier.count == 43)
        #expect(a.verifier.allSatisfy { $0.isLetter || $0.isNumber || "-_".contains($0) })
    }

    @Test func callback() throws {
        let oauth = LichessOAuth(http: FakeHTTP(), verifier: verifier, state: "xyz")
        func code(_ text: String) throws -> String { try oauth.code(from: URL(string: text)!) }
        #expect(try code("io.github.juwues.chessnutcompanion://lichess?code=liu_1&state=xyz") == "liu_1")
        #expect(throws: LichessError.invalidResponse) { try code("io.github.juwues.chessnutcompanion://lichess?code=liu_1&state=evil") }
        #expect(throws: LichessError.invalidResponse) { try code("io.github.juwues.chessnutcompanion://lichess?code=liu_1") }
        #expect(throws: LichessError.cancelled) { try code("io.github.juwues.chessnutcompanion://lichess?error=access_denied&state=xyz") }
        #expect(throws: LichessError.invalidResponse) { try code("io.github.juwues.chessnutcompanion://lichess?error=server_error&state=xyz") }
    }

    @Test func exchangeAndRevoke() async throws {
        let http = FakeHTTP([.status(200, #"{"token_type":"Bearer","access_token":"lio_t","expires_in":100}"#), .status(204, "")])
        let oauth = LichessOAuth(http: http, verifier: verifier, state: "xyz", now: { Date(timeIntervalSince1970: 50) })
        let token = try await oauth.exchange(code: "liu_1")
        #expect(token == LichessToken(accessToken: "lio_t", expiresAt: Date(timeIntervalSince1970: 150), scopes: ["board:play"]))
        try await oauth.revoke(token)
        let requests = http.requests
        #expect(requests[0].url?.absoluteString == "https://lichess.org/api/token" && requests[0].httpMethod == "POST")
        #expect(body(requests[0]) == "grant_type=authorization_code&code=liu_1&code_verifier=\(verifier)"
            + "&redirect_uri=io.github.juwues.chessnutcompanion%3A%2F%2Flichess&client_id=io.github.juwues.chessnutcompanion")
        #expect(requests[1].httpMethod == "DELETE" && requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer lio_t")
    }

    @Test func exchangeFailure() async {
        let oauth = LichessOAuth(http: FakeHTTP([.status(400, #"{"error":"invalid_grant"}"#)]))
        await #expect(throws: LichessError.server(400)) { try await oauth.exchange(code: "x") }
    }
}

@Suite struct ClientTests {
    @Test func account() async throws {
        let http = FakeHTTP([.status(200, #"{"id":"anna","username":"Anna","perfs":{}}"#)])
        let account = try await LichessClient(token: "t", http: http).account()
        #expect(account == LichessAccount(id: "anna", username: "Anna"))
        #expect(http.requests[0].url?.path == "/api/account")
        #expect(http.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func importEncodesForm() async throws {
        let http = FakeHTTP([imported])
        let result = try await LichessClient(token: "t", http: http).importGame(pgn: "1. e4+ & a=b\nJürgen %")
        #expect(result == LichessImport(id: "abc", url: URL(string: "https://lichess.org/abc")!))
        #expect(body(http.requests[0]) == "pgn=1.%20e4%2B%20%26%20a%3Db%0AJ%C3%BCrgen%20%25")
        #expect(http.requests[0].value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
    }

    @Test func errors() async {
        let cases: [(FakeHTTP.Reply, LichessError)] = [
            (.status(401, ""), .unauthorized), (.status(429, ""), .rateLimited), (.status(503, ""), .server(503)),
            (.status(200, "<html>"), .invalidResponse), (.failure(.notConnectedToInternet), .offline),
            (.failure(.cancelled), .cancelled),
        ]
        for (reply, expected) in cases {
            await #expect(throws: expected) { try await LichessClient(token: "t", http: FakeHTTP([reply])).importGame(pgn: "1. e4") }
        }
    }
}

@Suite struct QueueTests {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("queue-\(UUID().uuidString)/q.json")
    private let clock = Clock()

    private func queue() -> UploadQueue { UploadQueue(fileURL: file, now: { [clock] in clock.now }) }
    private func client(_ http: FakeHTTP) -> LichessClient { LichessClient(token: "t", http: http) }

    @Test func importsOnceAcrossRestarts() async throws {
        let id = UUID()
        let first = queue()
        #expect(try await first.enqueue(gameID: id, pgn: "1. e4"))
        #expect(try await !first.enqueue(gameID: id, pgn: "1. e4"))
        let http = FakeHTTP([imported])
        let results = await queue().process(using: client(http))
        #expect(results.map(\.gameID) == [id])
        #expect((try? results.first?.result.get().id) == "abc")
        let third = queue()
        #expect(try await !third.enqueue(gameID: id, pgn: "1. e4"))
        #expect(await third.process(using: client(http)).isEmpty)
        #expect(await third.pendingGameIDs.isEmpty)
        #expect(http.requests.count == 1)
    }

    @Test func pausesAfterRateLimit() async throws {
        let queue = queue()
        try await queue.enqueue(gameID: UUID(), pgn: "a")
        try await queue.enqueue(gameID: UUID(), pgn: "b")
        let http = FakeHTTP([.status(429, "")])
        #expect(await queue.process(using: client(http)).count == 1)
        clock.advance(59)
        #expect(await self.queue().process(using: client(http)).isEmpty)
        #expect(http.requests.count == 1)
        clock.advance(2)
        http.add(imported); http.add(imported)
        #expect(await queue.process(using: client(http)).count == 2)
        #expect(await queue.pendingGameIDs.isEmpty)
    }

    @Test(arguments: [(FakeHTTP.Reply.failure(.notConnectedToInternet), LichessError.offline),
                      (.status(401, ""), .unauthorized), (.status(502, ""), .server(502))])
    private func keepsItems(reply: FakeHTTP.Reply, error: LichessError) async throws {
        let queue = queue()
        let ids = [UUID(), UUID()]
        for id in ids { try await queue.enqueue(gameID: id, pgn: "a") }
        let results = await queue.process(using: client(FakeHTTP([reply])))
        #expect(results.count == 1)
        #expect(throws: error) { try results[0].result.get() }
        #expect(await self.queue().pendingGameIDs == ids)
    }

    @Test func dropsPermanentFailureAndContinues() async throws {
        let queue = queue()
        let bad = UUID(), good = UUID()
        try await queue.enqueue(gameID: bad, pgn: "x")
        try await queue.enqueue(gameID: good, pgn: "a")
        let results = await queue.process(using: client(FakeHTTP([.status(400, ""), imported])))
        #expect(results.map(\.gameID) == [bad, good])
        #expect(throws: LichessError.server(400)) { try results[0].result.get() }
        #expect(await queue.pendingGameIDs.isEmpty)
    }
}
