import Observation

public enum PurchaseOutcome: Sendable {
    case bought, cancelled
    /// Jemand anderes muss zustimmen, etwa die Eltern.
    case pending
}

/// Wo man das Zusatzpaket kauft. Die App spricht mit StoreKit, Tests mit einer Attrappe.
@MainActor
public protocol PackageStore: AnyObject {
    /// So, wie er dazustehen hat, mit Währung.
    func price() async throws -> String
    func isOwned() async -> Bool
    func purchase() async throws -> PurchaseOutcome
    /// Fragt nach Käufen auf anderen Geräten.
    func restore() async throws
    /// Gekauft, freigegeben oder erstattet, auch ohne Zutun der App.
    func changes() -> AsyncStream<Void>
}

/// Das Zusatzpaket: weitere Nachfragen an Jess (`CoachAllowance`) und weitere Bretter (`BoardStyle`).
@MainActor @Observable
public final class ExtraPackage {
    /// Wie sich das Paket in dieser Fassung der App freischalten lässt.
    public enum Offer: Sendable { case purchase, tester }

    public enum Price: Equatable, Sendable {
        case loading, unreachable
        case known(String)
    }

    public enum Problem: Sendable { case purchaseFailed, restoreFailed, nothingToRestore }

    /// Was bis zum nächsten Start gemerkt wird.
    public struct State: Codable, Equatable, Sendable {
        public var isBought: Bool
        /// Gilt nur in Testfassungen.
        public var isTester: Bool

        public init(isBought: Bool = false, isTester: Bool = false) {
            self.isBought = isBought
            self.isTester = isTester
        }
    }

    /// `nil`, wenn diese Fassung nichts freischalten kann. Dann ist auch nichts gesperrt.
    public private(set) var offer: Offer?
    public private(set) var price = Price.loading
    public private(set) var isWorking = false
    public private(set) var isAwaitingApproval = false
    public private(set) var problem: Problem?
    private var state: State

    public var isUnlocked: Bool { offer == nil || state.isBought || offer == .tester && state.isTester }

    @ObservationIgnored public var onStateChange: ((State) -> Void)?
    /// Es ist etwas dazugekommen oder weggefallen.
    @ObservationIgnored public var onAccessChange: (() -> Void)?
    /// Nach `onAccessChange`, nur beim Freischalten.
    @ObservationIgnored public var onUnlock: (() -> Void)?

    private let store: (any PackageStore)?
    private let isPublicRelease: @MainActor () async -> Bool

    /// `store`: `nil`, wenn es nichts zu kaufen gibt. `isPublicRelease`: Die App kommt aus dem App Store, dort gibt es nichts für Tester.
    public init(offersTesterUnlock: Bool, store: (any PackageStore)?, state: State = State(), isPublicRelease: @escaping @MainActor () async -> Bool = { false }) {
        offer = offersTesterUnlock ? .tester : store == nil ? nil : .purchase
        self.store = store
        self.state = state
        self.isPublicRelease = isPublicRelease
    }

    /// Solange die App läuft.
    public func follow() async {
        guard let store else { return }
        let changes = store.changes()
        await refresh()
        for await _ in changes { await refresh() }
    }

    /// Jemand sieht sich das Angebot an.
    public func open() async {
        problem = nil
        isAwaitingApproval = false
        if offer == .purchase { await loadPrice() }
    }

    public func loadPrice() async {
        if case .known = price { return }
        guard let store else { return }
        price = .loading
        do { price = .known(try await store.price()) } catch { price = .unreachable }
    }

    /// Kauft das Paket oder schaltet es für Tester frei.
    public func unlock() async {
        await work {
            if offer == .tester {
                guard await isPublicRelease() else { return update { $0.isTester = true } }
                change { offer = store == nil ? nil : .purchase }
                return await loadPrice()
            }
            guard let store else { return }
            do {
                switch try await store.purchase() {
                case .bought: update { $0.isBought = true }
                case .pending: isAwaitingApproval = true
                case .cancelled: break
                }
            } catch { problem = .purchaseFailed }
        }
    }

    public func restore() async {
        await work {
            guard let store else { return }
            do { try await store.restore() } catch { return problem = .restoreFailed }
            await refresh()
            if !state.isBought { problem = .nothingToRestore }
        }
    }

    private func work(_ task: () async -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        problem = nil
        await task()
        isWorking = false
    }

    private func refresh() async {
        guard let store else { return }
        let isOwned = await store.isOwned()
        update { $0.isBought = isOwned }
    }

    private func update(_ edit: (inout State) -> Void) {
        var new = state
        edit(&new)
        guard new != state else { return }
        if new.isBought { isAwaitingApproval = false }
        change { state = new }
        onStateChange?(new)
    }

    private func change(_ edit: () -> Void) {
        let wasUnlocked = isUnlocked
        edit()
        guard isUnlocked != wasUnlocked else { return }
        onAccessChange?()
        if isUnlocked { onUnlock?() }
    }
}
