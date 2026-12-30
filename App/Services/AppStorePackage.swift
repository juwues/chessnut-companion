import PlaySession
import StoreKit
import UIKit

/// Der Kauf des Zusatzpakets über StoreKit. Gekauft wird einmal, deshalb zählt nur, ob es einen gültigen Kauf gibt.
final class AppStorePackage: PackageStore {
    private enum Failure: Error { case notFound, noScreen, unverified }

    private let id: String
    private var product: Product?

    private init(id: String) { self.id = id }

    /// Was beim Bauen in `Config/App.xcconfig` eingetragen war.
    static func make(state: ExtraPackage.State) -> ExtraPackage {
        func entry(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        let id = entry("ExtraPackageID")
        return ExtraPackage(offersTesterUnlock: entry("ExtraPackageForTesters") == "YES", store: id.isEmpty ? nil : AppStorePackage(id: id), state: state,
                            isPublicRelease: isPublicRelease)
    }

    /// Erst beim Freischalten gefragt: In einer Testfassung kann iOS dafür eine Anmeldung verlangen.
    private static func isPublicRelease() async -> Bool {
        guard case .verified(let app)? = try? await AppTransaction.shared else { return false }
        return app.environment == .production
    }

    func price() async throws -> String { try await load().displayPrice }

    private func load() async throws -> Product {
        if let product { return product }
        guard let found = try await Product.products(for: [id]).first else { throw Failure.notFound }
        product = found
        return found
    }

    func isOwned() async -> Bool {
        for await result in Transaction.currentEntitlements(for: id) {
            if case .verified(let transaction) = result, transaction.revocationDate == nil { return true }
        }
        return false
    }

    func purchase() async throws -> PurchaseOutcome {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { throw Failure.noScreen }
        do {
            switch try await load().purchase(confirmIn: scene) {
            case .success(.verified(let transaction)):
                await transaction.finish()
                return .bought
            case .success(.unverified): throw Failure.unverified
            case .pending: return .pending
            case .userCancelled: return .cancelled
            @unknown default: return .cancelled
            }
        } catch StoreKitError.userCancelled { return .cancelled }
    }

    func restore() async throws {
        do { try await AppStore.sync() } catch StoreKitError.userCancelled { throw CancellationError() }
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await result in Transaction.updates {
                    if case .verified(let transaction) = result { await transaction.finish() }
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
