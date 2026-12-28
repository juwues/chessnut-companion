#if DEBUG
import ChessDomain
import Foundation

/// Spielt für UI-Tests das öffentliche Archiv von Chess.com. Es kennt nur ein Konto.
struct DemoChessCom: HTTPClient {
    static let userName = "Springer_64"

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        try await Task.sleep(for: .milliseconds(500))
        let path = request.url?.path ?? "", player = "/pub/player/\(Self.userName.lowercased())"
        let body: String? = switch path {
        case player: #"{"username":"\#(Self.userName.lowercased())","url":"https://www.chess.com/member/\#(Self.userName)"}"#
        case "\(player)/games/archives": #"{"archives":["https://api.chess.com\#(player)/games/2026/11","https://api.chess.com\#(player)/games/2026/12"]}"#
        case "\(player)/games/2026/12": #"{"games":[\#((0..<20).map(Self.game).joined(separator: ","))]}"#
        case "\(player)/games/2026/11": #"{"games":[\#((20..<23).map(Self.game).joined(separator: ","))]}"#
        default: nil
        }
        return HTTPResponse(status: body == nil ? 404 : 200, body: Data((body ?? #"{"code":0,"message":"not found"}"#).utf8))
    }

    private static func game(_ index: Int) -> String {
        let opera = "1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7 8. Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7 14. Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+ Nxb8 17. Rd8#"
        let rivals = ["Mila_K", "SchnellerTurm", "jonas1987", "Rochade_Rosa"]
        let moves = index % 3 == 0 ? opera : "1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7#", isWhite = index % 2 == 0
        // Fester Tag, damit Screenshots vergleichbar bleiben.
        let end = 1_797_500_000 - index * 86_400
        func seat(_ name: String, _ rating: Int, _ result: String) -> String { #"{"username":"\#(name)","rating":\#(rating),"result":"\#(result)"}"# }
        func player(_ isMe: Bool, _ result: String) -> String { isMe ? seat(userName, 1130, result) : seat(rivals[index % 4], 1090 + index * 7, result) }
        return #"{"url":"https://www.chess.com/game/live/\#(100_000 + index)","pgn":"[Event \"Live Chess\"]\n\n\#(moves) 1-0\n","time_control":"600","end_time":\#(end),"rated":true,"rules":"chess","white":\#(player(isWhite, "win")),"black":\#(player(!isWhite, "checkmated"))}"#
    }
}
#endif
