import ChessDomain
import Foundation
import Synchronization
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import ChessComKit

private final class FakeHTTP: HTTPClient {
    private let state: Mutex<(replies: [(Int, String)], addresses: [String])>
    init(_ replies: (Int, String)...) { state = Mutex((replies, [])) }
    var addresses: [String] { state.withLock { $0.addresses } }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let reply = state.withLock { state -> (Int, String)? in
            state.addresses.append(request.url?.absoluteString ?? "")
            return state.replies.isEmpty ? nil : state.replies.removeFirst()
        }
        guard let reply else { throw URLError(.notConnectedToInternet) }
        return HTTPResponse(status: reply.0, body: Data(reply.1.utf8))
    }
}

/// Aufbau wie im Archiv, das PGN mit Kopf, Uhren und Ergebnis.
private func game(_ id: Int, kind: String = "live", white: String = "win", black: String = "resigned", rules: String = "chess", control: String = "600+5",
                  moves: String = #"1. e4 {[%clk 0:10:05]} 1... e5 {[%clk 0:10:03.4]} 2. Nf3 {[%clk 0:09:58.1]} 1-0"#, header: String = "", more: String = "") -> String {
    let pgn = "[Event \"Live Chess\"]\n[Site \"Chess.com\"]\n[UTCDate \"2026.12.01\"]\n[UTCTime \"18:30:11\"]\n\(header)[Link \"https://www.chess.com/game/live/1\"]\n\n\(moves)\n"
    let text = String(decoding: (try? JSONEncoder().encode(pgn)) ?? Data(), as: UTF8.self)
    return #"{"url":"https://www.chess.com/game/\#(kind)/\#(id)","pgn":\#(text),"time_control":"\#(control)","end_time":\#(1_796_150_000 + id),"rated":true,"tcn":"mC","uuid":"u","initial_setup":"","fen":"","time_class":"rapid","rules":"\#(rules)","white":{"rating":1210,"result":"\#(white)","@id":"https://api.chess.com/pub/player/anna","username":"Anna","uuid":"a"},"black":{"rating":1180,"result":"\#(black)","@id":"https://api.chess.com/pub/player/ben","username":"Ben","uuid":"b"}\#(more)}"#
}

private func read(_ games: String...) async throws -> [ChessComGame] {
    try await ChessComClient(http: FakeHTTP((200, #"{"games":[\#(games.joined(separator: ","))]}"#))).games(of: "anna", in: ChessComMonth(year: 2026, month: 12))
}

@Suite struct ChessComClientTests {
    @Test func findsTheSpellingOfAName() async throws {
        let http = FakeHTTP((200, #"{"username":"anna_b","url":"https://www.chess.com/member/Anna_B","status":"basic"}"#), (200, #"{"username":"ben"}"#))
        #expect(try await ChessComClient(http: http).name(of: "ANNA_b") == "Anna_B")
        #expect(try await ChessComClient(http: http).name(of: "ben") == "ben")
        #expect(http.addresses == ["https://api.chess.com/pub/player/anna_b", "https://api.chess.com/pub/player/ben"])
    }

    @Test func monthsNewestFirst() async throws {
        let http = FakeHTTP((200, #"{"archives":["https://api.chess.com/pub/player/anna/games/2025/11","https://api.chess.com/pub/player/anna/games/2026/02","quatsch"]}"#), (200, #"{"games":[]}"#))
        let client = ChessComClient(http: http), months = try await client.months(of: "Anna")
        #expect(months == [ChessComMonth(year: 2026, month: 2), ChessComMonth(year: 2025, month: 11)])
        #expect(try await client.games(of: "Anna", in: months[0]).isEmpty)
        #expect(http.addresses == ["https://api.chess.com/pub/player/anna/games/archives", "https://api.chess.com/pub/player/anna/games/2026/02"])
    }

    @Test(arguments: [(404, ChessComError.unknownPlayer), (410, .unknownPlayer), (429, .rateLimited), (503, .server(503)), (200, .invalidResponse)])
    func problems(status: Int, error: ChessComError) async {
        await #expect(throws: error) { try await ChessComClient(http: FakeHTTP((status, "[]"))).months(of: "anna") }
    }

    /// Ein Name mit Schrägstrich führte sonst zu einer anderen Adresse.
    @Test func asksOnlyForPossibleNames() async {
        let http = FakeHTTP()
        await #expect(throws: ChessComError.unknownPlayer) { try await ChessComClient(http: http).name(of: "anna/games") }
        #expect(http.addresses.isEmpty)
        await #expect(throws: ChessComError.offline) { try await ChessComClient(http: http).name(of: "anna") }
    }
}

@Suite struct ChessComGameTests {
    @Test func readsAGame() async throws {
        let games = try await read(game(1), #"{"url":"kaputt"}"#, game(2, kind: "daily", control: "1/86400", more: #","start_time":1796000000"#))
        #expect(games.map(\.id) == ["daily/2", "live/1"], "zuletzt beendete zuerst")
        let live = games[1]
        #expect(live.white.username == "Anna" && live.white.rating == 1210 && live.black.username == "Ben")
        #expect(live.moves == ["e4", "e5", "Nf3"] && live.isUsable && live.isRated)
        #expect(live.clocks == [.seconds(605), .milliseconds(603_400), .milliseconds(598_100)])
        #expect(live.clockInitial == 600 && live.clockIncrement == 5)
        #expect(live.startedAt == Date(timeIntervalSince1970: 1_796_149_811) && live.endedAt == Date(timeIntervalSince1970: 1_796_150_001))
        #expect(games[0].clockInitial == nil && games[0].startedAt == Date(timeIntervalSince1970: 1_796_000_000))
    }

    @Test func readsMovesWithoutClocks() async throws {
        let text = "1. e4 e5 2. Bc4 {ohne Uhr} 2... Nc6 3.Qh5 Nf6 4. Qxf7# 1-0"
        let game = try #require(try await read(game(1, moves: text)).first)
        #expect(game.moves == ["e4", "e5", "Bc4", "Nc6", "Qh5", "Nf6", "Qxf7#"] && game.clocks.isEmpty)
        let castling = PGNText("12. O-O O-O-O 13. bxa8=Q+ $1 1/2-1/2")
        #expect(castling.moves == ["O-O", "O-O-O", "bxa8=Q+"])
        #expect(PGNText("1. e4 {offen").moves == ["e4"] && PGNText("").moves.isEmpty)
    }

    @Test func otherChessIsNotUsable() async throws {
        let position = #"[SetUp "1"]\#n[FEN "8/8/4k3/8/8/4K3/4P3/8 w - - 0 1"]\#n"#
        let games = try await read(game(1, rules: "chess960"), game(2, header: position), game(3, moves: "1-0"), game(4, kind: "daily"), game(5, white: "aborted", black: "aborted"))
        #expect(games.filter(\.isUsable).map(\.id) == ["daily/4"])
    }

    @Test(arguments: [("win", "checkmated", GameOutcome.win(.white, .checkmate)), ("resigned", "win", .win(.black, .resignation)), ("timeout", "win", .win(.black, .timeout)),
                      ("win", "abandoned", .win(.white, .abandoned)), ("win", "neu", .win(.white, .unknown)), ("agreed", "agreed", .draw(.agreement)),
                      ("repetition", "repetition", .draw(.repetition)), ("stalemate", "stalemate", .draw(.stalemate)), ("insufficient", "insufficient", .draw(.insufficientMaterial)),
                      ("50move", "50move", .draw(.fiftyMoves)), ("timevsinsufficient", "timevsinsufficient", .draw(.timeout))])
    func outcomes(white: String, black: String, outcome: GameOutcome) async throws {
        #expect(try await read(game(1, white: white, black: black)).first?.outcome == outcome)
    }
}
