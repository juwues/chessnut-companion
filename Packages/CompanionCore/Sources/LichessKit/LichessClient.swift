import ChessDomain
import Foundation

public struct LichessClient: Sendable {
    private let token: String
    private let http: any HTTPClient
    private let streaming: (any HTTPLineClient)?

    /// Ohne `streaming` lassen sich Partien ablegen, aber keine spielen.
    public init(token: String, http: any HTTPClient = URLSessionHTTPClient(), streaming: (any HTTPLineClient)? = nil) {
        self.token = token
        self.http = http
        self.streaming = streaming
    }

    public func account() async throws -> LichessAccount {
        let request = try LichessHTTP.request("api/account", token: token)
        return try LichessHTTP.decode(LichessAccount.self, from: await LichessHTTP.send(request, with: http))
    }

    public func importGame(pgn: String) async throws -> LichessImport {
        let request = try LichessHTTP.request("api/import", method: "POST", token: token, form: [("pgn", pgn)])
        return try LichessHTTP.decode(LichessImport.self, from: await LichessHTTP.send(request, with: http))
    }

    // MARK: - Partie finden

    /// Meldet zuerst alles, was schon offen ist, dann jede Neuigkeit. Je Anmeldung gibt es nur einen solchen Strom, der neueste gewinnt.
    public func events() async throws -> AsyncThrowingStream<LichessEvent, any Error> {
        try await stream("api/stream/event") { try? JSONDecoder().decode(LichessEvent.self, from: $0) }
    }

    /// Partien, die gerade laufen.
    public func ongoingGames() async throws -> [LichessGameStart] {
        struct Response: Decodable { var nowPlaying: [LichessGameStart] }
        let request = try LichessHTTP.request("api/account/playing", token: token)
        return try LichessHTTP.decode(Response.self, from: await LichessHTTP.send(request, with: http)).nowPlaying
    }

    /// Sucht einen Zufallsgegner, solange der Strom gelesen wird. Er endet, wenn jemand annimmt oder die Suche abläuft.
    public func seek(minutes: Int, increment: Int, isRated: Bool) async throws -> AsyncThrowingStream<Never, any Error> {
        try await stream("api/board/seek", form: [("time", "\(minutes)"), ("increment", "\(increment)"), ("rated", "\(isRated)")]) { _ in nil }
    }

    /// Fordert jemanden heraus. Die Herausforderung steht, solange der Strom gelesen wird.
    /// `side`: eigene Farbe, `nil` überlässt sie dem Los.
    public func challenge(_ name: String, minutes: Int, increment: Int, isRated: Bool, side: Side?) async throws -> AsyncThrowingStream<LichessChallengeUpdate, any Error> {
        try await stream("api/challenge/\(name)", form: [
            ("clock.limit", "\(minutes * 60)"), ("clock.increment", "\(increment)"), ("rated", "\(isRated)"),
            ("color", side?.rawValue ?? "random"), ("keepAliveStream", "true"),
        ]) { try? JSONDecoder().decode(LichessChallengeUpdate.self, from: $0) }
    }

    public func accept(challenge id: String) async throws { try await post("api/challenge/\(id)/accept") }
    public func decline(challenge id: String) async throws { try await post("api/challenge/\(id)/decline") }
    public func cancel(challenge id: String) async throws { try await post("api/challenge/\(id)/cancel") }

    // MARK: - Partie spielen

    /// Zuerst der ganze Stand, dann jede Änderung. Endet mit der Partie.
    public func game(_ id: String) async throws -> AsyncThrowingStream<LichessGameUpdate, any Error> {
        try await stream("api/board/game/stream/\(id)") { try? JSONDecoder().decode(LichessGameUpdate.self, from: $0) }
    }

    public func play(_ move: ChessMove, in game: String) async throws { try await post("api/board/game/\(game)/move/\(move.uci)") }
    public func abort(_ game: String) async throws { try await post("api/board/game/\(game)/abort") }
    public func resign(_ game: String) async throws { try await post("api/board/game/\(game)/resign") }
    /// Bietet Remis an, nimmt es an oder lehnt es ab.
    public func draw(_ isWanted: Bool, in game: String) async throws { try await post("api/board/game/\(game)/draw/\(isWanted ? "yes" : "no")") }
    /// Bittet darum, den letzten Zug zurückzunehmen, erlaubt es oder lehnt es ab.
    public func takeBack(_ isWanted: Bool, in game: String) async throws { try await post("api/board/game/\(game)/takeback/\(isWanted ? "yes" : "no")") }
    public func claimVictory(_ game: String) async throws { try await post("api/board/game/\(game)/claim-victory") }

    private func post(_ path: String) async throws {
        _ = try await LichessHTTP.send(LichessHTTP.request(path, method: "POST", token: token), with: http)
    }

    private func stream<T: Sendable>(_ path: String, form: [(String, String)]? = nil,
                                     read: @escaping @Sendable (Data) -> T?) async throws -> AsyncThrowingStream<T, any Error> {
        guard let streaming else { throw LichessError.offline }
        var request = try LichessHTTP.request(path, method: form == nil ? "GET" : "POST", token: token, form: form)
        request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        return try await LichessHTTP.stream(request, with: streaming, read: read)
    }
}
