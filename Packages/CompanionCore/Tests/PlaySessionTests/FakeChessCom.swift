import ChessComKit
import ChessDomain
import Foundation
import Synchronization
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Chess.com zum Anfassen: Monate mit Partien, alles andere gibt es dort nicht.
final class FakeChessCom: HTTPClient {
    private struct State {
        /// „2026/12“ und die Partien darin.
        var months: [String: [String]] = [:]
        var requests: [String] = []
        var status = 200
    }

    private let state = Mutex(State())
    var client: ChessComClient { ChessComClient(http: self) }
    /// Ohne den gemeinsamen Anfang, also etwa „ich/games/archives“.
    var requests: [String] { state.withLock { $0.requests } }

    func fill(_ month: String, _ games: String...) { state.withLock { $0.months[month] = games } }
    /// Gilt für alle Anfragen. 0: keine Verbindung.
    func answer(_ status: Int) { state.withLock { $0.status = status } }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let path = (request.url?.path ?? "").replacing("/pub/player/", with: "")
        return try state.withLock { state in
            state.requests.append(path)
            if state.status == 0 { throw URLError(.notConnectedToInternet) }
            let body: String? = if path == "ich" {
                #"{"username":"ich","url":"https://www.chess.com/member/Ich"}"#
            } else if path == "ich/games/archives" {
                #"{"archives":[\#(state.months.keys.sorted().map { "\"https://api.chess.com/pub/player/ich/games/\($0)\"" }.joined(separator: ","))]}"#
            } else {
                state.months[path.replacing("ich/games/", with: "")].map { #"{"games":[\#($0.joined(separator: ","))]}"# }
            }
            return HTTPResponse(status: body == nil ? 404 : state.status, body: Data((body ?? "").utf8))
        }
    }

    /// `end`: Sekunden seit 1970, dient auch als Nummer.
    static func game(_ end: Int, white: String = "Ich", black: String = "Anna", results: (String, String) = ("win", "checkmated"), rules: String = "chess") -> String {
        let moves = ["e4", "e5", "Bc4", "Nc6", "Qh5", "Nf6", "Qxf7#"], left = ["0:10:00", "0:10:00", "0:09:50", "0:09:40", "0:09:30", "0:09:20", "0:09:10.5"]
        let pgn = zip(moves, left).map { "\($0) {[%clk \($1)]}" }.joined(separator: " ")
        return #"{"url":"https://www.chess.com/game/live/\#(end)","pgn":"[UTCDate \"2026.12.01\"]\n[UTCTime \"18:30:11\"]\n\n\#(pgn) 1-0\n","time_control":"600+5","end_time":\#(end),"rated":true,"rules":"\#(rules)","white":{"rating":1210,"result":"\#(results.0)","username":"\#(white)"},"black":{"rating":1320,"result":"\#(results.1)","username":"\#(black)"}}"#
    }
}
