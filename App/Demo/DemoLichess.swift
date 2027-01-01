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
        /// Ein Link ist verschickt und noch nicht angenommen.
        var isInviting = false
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
    /// Anna hat schon angenommen, die Partie beginnt sofort.
    private let isPlaying: Bool
    /// Danach kommt eine Einladung, nach jeder beendeten Partie bittet der Gegner dann auch um Revanche.
    private let invitesAfter: Duration?

    init(isChallenging: Bool, isPlaying: Bool = false, invitesAfter: Duration? = nil) {
        self.isChallenging = isChallenging
        self.isPlaying = isPlaying
        self.invitesAfter = invitesAfter
    }

    private static func challenge(_ id: String, from name: String, more: String = "") -> String {
        #"{"type":"challenge","challenge":{"id":"\#(id)","challenger":{"id":"\#(name)","name":"\#(name)","rating":1390},"variant":{"key":"standard"},"rated":false,"speed":"rapid","timeControl":{"type":"clock","limit":900,"increment":10},"color":"black"\#(more)}}"#
    }

    // MARK: - Anfragen

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let parts = (request.url?.path ?? "").split(separator: "/").map(String.init)
        switch parts.last {
        case "playing": return Self.response(#"{"nowPlaying":[\#(state.withLock { $0.isRunning ? Self.start($0) : "" })]}"#)
        case "open": return Self.response(#"{"id":"\#(Self.gameID)","url":"https://lichess.org/game/\#(Self.gameID)"}"#)
        case "accept" where parts.contains(Self.gameID): inviteGuest(as: request.url?.query() == "color=black" ? .black : .white)
        case "cancel": state.withLock { $0.isInviting = false }
        case Self.userName where parts.contains("games"): return Self.response(Self.archive(isFirstPage: request.url?.query()?.contains("until") != true))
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
                continuation.yield(Self.challenge("c1", from: "paul_c4"))
            }
            if isPlaying { begin(against: "anna_b", side: .white, source: "friend") }
            if let invitesAfter {
                Task {
                    try? await Task.sleep(for: invitesAfter)
                    continuation.yield(Self.challenge("c2", from: "paul_c4"))
                }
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

    /// Jemand ohne Konto öffnet den Link.
    private func inviteGuest(as side: Side) {
        state.withLock { $0.isInviting = true }
        Task {
            try? await Task.sleep(for: .seconds(8))
            if state.withLock({ $0.isInviting }) { begin(against: Self.guest, side: side, source: "friend") }
        }
    }

    private static let guest = "Anonymous"

    /// Die neueste Partie ist eine echte, davor liegen kurze, damit es eine zweite Seite gibt.
    private static func archive(isFirstPage: Bool) -> String {
        let opera = "e4 e5 Nf3 d6 d4 Bg4 dxe5 Bxf3 Qxf3 dxe5 Bc4 Nf6 Qb3 Qe7 Nc3 c6 Bg5 b5 Nxb5 cxb5 Bxb5+ Nbd7 O-O-O Rd8 Rxd7 Rxd7 Rd1 Qe6 Bxd7+ Nxd7 Qb8+ Nxb8 Rd8#"
        let rivals = ["anna_b", "turm_und_drang", "paul_c4", "lotte_l"]
        return (isFirstPage ? 0..<20 : 20..<23).map { index in
            // Fester Tag, damit Screenshots vergleichbar bleiben.
            let day = 1_797_500_000_000 - index * 86_400_000
            let isLong = index % 3 == 0, isWhite = index % 2 == 0
            let me = #"{"user":{"name":"\#(userName)","id":"\#(userName)"},"rating":1410}"#
            let rival = #"{"user":{"name":"\#(rivals[index % 4])","id":"rival\#(index % 4)"},"rating":\#(1380 + index * 7)}"#
            return #"{"id":"alt\#(10000 + index)","rated":true,"variant":"standard","speed":"rapid","createdAt":\#(day),"lastMoveAt":\#(day + 900_000),"status":"mate","source":"lobby","players":{"white":\#(isWhite ? me : rival),"black":\#(isWhite ? rival : me)},"winner":"white","moves":"\#(isLong ? opera : "e4 e5 Bc4 Nc6 Qh5 Nf6 Qxf7#")","clock":{"initial":600,"increment":5,"totalTime":800}}"#
        }.joined(separator: "\n")
    }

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
        // Der Freund denkt über seinen ersten Zug länger nach: Auf langsamen Testrechnern dauert ein Blick auf den Bildschirm
        // mehrere Sekunden, „Gegner ist am Zug“ wäre sonst schon wieder fort.
        let isPondering = state.withLock { $0.opponent.hasPrefix("anna") && $0.game.moves.count == 1 }
        Task {
            try? await Task.sleep(for: .seconds(isPondering ? 12 : 3))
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
            state.events?.yield(#"{"type":"gameFinish","game":{"gameId":"\#(Self.gameID)"}}"#)
        }
        guard invitesAfter != nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            state.withLock { _ = $0.events?.yield(Self.challenge("r1", from: $0.opponent, more: #","rematchOf":"\#(Self.gameID)""#)) }
        }
    }

    private static func line(_ state: State, status: String = "started", more: String = "") -> String {
        let moves = state.game.uciMoves.joined(separator: " ")
        return #"{"type":"gameState","moves":"\#(moves)","wtime":\#(state.left[.white] ?? 0),"btime":\#(state.left[.black] ?? 0),"status":"\#(status)"\#(more)}"#
    }

    private static func start(_ state: State) -> String {
        #"{"gameId":"\#(gameID)","color":"\#(state.side.rawValue)","opponent":{"id":\#(state.opponent == guest ? "null" : "\"\(state.opponent)\""),"username":"\#(state.opponent)"\#(state.opponent == guest ? "" : #","rating":1475"#)},"rated":false,"source":"\#(state.source)","speed":"rapid","variant":{"key":"standard"}}"#
    }
}
#endif
