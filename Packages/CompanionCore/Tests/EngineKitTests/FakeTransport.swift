import EngineKit
import Foundation

/// Geskriptete Engine: beantwortet Handshake selbst, Suchen nach Skript.
actor FakeTransport: UCITransport {
    enum Reply: Sendable {
        /// Antwortet sofort mit diesen Zeilen.
        case lines([String])
        /// Schweigt bis `stop`, dann diese Zeilen.
        case afterStop([String])
        case silent
    }

    nonisolated let lines: AsyncStream<String>
    private nonisolated let output: AsyncStream<String>.Continuation
    private var replies: [Reply]
    private var pending: [String]?
    private let answersHandshake: Bool
    private(set) var sent: [String] = []
    private(set) var startCount = 0
    private(set) var stopCount = 0

    init(_ replies: [Reply] = [], answersHandshake: Bool = true) {
        (lines, output) = AsyncStream.makeStream()
        self.replies = replies
        self.answersHandshake = answersHandshake
    }

    func start() async { startCount += 1 }
    func stop() async { stopCount += 1 }

    func send(_ command: String) async {
        sent.append(command)
        switch command {
        case "uci": if answersHandshake { output.yield("uciok") }
        case "isready": if answersHandshake { output.yield("readyok") }
        case "stop":
            pending?.forEach { output.yield($0) }
            pending = nil
        case _ where command.hasPrefix("go"):
            switch replies.isEmpty ? .lines(["bestmove e2e4"]) : replies.removeFirst() {
            case .lines(let lines): lines.forEach { output.yield($0) }
            case .afterStop(let lines): pending = lines
            case .silent: break
            }
        default: break
        }
    }

    var goCount: Int { sent.count { $0.hasPrefix("go") } }

    func waitForGo(_ count: Int) async {
        while goCount < count { try? await Task.sleep(for: .milliseconds(2)) }
    }
}
