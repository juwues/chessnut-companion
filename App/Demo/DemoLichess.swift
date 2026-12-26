#if DEBUG
import ChessDomain
import Foundation
import Synchronization

/// Spielt für UI-Tests Lichess samt Gegner. Nimmt jede Herausforderung an, antwortet mit einfachen Zügen und bietet nach dem dritten Zug Remis an.
final class DemoLichess: HTTPClient, HTTPLineClient {
    typealias Lines = AsyncThrowingStream<String, any Error>

    static let userName = "springer64"
    private static let gameID = "demo1234"

    private struct State {
        var events: Lines.Continuation?
        var stream: Lines.Continuation?
        var game = ChessGame()
        var isRunning = false
        var side = Side.white
        var opponent = "anna_b"
        var source = "friend"
        /// Millisekunden.
        var limit = 600_000
        var increment = 5000
        var left: [Side: Int] = [:]
        var lastMove = Date()
    }

    private let state = Mutex(State())
    private let isChallenging: Bool

    init(isChallenging: Bool) { self.isChallenging = isChallenging }

    // MARK: - Anfragen

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let parts = (request.url?.path ?? "").split(separator: "/").map(String.init)
        switch parts.last {
        case "playing": return Self.response(#"{"nowPlaying":[\#(state.withLock { $0.isRunning ? Self.start($0) : "" })]}"#)
        case "accept": begin(against: "paul_c4", side: .white, source: "friend", limit: 900_000, increment: 10_000)
        case "abort": finish("aborted")
        case "resign": finish("resign", winner: { $0.side.opposite })
        case "yes" where parts.contains("draw"): if state.withLock({ $0.game.moves.count >= 6 }) { finish("draw") }
        case let uci? where parts.contains("move"): play(uci)
        default: break
        }
        return Self.response(#"{"ok":true}"#)
    }

    func lines(_ request: URLRequest) async throws -> (status: Int, lines: Lines) {
        let path = request.url?.path ?? "", form = request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
        let (lines, continuation) = Lines.makeStream()
        if path.hasSuffix("/stream/event") {
            state.withLock { $0.events = continuation }
            if isChallenging {
                continuation.yield(#"{"type":"challenge","challenge":{"id":"c1","challenger":{"id":"paul_c4","name":"paul_c4","rating":1390},"variant":{"key":"standard"},"rated":false,"speed":"rapid","timeControl":{"type":"clock","limit":900,"increment":10},"color":"black"}}"#)
            }
        } else if path.contains("/game/stream/") {
            state.withLock {
                $0.stream = continuation
                continuation.yield(#"{"type":"gameFull","id":"\#(Self.gameID)","clock":{"initial":\#($0.limit),"increment":\#($0.increment)},"state":\#(Self.line($0))}"#)
            }
        } else if path.hasSuffix("/seek") {
            Task {
                try? await Task.sleep(for: .seconds(3))
                begin(against: "turm_und_drang", side: .white, source: "lobby")
                continuation.finish()
            }
        } else {
            let name = request.url?.lastPathComponent ?? ""
            continuation.yield(#"{"id":"\#(Self.gameID)"}"#)
            Task {
                try? await Task.sleep(for: .seconds(3))
                guard name.hasPrefix("anna") else {
                    continuation.yield(#"{"done":"declined"}"#)
                    return continuation.finish()
                }
                begin(against: name, side: form.contains("color=black") ? .black : .white, source: "friend")
                continuation.yield(#"{"done":"accepted"}"#)
                continuation.finish()
            }
        }
        return (200, lines)
    }

    private static func response(_ body: String) -> HTTPResponse { HTTPResponse(status: 200, body: Data(body.utf8)) }

    // MARK: - Partie

    private func begin(against opponent: String, side: Side, source: String, limit: Int = 600_000, increment: Int = 5000) {
        state.withLock { state in
            let events = state.events
            state = State()
            (state.events, state.opponent, state.side, state.source, state.isRunning) = (events, opponent, side, source, true)
            (state.limit, state.increment, state.left) = (limit, increment, [.white: limit, .black: limit])
            events?.yield(#"{"type":"gameStart","game":\#(Self.start(state))}"#)
        }
        if side == .black { reply() }
    }

    private func play(_ uci: String) {
        guard let move = ChessMove(uci: uci) else { return }
        state.withLock { Self.play(move, &$0) }
        reply()
    }

    private func reply() {
        Task {
            try? await Task.sleep(for: .seconds(3))
            state.withLock { state in
                guard state.isRunning, state.game.sideToMove != state.side else { return }
                let book = ["e7e5", "b8c6", "g8f6", "e2e4", "g1f3", "f1c4"].compactMap(ChessMove.init(uci:))
                guard let move = book.first(where: state.game.isLegal) ?? state.game.legalMoves.first else { return }
                Self.play(move, &state, offersDraw: state.game.moves.count >= 5)
            }
        }
    }

    private static func play(_ move: ChessMove, _ state: inout State, offersDraw: Bool = false) {
        let side = state.game.sideToMove
        guard state.isRunning, (try? state.game.play(move)) != nil else { return }
        if state.game.moves.count > 2 { state.left[side, default: 0] += state.increment - Int(Date().timeIntervalSince(state.lastMove) * 1000) }
        state.lastMove = Date()
        state.stream?.yield(line(state, more: offersDraw ? #","\#(side == .white ? "w" : "b")draw":true"# : ""))
    }

    private func finish(_ status: String, winner: ((State) -> Side)? = nil) {
        state.withLock { state in
            state.isRunning = false
            let more = winner.map { #","winner":"\#($0(state).rawValue)""# } ?? ""
            state.stream?.yield(Self.line(state, status: status, more: more))
            state.stream?.finish()
        }
    }

    private static func line(_ state: State, status: String = "started", more: String = "") -> String {
        let moves = state.game.uciMoves.joined(separator: " ")
        return #"{"type":"gameState","moves":"\#(moves)","wtime":\#(state.left[.white] ?? 0),"btime":\#(state.left[.black] ?? 0),"status":"\#(status)"\#(more)}"#
    }

    private static func start(_ state: State) -> String {
        #"{"gameId":"\#(gameID)","color":"\#(state.side.rawValue)","opponent":{"id":"\#(state.opponent)","username":"\#(state.opponent)","rating":1475},"rated":false,"source":"\#(state.source)","speed":"rapid","variant":{"key":"standard"}}"#
    }
}
#endif
