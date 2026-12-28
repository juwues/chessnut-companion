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

    public func account() async throws -> LichessProfile {
        let request = try LichessHTTP.request("api/account", token: token)
        return try LichessHTTP.decode(LichessProfile.self, from: await LichessHTTP.send(request, with: http))
    }

    public func importGame(pgn: String) async throws -> LichessImport {
        let request = try LichessHTTP.request("api/import", method: "POST", token: token, form: [("pgn", pgn)])
        return try LichessHTTP.decode(LichessImport.self, from: await LichessHTTP.send(request, with: http))
    }

    /// Beendete Partien eines Kontos, zuletzt begonnene zuerst. `before`: nur solche, die davor begannen.
    public func games(of user: String, before: Date? = nil, count: Int) async throws -> [LichessArchivedGame] {
        // Kein Filter nach Tempo oder Variante: Dafür fragt Lichess den Suchindex, und dort fehlen die neuesten Partien noch.
        var query = [("max", "\(count)"), ("clocks", "true")]
        if let before { query.append(("until", "\(Int((before.timeIntervalSince1970 * 1000).rounded()) - 1)")) }
        var request = try LichessHTTP.request("api/games/user/\(user)", token: token, query: query)
        request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        let lines = try await LichessHTTP.send(request, with: http).split(separator: UInt8(ascii: "\n"))
        let games = lines.compactMap { try? JSONDecoder().decode(LichessArchivedGame.self, from: Data($0)) }
        // Eine einzelne unlesbare Partie fehlt einfach. Ist es jede, stimmt etwas mit der Antwort nicht.
        guard !games.isEmpty || lines.isEmpty else { throw LichessError.invalidResponse }
        return games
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

    /// Erstellt einen Link, über den irgendjemand gegen dich antritt, auch ohne Konto.
    /// `side`: eigene Farbe, `nil` überlässt sie dem Los.
    public func invite(minutes: Int, increment: Int, isRated: Bool, side: Side?, until: Date) async throws -> LichessInvitation {
        // Ohne Token: Angemeldet verlangte Lichess dafür eine weitere Berechtigung.
        let request = try LichessHTTP.request("api/challenge/open", method: "POST", form: [
            ("clock.limit", "\(minutes * 60)"), ("clock.increment", "\(increment)"), ("rated", "\(isRated)"),
            ("expiresAt", "\(Int(until.timeIntervalSince1970 * 1000))"),
        ])
        let invitation = try LichessHTTP.decode(LichessInvitation.self, from: await LichessHTTP.send(request, with: http))
        // Wer zuerst annimmt, gilt als Herausforderer. Damit gehört sie dir und lässt sich auch zurückziehen.
        let query = side.map { [("color", $0.rawValue)] } ?? []
        _ = try await LichessHTTP.send(LichessHTTP.request("api/challenge/\(invitation.id)/accept", method: "POST", token: token, query: query), with: http)
        return invitation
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
