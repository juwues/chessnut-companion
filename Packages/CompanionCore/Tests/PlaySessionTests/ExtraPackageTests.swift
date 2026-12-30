import Foundation
@testable import PlaySession
import Testing

@MainActor private final class Shop: PackageStore {
    var owned = false
    var displayPrice: String? = "1 Taler"
    var outcome: Result<PurchaseOutcome, any Error> = .success(.bought)
    /// Hält den nächsten Kauf an, bis er freigegeben wird.
    var isHeld = false
    private(set) var priceRequests = 0
    private let (stream, continuation) = AsyncStream.makeStream(of: Void.self)

    struct Offline: Error {}

    func price() async throws -> String {
        priceRequests += 1
        guard let displayPrice else { throw Offline() }
        return displayPrice
    }
    func isOwned() async -> Bool { owned }
    func purchase() async throws -> PurchaseOutcome {
        while isHeld { await Task.yield() }
        return try outcome.get()
    }
    var restoreError: (any Error)?
    func restore() async throws { if let restoreError { throw restoreError } }
    func changes() -> AsyncStream<Void> { stream }

    func change(owned: Bool) {
        self.owned = owned
        continuation.yield()
    }
}

@MainActor @Suite struct ExtraPackageTests {
    /// Auch für jeden, der den offenen Quelltext selbst baut.
    @Test func withoutAWayToUnlockNothingIsLocked() async {
        let package = ExtraPackage(offersTesterUnlock: false, store: nil)
        #expect(package.offer == nil)
        #expect(package.isUnlocked)
    }

    @Test func buyingUnlocks() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        var kept: ExtraPackage.State?, unlocked = 0
        package.onStateChange = { kept = $0 }
        package.onAccessChange = { unlocked += 1 }
        #expect(package.offer == .purchase)
        #expect(!package.isUnlocked)
        #expect(package.price == .loading)
        await package.loadPrice()
        #expect(package.price == .known("1 Taler"))
        await package.unlock()
        #expect(package.isUnlocked)
        #expect(!package.isWorking)
        #expect(kept?.isBought == true)
        #expect(unlocked == 1)
        // Der nächste Start weiß es, bevor der App Store geantwortet hat.
        #expect(ExtraPackage(offersTesterUnlock: false, store: shop, state: kept ?? .init()).isUnlocked)
    }

    @Test func anUnreachableStoreCanBeAskedAgain() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        shop.displayPrice = nil
        await package.loadPrice()
        #expect(package.price == .unreachable)
        shop.displayPrice = "1 Taler"
        await package.loadPrice()
        #expect(package.price == .known("1 Taler"))
        // Der Preis steht, noch einmal fragen muss niemand.
        await package.loadPrice()
        #expect(shop.priceRequests == 2)
    }

    @Test func whileBuyingNothingElseStarts() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        shop.isHeld = true
        let purchase = Task { await package.unlock() }
        await eventually("Kauf läuft") { package.isWorking }
        await package.restore()
        #expect(package.isWorking)
        #expect(package.problem == nil)
        shop.isHeld = false
        await purchase.value
        #expect(package.isUnlocked)
    }

    @Test func cancellingChangesNothing() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        shop.outcome = .success(.cancelled)
        await package.unlock()
        #expect(!package.isUnlocked)
        #expect(package.problem == nil)
        #expect(!package.isWorking)
    }

    @Test func aFailedPurchaseIsExplained() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        shop.outcome = .failure(Shop.Offline())
        await package.unlock()
        #expect(package.problem == .purchaseFailed)
        shop.outcome = .success(.bought)
        await package.unlock()
        #expect(package.problem == nil)
    }

    /// Eltern geben den Kauf vielleicht erst Stunden später frei.
    @Test func anApprovalUnlocksLater() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        shop.outcome = .success(.pending)
        await package.unlock()
        #expect(package.isAwaitingApproval)
        #expect(!package.isUnlocked)
        let following = Task { await package.follow() }
        shop.change(owned: true)
        await eventually("Freigabe") { package.isUnlocked }
        #expect(!package.isAwaitingApproval)
        following.cancel()
    }

    @Test func aRefundLocksAgain() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop, state: .init(isBought: true))
        shop.owned = true
        var changes: [Bool] = []
        package.onAccessChange = { changes.append(package.isUnlocked) }
        let following = Task { await package.follow() }
        await Task.yield()
        #expect(package.isUnlocked)
        shop.change(owned: false)
        await eventually("Erstattung") { !package.isUnlocked }
        #expect(changes == [false])
        following.cancel()
    }

    @Test func restoringFindsAnEarlierPurchase() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        await package.restore()
        #expect(package.problem == .nothingToRestore)
        shop.restoreError = Shop.Offline()
        await package.restore()
        #expect(package.problem == .restoreFailed)
        // Wer die Anmeldung abbricht, weiß das selbst.
        shop.restoreError = CancellationError()
        await package.restore()
        #expect(package.problem == nil)
        shop.restoreError = nil
        shop.owned = true
        await package.restore()
        #expect(package.isUnlocked)
        #expect(package.problem == nil)
    }

    @Test func testersUnlockWithoutPaying() async {
        let package = ExtraPackage(offersTesterUnlock: true, store: nil)
        var kept: ExtraPackage.State?
        package.onStateChange = { kept = $0 }
        #expect(package.offer == .tester)
        #expect(!package.isUnlocked)
        await package.unlock()
        #expect(package.isUnlocked)
        #expect(kept?.isTester == true)
    }

    @Test func testerAccessEndsWithTheTestBuild() {
        let package = ExtraPackage(offersTesterUnlock: false, store: Shop(), state: .init(isTester: true))
        #expect(!package.isUnlocked)
    }

    /// Gerät der Testschalter versehentlich in eine veröffentlichte Fassung, wird dort trotzdem verkauft.
    @Test func thePublicReleaseSells() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: true, store: shop) { true }
        #expect(package.offer == .tester)
        await package.unlock()
        #expect(package.offer == .purchase)
        #expect(!package.isUnlocked)
        #expect(package.price == .known("1 Taler"))
    }

    @Test func reopeningForgetsOldProblems() async {
        let shop = Shop(), package = ExtraPackage(offersTesterUnlock: false, store: shop)
        await package.restore()
        shop.outcome = .success(.pending)
        await package.unlock()
        await package.open()
        #expect(package.problem == nil)
        #expect(!package.isAwaitingApproval)
    }
}
