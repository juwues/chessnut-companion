import EngineKit
import Foundation
import SFEngine
import Synchronization

/// UCI-Kanal zum eingebetteten Stockfish. Pro Prozess darf nur eine Instanz laufen.
///
/// `@unchecked Sendable`: `engine` wird ausschließlich auf `queue` angefasst, alles andere
/// ist unveränderlich und selbst `Sendable`.
public final class StockfishTransport: UCITransport, @unchecked Sendable {
    public let lines: AsyncStream<String>
    private let output: AsyncStream<String>.Continuation
    private let networkURL: URL
    private let queue = DispatchQueue(label: "stockfish.transport", qos: .userInitiated)
    private let generation = Generation()
    private var engine: SFEngine?

    private final class Generation: Sendable {
        let current = Mutex(0)
    }

    public init(networkFileURL: URL) {
        networkURL = networkFileURL
        (lines, output) = AsyncStream.makeStream()
    }

    deinit { output.finish() }

    public func start() async {
        await onQueue {
            guard self.engine == nil else { return }
            let number = self.generation.current.withLock { $0 += 1; return $0 }
            // Nachzügler einer beendeten Instanz dürfen nicht in die neue Sitzung geraten.
            let engine = SFEngine(networkFileURL: self.networkURL) { [generation = self.generation, output = self.output] line in
                if generation.current.withLock({ $0 }) == number { output.yield(line) }
            }
            engine.start()
            self.engine = engine
        }
    }

    public func send(_ command: String) async {
        await onQueue { self.engine?.sendCommand(command) }
    }

    /// `SFEngine.stop()` blockiert bis zum Ende des Engine-Threads, deshalb auf der eigenen Queue.
    public func stop() async {
        await onQueue {
            self.generation.current.withLock { $0 += 1 }
            self.engine?.stop()
            self.engine = nil
        }
    }

    private func onQueue(_ work: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { continuation in
            queue.async {
                work()
                continuation.resume()
            }
        }
    }
}
