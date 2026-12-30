import ChessDomain
import Foundation
import LichessKit
import Synchronization
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Lichess zum Anfassen: Der Test schickt Zeilen in offene Ströme und sieht, was die App geschickt hat.
final class FakeLichess: HTTPClient, HTTPLineClient {
    typealias Lines = AsyncThrowingStream<String, any Error>

    private struct State {
        var open: [String: Lines.Continuation] = [:]
        /// Zeilen für Ströme, die noch niemand geöffnet hat.
        var greetings: [String: [String]] = [:]
        var statuses: [String: [Int]] = [:]
        var playing = "[]"
        var bodies: [String: [String]] = [:]
        var requests: [String] = []
        var isOffline = false
    }

    private let state = Mutex(State())
    var client: LichessClient { LichessClient(token: "t", http: self, streaming: self) }

    /// „POST /api/…“, bei Formularen mit den Feldern dahinter.
    var requests: [String] { state.withLock { $0.requests } }
    func count(_ start: String) -> Int { requests.count { $0.hasPrefix(start) } }
    func isOpen(_ path: String) -> Bool { state.withLock { $0.open[path] != nil } }

    /// Diese Zeilen kommen bei jedem Öffnen zuerst.
    func greet(_ path: String, _ lines: String...) { state.withLock { $0.greetings[path] = lines } }
    func answer(_ path: String, _ statuses: Int...) { state.withLock { $0.statuses[path] = statuses } }
    /// Antworten der Reihe nach, danach wieder die übliche.
    func reply(_ path: String, _ bodies: String...) { state.withLock { $0.bodies[path] = bodies } }
    func setPlaying(_ games: String...) { state.withLock { $0.playing = "[\(games.joined(separator: ","))]" } }
    func setOffline(_ isOffline: Bool) { state.withLock { $0.isOffline = isOffline } }
    func push(_ path: String, _ line: String) { state.withLock { $0.open[path] }?.yield(line) }
    func close(_ path: String, dropped: Bool = false) {
        state.withLock { $0.open.removeValue(forKey: path) }?.finish(throwing: dropped ? URLError(.networkConnectionLost) : nil)
    }

    private func status(for request: URLRequest) throws -> (path: String, status: Int) {
        let path = request.url?.path ?? ""
        let form = request.httpBody.map { " " + String(decoding: $0, as: UTF8.self) } ?? ""
        return try state.withLock { state in
            state.requests.append("\(request.httpMethod ?? "GET") \(path)\(form)")
            if state.isOffline { throw URLError(.notConnectedToInternet) }
            guard let next = state.statuses[path]?.first else { return (path, 200) }
            state.statuses[path]?.removeFirst()
            return (path, next)
        }
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (path, status) = try status(for: request)
        let prepared = state.withLock { state -> String? in
            guard let next = state.bodies[path]?.first else { return nil }
            state.bodies[path]?.removeFirst()
            return next
        }
        let body = prepared ?? (path == "/api/account/playing" ? #"{"nowPlaying":\#(state.withLock { $0.playing })}"# : #"{"ok":true}"#)
        return HTTPResponse(status: status, body: Data(body.utf8))
    }

    func lines(_ request: URLRequest) async throws -> (status: Int, lines: Lines) {
        let (path, status) = try status(for: request)
        let (lines, continuation) = Lines.makeStream()
        guard status == 200 else {
            continuation.finish()
            return (status, lines)
        }
        let greeting = state.withLock { state -> [String] in
            state.open[path] = continuation
            return state.greetings[path] ?? []
        }
        greeting.forEach { continuation.yield($0) }
        return (status, lines)
    }

    // MARK: - Beispiele, wie sie Lichess schickt

    static func start(_ id: String, color: String = "white", source: String = "friend", speed: String = "rapid", board: Bool = true, opponent: String = "Anna") -> String {
        #"{"gameId":"\#(id)","fullId":"\#(id)abcd","color":"\#(color)","fen":"","hasMoved":false,"isMyTurn":true,"lastMove":"","opponent":{"id":"\#(opponent.lowercased())","username":"\#(opponent)","rating":1520},"perf":"\#(speed)","rated":false,"secondsLeft":600,"source":"\#(source)","speed":"\#(speed)","variant":{"key":"standard","name":"Standard"},"compat":{"bot":false,"board":\#(board)}}"#
    }

    static func event(start id: String, color: String = "white", source: String = "friend", speed: String = "rapid", board: Bool = true) -> String {
        #"{"type":"gameStart","game":\#(start(id, color: color, source: source, speed: speed, board: board))}"#
    }

    static func challenge(_ id: String, from name: String = "Anna", speed: String = "rapid", variant: String = "standard", rematchOf: String? = nil) -> String {
        #"{"type":"challenge","challenge":{"id":"\#(id)","url":"https://lichess.org/\#(id)","status":"created","challenger":{"id":"\#(name.lowercased())","name":"\#(name)","title":null,"rating":1520,"online":true},"destUser":{"id":"ich","name":"Ich","rating":1400},"variant":{"key":"\#(variant)","name":"Standard","short":"Std"},"rated":false,"speed":"\#(speed)","timeControl":{"type":"clock","limit":600,"increment":5,"show":"10+5"},"color":"random","finalColor":"white","perf":{"icon":"","name":"Rapid"}\#(rematchOf.map { #","rematchOf":"\#($0)""# } ?? "")},"compat":{"bot":false,"board":true}}"#
    }

    /// Beendete Partie aus der Liste eines Kontos. `day`: Tage seit 1970.
    static func archived(_ id: String, day: Int = 20_000, white: String = "Ich", black: String = "Anna", variant: String = "standard",
                         moves: String = "e4 e5 Bc4 Nc6 Qh5 Nf6 Qxf7#", more: String = #""status":"mate","winner":"white""#) -> String {
        func seat(_ name: String) -> String { name.isEmpty ? "{}" : #"{"user":{"name":"\#(name)","id":"\#(name.lowercased())"},"rating":1520}"# }
        return #"{"id":"\#(id)","rated":true,"variant":"\#(variant)","speed":"rapid","perf":"rapid","createdAt":\#(day * 86_400_000),"lastMoveAt":\#(day * 86_400_000 + 60_000),"source":"friend","players":{"white":\#(seat(white)),"black":\#(seat(black))},"moves":"\#(moves)","clock":{"initial":600,"increment":5,"totalTime":800},"clocks":[60000,60000,59000,58000,57000,56000,55000],\#(more)}"#
    }

    static func fields(_ moves: String, white: Int = 600_000, black: Int = 600_000, status: String = "started", more: String = "") -> String {
        #""type":"gameState","moves":"\#(moves)","wtime":\#(white),"btime":\#(black),"winc":5000,"binc":5000,"status":"\#(status)"\#(more)"#
    }

    static func state(_ moves: String, white: Int = 600_000, black: Int = 600_000, status: String = "started", more: String = "") -> String {
        "{\(fields(moves, white: white, black: black, status: status, more: more))}"
    }

    static func full(_ moves: String = "", white: Int = 600_000, black: Int = 600_000, status: String = "started", more: String = "") -> String {
        #"{"type":"gameFull","id":"g1","variant":{"key":"standard","name":"Standard","short":"Std"},"clock":{"initial":600000,"increment":5000},"speed":"rapid","perf":{"name":"Rapid"},"rated":false,"createdAt":1523825103562,"white":{"id":"ich","name":"Ich","title":null,"rating":1400},"black":{"id":"anna","name":"Anna","title":null,"rating":1520},"initialFen":"startpos","state":\#(state(moves, white: white, black: black, status: status, more: more))}"#
    }
}

@MainActor func eventually(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<400 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    recordTimeout(what)
}
