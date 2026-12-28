import ChessDomain
import EngineKit
import Foundation
import LichessKit
import Synchronization
import Testing
@testable import PlaySession
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor private final class Drawer: LichessCredentialStore {
    var content: LichessCredentials?
    var isBroken = false
    init(_ content: LichessCredentials?) { self.content = content }
    func load() -> LichessCredentials? { content }
    func save(_ credentials: LichessCredentials?) throws {
        if isBroken { throw CocoaError(.fileWriteNoPermission) }
        content = credentials
    }
}

/// Hält jede Ablage an, bis der Test sie freigibt.
private final class SlowImport: HTTPClient, HTTPLineClient {
    let lichess: FakeLichess
    private let isHeld = Mutex(true)
    init(_ lichess: FakeLichess) { self.lichess = lichess }
    func release() { isHeld.withLock { $0 = false } }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let response = try await lichess.send(request)
        while request.url?.path == "/api/import", isHeld.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
        return response
    }

    func lines(_ request: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, any Error>) { try await lichess.lines(request) }
}

@MainActor private final class Desk {
    let lichess = FakeLichess()
    let store: Drawer
    let library: GameLibrary
    let account: LichessAccount
    private(set) var failures: [String] = []
    private(set) var signOuts = 0

    init(signedIn: Bool = true, scopes: [String]? = [LichessOAuth.playScope], http: ((FakeLichess) -> any HTTPClient & HTTPLineClient)? = nil) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = Drawer(signedIn ? LichessCredentials(name: "Ich", token: LichessToken(accessToken: "alt", expiresAt: .distantFuture, scopes: scopes)) : nil)
        library = GameLibrary(archive: GameArchive(directory: folder.appendingPathComponent("Games")),
                              recordings: RecordingArchive(directory: folder.appendingPathComponent("Recordings")))
        account = LichessAccount(store: store, http: http?(lichess) ?? lichess,
                                 uploads: UploadQueue(fileURL: folder.appendingPathComponent("uploads.json")), library: library)
        account.onFailure = { [unowned self] what, _ in failures.append(what) }
        account.onSignOut = { [unowned self] in signOuts += 1 }
    }

    /// Meldet sich an, als hätte der Nutzer auf der Seite von Lichess zugestimmt.
    func signIn(as name: String = "Anna") async {
        lichess.reply("/api/token", #"{"access_token":"neu","expires_in":3600}"#)
        lichess.reply("/api/account", #"{"id":"\#(name.lowercased())","username":"\#(name)"}"#)
        await account.signIn { try Self.answer(to: $0, with: "code=abc") }
    }

    static func answer(to page: URL, with result: String) throws -> URL {
        let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
        return try #require(URL(string: "\(LichessOAuth.redirectURI)?\(result)&state=\(state)"))
    }

    /// Eine Partie in der Bibliothek, die sich ablegen ließe.
    func finishedGame() -> GameRecord {
        let moves = ["f2f3", "e7e5", "g2g4", "d8h4"].compactMap { ChessMove(uci: $0) }
        let record = GameRecord(opponent: .stockfish(elo: 1500), playerSide: .white, moves: moves, outcome: .win(.black, .checkmate))
        library.add(record)
        return record
    }
}

@MainActor @Suite struct LichessAccountTests {
    private let imported = #"{"id":"abc","url":"https://lichess.org/abc"}"#
    private let link = URL(string: "https://lichess.org/abc")

    // MARK: - Anmeldung

    @Test func signingInIsRemembered() async {
        let desk = Desk(signedIn: false)
        #expect(desk.account.name == nil && !desk.account.canPlay && desk.account.client == nil)
        await desk.signIn()
        #expect(desk.account.name == "Anna" && desk.account.canPlay && desk.account.client != nil)
        #expect(desk.store.content?.name == "Anna" && desk.store.content?.token.accessToken == "neu")
        #expect(!desk.account.isSigningIn && desk.account.problem == nil)
        #expect(desk.lichess.count("DELETE /api/token") == 0)
    }

    @Test func storedSignInCounts() {
        #expect(Desk().account.name == "Ich")
        #expect(Desk().account.canPlay)
    }

    @Test func oldSignInWithoutPlayScopeOnlyStoresGames() async {
        let desk = Desk(scopes: nil)
        #expect(!desk.account.canPlay)
        desk.lichess.reply("/api/import", imported)
        let game = desk.finishedGame()
        desk.account.upload(game)
        await eventually("abgelegt") { desk.library[game.id]?.lichessURL == link }
    }

    /// Eine Partie von Chess.com landet nicht ungefragt bei Lichess.
    @Test func leavesGamesFromOtherPlatforms() async {
        let desk = Desk()
        var other = GameRecord(online: OnlineGame(id: "live/1", opponentName: "Anna", platform: .chessCom), playerSide: .white)
        other.outcome = .win(.white, .resignation)
        desk.library.add(other)
        desk.account.upload(other)
        desk.lichess.reply("/api/import", imported)
        let own = desk.finishedGame()
        desk.account.upload(own)
        await eventually("abgelegt") { desk.library[own.id]?.lichessURL == link }
        #expect(desk.library[other.id]?.lichessURL == nil && desk.lichess.count("POST /api/import") == 1)
    }

    @Test func agreeingAgainRevokesTheOldSignIn() async {
        let desk = Desk(scopes: nil)
        await desk.signIn(as: "Ich")
        #expect(desk.account.canPlay)
        await eventually("widerrufen") { desk.lichess.count("DELETE /api/token") == 1 }
        #expect(desk.signOuts == 0)
    }

    @Test func cancellingChangesNothing() async {
        let desk = Desk()
        await desk.account.signIn { _ in throw LichessError.cancelled }
        await desk.account.signIn { try Desk.answer(to: $0, with: "error=access_denied") }
        #expect(desk.account.problem == nil && desk.account.name == "Ich" && desk.failures.isEmpty)
    }

    @Test func failedSignInKeepsTheOldOne() async {
        let desk = Desk()
        desk.lichess.answer("/api/token", 500)
        await desk.signIn()
        #expect(desk.account.problem == .signInFailed && desk.account.name == "Ich")
        #expect(desk.failures == ["Bei Lichess anmelden"])
    }

    @Test func signInThatCannotBeStoredDoesNotCount() async {
        let desk = Desk(signedIn: false)
        desk.store.isBroken = true
        await desk.signIn()
        #expect(desk.account.problem == .signInFailed && desk.account.name == nil)
    }

    @Test func signingOutRevokes() async {
        let desk = Desk()
        desk.account.signOut()
        #expect(desk.account.name == nil && !desk.account.canPlay && desk.account.client == nil)
        #expect(desk.store.content == nil && desk.signOuts == 1 && desk.account.problem == nil)
        await eventually("widerrufen") { desk.lichess.count("DELETE /api/token") == 1 }
    }

    // MARK: - Partien ablegen

    @Test func finishedGameGetsItsLink() async {
        let desk = Desk()
        desk.lichess.reply("/api/import", imported)
        let game = desk.finishedGame()
        desk.account.upload(game)
        await eventually("abgelegt") { desk.library[game.id]?.lichessURL == link }
    }

    @Test func nothingToStore() async throws {
        let desk = Desk()
        var stored = desk.finishedGame()
        stored.lichessURL = link
        desk.account.upload(stored)
        desk.account.upload(GameRecord(opponent: .stockfish(elo: 1500), playerSide: .white))
        let guest = Desk(signedIn: false)
        guest.account.upload(guest.finishedGame())
        try await Task.sleep(for: .milliseconds(50))
        #expect(desk.lichess.requests.isEmpty && guest.lichess.requests.isEmpty)
    }

    @Test func offlineGameFollowsLaterUnlessDeleted() async throws {
        let desk = Desk()
        desk.lichess.setOffline(true)
        let kept = desk.finishedGame(), deleted = desk.finishedGame()
        // Nacheinander: Läuft schon ein Versuch, startet der zweite keinen eigenen.
        desk.account.upload(kept)
        await eventually("versucht") { desk.failures.count == 1 }
        desk.account.upload(deleted)
        await eventually("noch einmal versucht") { desk.failures.count == 2 }
        #expect(desk.account.name == "Ich")
        desk.account.forget(deleted.id)
        desk.lichess.setOffline(false)
        desk.lichess.reply("/api/import", imported)
        let before = desk.lichess.count("POST /api/import")
        desk.account.retryUploads()
        await eventually("nachgeholt") { desk.library[kept.id]?.lichessURL == link }
        try await Task.sleep(for: .milliseconds(50))
        #expect(desk.lichess.count("POST /api/import") == before + 1)
    }

    @Test func rejectedSignInEnds() async {
        let desk = Desk()
        desk.lichess.answer("/api/import", 401)
        desk.account.upload(desk.finishedGame())
        await eventually("abgemeldet") { desk.account.problem == .rejected }
        #expect(desk.account.name == nil && desk.signOuts == 1)
    }

    /// Die Antwort gilt der alten Anmeldung, nicht der, die es inzwischen gibt.
    @Test func lateRejectionSparesTheNewSignIn() async {
        var slow: SlowImport?
        let desk = Desk { lichess in
            let http = SlowImport(lichess)
            slow = http
            return http
        }
        desk.lichess.answer("/api/import", 401)
        desk.account.upload(desk.finishedGame())
        await eventually("unterwegs") { desk.lichess.count("POST /api/import") == 1 }
        await desk.signIn(as: "Ich")
        slow?.release()
        await eventually("abgewiesen") { desk.failures == ["Partie bei Lichess ablegen"] }
        #expect(desk.account.name == "Ich" && desk.account.problem == nil)
    }
}
