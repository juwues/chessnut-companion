import ChessDomain
import EngineAdapters
import EngineKit
import Foundation
import Observation

/// Stockfish startet erst, wenn es gebraucht wird. Es darf nur eine Instanz je Prozess geben.
actor LazyStockfish: MoveProvider, PositionAnalyzer {
    private let store: EngineAssetStore
    private var service: StockfishService?

    init(store: EngineAssetStore) { self.store = store }

    func move(for position: EnginePosition, opponent: OpponentConfig) async throws -> ChessMove {
        try await engine().move(for: position, opponent: opponent)
    }

    func evaluate(_ position: EnginePosition, limit: SearchLimit, multiPV: Int) async throws -> PositionEvaluation {
        try await engine().evaluate(position, limit: limit, multiPV: multiPV)
    }

    private func engine() throws -> StockfishService {
        if let service { return service }
        guard let url = store.url(for: EngineAssets.stockfishNetwork) else { throw EngineError.notAvailable("Stockfish") }
        let new = StockfishService(transport: StockfishTransport(networkFileURL: url))
        service = new
        return new
    }
}

/// Lädt Maia-Modelle nach und kennt deren Zustand.
@MainActor @Observable
final class ModelLibrary {
    enum State: Equatable { case missing, loading(Double), ready, failed }

    let store: EngineAssetStore
    private(set) var states: [MaiaModel: State] = [:]
    @ObservationIgnored private var downloads: [MaiaModel: Task<Void, Never>] = [:]
    @ObservationIgnored var onReady: (MaiaModel) -> Void = { _ in }
    /// In Tests kommt der Fortschritt von einer Attrappe.
    @ObservationIgnored var source: @MainActor (MaiaModel) -> AsyncThrowingStream<Double, any Error>

    init(store: EngineAssetStore) {
        self.store = store
        source = { store.download(EngineAssets.maia($0)) }
        for model in MaiaModel.allCases {
            states[model] = store.url(for: EngineAssets.maia(model)) == nil ? .missing : .ready
        }
    }

    func state(_ model: MaiaModel) -> State { states[model] ?? .missing }

    func isLoading(_ model: MaiaModel) -> Bool { if case .loading = state(model) { true } else { false } }

    func isReady(_ opponent: OpponentConfig) -> Bool {
        if case .maia(let model, _) = opponent { state(model) == .ready } else { true }
    }

    func download(_ model: MaiaModel) {
        guard downloads[model] == nil, state(model) != .ready else { return }
        states[model] = .loading(0)
        downloads[model] = Task {
            do {
                for try await progress in source(model) { states[model] = .loading(progress) }
                states[model] = Task.isCancelled ? .missing : .ready
            } catch {
                states[model] = Task.isCancelled ? .missing : .failed
            }
            downloads[model] = nil
            if state(model) == .ready { onReady(model) }
        }
    }

    func cancel(_ model: MaiaModel) { downloads[model]?.cancel() }

    /// Das kleine Modell gehört zur App und bleibt.
    func delete(_ model: MaiaModel) {
        guard model != .small else { return }
        try? store.delete(EngineAssets.maia(model))
        states[model] = store.url(for: EngineAssets.maia(model)) == nil ? .missing : .ready
    }
}
