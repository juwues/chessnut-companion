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
            (.status(401, ""), .unauthorized), (.status(403, ""), .server(403)), (.status(429, ""), .rateLimited), (.status(503, ""), .server(503)),
            (.status(200, "<html>"), .invalidResponse), (.failure(.notConnectedToInternet), .offline),
            (.failure(.cancelled), .cancelled),
        ]
        for (reply, expected) in cases {
            await #expect(throws: expected) { try await LichessClient(token: "t", http: FakeHTTP([reply])).importGame(pgn: "1. e4") }
        }
    }
}

/// So wie sie `/api/games/user` liefert.
private func archived(_ id: String, _ more: String = #""status":"resign","winner":"white""#, variant: String = "standard", moves: String = "e4 e5 Nf3") -> String {
    #"{"id":"\#(id)","rated":true,"variant":"\#(variant)","speed":"blitz","perf":"blitz","createdAt":1796156195394,"lastMoveAt":1796156580174,"source":"lobby","players":{"white":{"user":{"name":"Anna","title":"LM","id":"anna"},"rating":1550},"black":{"aiLevel":3}},"moves":"\#(moves)","clock":{"initial":300,"increment":3,"totalTime":420},"clocks":[30003,30003,29000],\#(more)}"#
}

@Suite struct ArchiveTests {
    @Test func readsGames() async throws {
        let http = FakeHTTP([.status(200, [archived("a"), "kaputt", archived("b", #""status":"aborted""#), archived("c", variant: "chess960"),
                                          archived("d", #""status":"mate","winner":"black","initialFen":"8/8""#), archived("e", moves: "")].joined(separator: "\n") + "\n")])
        let games = try await LichessClient(token: "t", http: http).games(of: "Anna", before: Date(timeIntervalSince1970: 1_796_156_195.394), count: 20)
        #expect(games.map(\.id) == ["a", "b", "c", "d", "e"] && games.filter(\.isUsable).map(\.id) == ["a"])
        #expect(games[0].white == LichessPlayer(id: "anna", name: "Anna", rating: 1550) && games[0].black.name == "Stockfish, Stufe 3" && games[0].black.id == nil)
        #expect(games[0].moves == ["e4", "e5", "Nf3"] && games[0].clockInitial == 300 && games[0].clocks.last == 29000 && games[0].isRated && !games[0].isFriend)
        #expect(games[0].outcome(of: ChessGame()) == .win(.white, .resignation))
        let request = http.requests[0]
        #expect(request.url?.absoluteString == "https://lichess.org/api/games/user/Anna?max=20&clocks=true&until=1796156195393")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/x-ndjson")
    }

    @Test func emptyAndUnreadable() async throws {
        #expect(try await LichessClient(token: "t", http: FakeHTTP([.status(200, "")])).games(of: "anna", count: 5).isEmpty)
        await #expect(throws: LichessError.invalidResponse) { try await LichessClient(token: "t", http: FakeHTTP([.status(200, "<html>")])).games(of: "anna", count: 5) }
    }
}

@Suite struct InvitationTests {
    /// Erstellt wird ohne Token, weil Lichess sonst eine weitere Berechtigung verlangt. Erst das Annehmen macht sie zur eigenen.
    @Test func createsAnonymouslyThenJoins() async throws {
        let http = FakeHTTP([.status(200, #"{"id":"XEGK1xcK","url":"https://lichess.org/game/XEGK1xcK","challenger":null,"open":{}}"#), .status(200, #"{"ok":true}"#)])
        let invitation = try await LichessClient(token: "t", http: http)
            .invite(minutes: 10, increment: 5, isRated: false, side: .black, until: Date(timeIntervalSince1970: 100))
        #expect(invitation == LichessInvitation(id: "XEGK1xcK", url: URL(string: "https://lichess.org/game/XEGK1xcK")!))
        let (create, join) = (http.requests[0], http.requests[1])
        #expect(create.url?.path == "/api/challenge/open" && create.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(body(create) == "clock.limit=600&clock.increment=5&rated=false&expiresAt=100000")
        #expect(join.url?.absoluteString == "https://lichess.org/api/challenge/XEGK1xcK/accept?color=black" && join.httpMethod == "POST")
        #expect(join.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func guestsHaveNoName() throws {
        func name(_ json: String) throws -> String { try JSONDecoder().decode(LichessPlayer.self, from: Data(json.utf8)).name }
        #expect(try name(#"{"id":null,"username":"Anonymous"}"#) == "Gast")
        #expect(try name(#"{"id":"anonymous","username":"Anonymous"}"#) == "Anonymous")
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
        #expect(try await first.enqueue(gameID: id, pgn: "1. e4", account: "anna"))
        #expect(try await !first.enqueue(gameID: id, pgn: "1. e4", account: "anna"))
        let http = FakeHTTP([imported])
        let results = await queue().process(using: client(http), account: "anna")
        #expect(results.map(\.gameID) == [id])
        #expect((try? results.first?.result.get().id) == "abc")
        let third = queue()
        #expect(try await !third.enqueue(gameID: id, pgn: "1. e4", account: "anna"))
        #expect(await third.process(using: client(http), account: "anna").isEmpty)
        #expect(await third.pendingGameIDs.isEmpty)
        #expect(http.requests.count == 1)
    }

    @Test func pausesAfterRateLimit() async throws {
        let queue = queue()
        try await queue.enqueue(gameID: UUID(), pgn: "a", account: "anna")
        try await queue.enqueue(gameID: UUID(), pgn: "b", account: "anna")
        let http = FakeHTTP([.status(429, "")])
        #expect(await queue.process(using: client(http), account: "anna").count == 1)
        clock.advance(59)
        #expect(await self.queue().process(using: client(http), account: "anna").isEmpty)
        #expect(http.requests.count == 1)
        clock.advance(2)
        http.add(imported); http.add(imported)
        #expect(await queue.process(using: client(http), account: "anna").count == 2)
        #expect(await queue.pendingGameIDs.isEmpty)
    }

    @Test(arguments: [(FakeHTTP.Reply.failure(.notConnectedToInternet), LichessError.offline),
                      (.status(401, ""), .unauthorized), (.status(502, ""), .server(502))])
    private func keepsItems(reply: FakeHTTP.Reply, error: LichessError) async throws {
        let queue = queue()
        let ids = [UUID(), UUID()]
        for id in ids { try await queue.enqueue(gameID: id, pgn: "a", account: "anna") }
        let results = await queue.process(using: client(FakeHTTP([reply])), account: "anna")
        #expect(results.count == 1)
        #expect(throws: error) { try results[0].result.get() }
        #expect(await self.queue().pendingGameIDs == ids)
    }

    /// Was unter einem Konto vorgemerkt wurde, landet nie in einem anderen, wartet dort aber auch nicht im Weg.
    @Test func waitsForItsAccount() async throws {
        let mine = UUID(), other = UUID()
        try await queue().enqueue(gameID: mine, pgn: "a", account: "anna")
        let queue = queue()
        try await queue.enqueue(gameID: other, pgn: "b", account: "bert")
        #expect(await queue.process(using: client(FakeHTTP([imported])), account: "bert").map(\.gameID) == [other])
        #expect(await queue.pendingGameIDs == [mine])
        #expect(await queue.process(using: client(FakeHTTP([imported])), account: "anna").map(\.gameID) == [mine])
    }

    /// Dateien aus der Zeit, als die Vormerkung ihr Konto noch nicht kannte.
    @Test func readsItemsWithoutAccount() async throws {
        let id = UUID()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"pending":[{"gameID":"\#(id.uuidString)","pgn":"a"}],"done":[]}"#.utf8).write(to: file)
        #expect(await queue().process(using: client(FakeHTTP([imported])), account: "anna").map(\.gameID) == [id])
    }

    @Test func forgetsDeletedGames() async throws {
        let id = UUID()
        let queue = queue()
        try await queue.enqueue(gameID: id, pgn: "a", account: "anna")
        try await queue.remove(gameID: id)
        #expect(await self.queue().pendingGameIDs.isEmpty)
        #expect(await queue.process(using: client(FakeHTTP([imported])), account: "anna").isEmpty)
    }

    @Test func dropsPermanentFailureAndContinues() async throws {
        let queue = queue()
        let bad = UUID(), good = UUID()
        try await queue.enqueue(gameID: bad, pgn: "x", account: "anna")
        try await queue.enqueue(gameID: good, pgn: "a", account: "anna")
        let results = await queue.process(using: client(FakeHTTP([.status(400, ""), imported])), account: "anna")
        #expect(results.map(\.gameID) == [bad, good])
        #expect(throws: LichessError.server(400)) { try results[0].result.get() }
        #expect(await queue.pendingGameIDs.isEmpty)
    }
}
