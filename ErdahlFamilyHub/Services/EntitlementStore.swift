import Foundation
import Observation
import StoreKit

/// StoreKit 2 subscription status for BrightDoor Premium. Reads entitlements
/// from `Transaction.currentEntitlements` at launch and stays current via
/// `Transaction.updates`, so there's no server and no receipt plumbing.
///
/// On a sandbox or Xcode `AppTransaction` (TestFlight included, since
/// TestFlight builds report a sandbox environment), everything unlocks
/// automatically so Ben and Jordyn are never blocked testing the app. The
/// hidden Settings debug toggle (`debugForceFreeTier`) overrides that, so
/// the free tier can still be previewed on a test device.
@MainActor
@Observable
final class EntitlementStore {
    private(set) var isPremium = false
    private(set) var products: [Product] = []
    private(set) var isLoadingProducts = false
    private(set) var purchaseError: String?
    private(set) var unlocksEverythingForTesting = false
    var debugForceFreeTier: Bool {
        didSet { defaults.set(debugForceFreeTier, forKey: Key.debugForceFreeTier) }
    }

    private let defaults: UserDefaults
    @ObservationIgnored nonisolated(unsafe) private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    private enum Key {
        static let debugForceFreeTier = "entitlements.debugForceFreeTier"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        debugForceFreeTier = defaults.bool(forKey: Key.debugForceFreeTier)
    }

    /// Starts StoreKit work once, from the root view's `.task` after the
    /// first frame, rather than from `init` during app launch. Every StoreKit
    /// call below fails soft (errors land in `purchaseError`).
    func startIfNeeded() async {
        guard !hasStarted else { return }
        hasStarted = true
        updatesTask = Task { [weak self] in
            await self?.observeTransactionUpdates()
        }
        await start()
    }

    deinit {
        updatesTask?.cancel()
    }

    func start() async {
        await detectTestEnvironment()
        await loadProducts()
        await refreshEntitlements()
    }

    private func detectTestEnvironment() async {
        guard let verification = try? await AppTransaction.shared else {
            unlocksEverythingForTesting = false
            return
        }
        guard case .verified(let appTransaction) = verification else {
            unlocksEverythingForTesting = false
            return
        }
        unlocksEverythingForTesting = appTransaction.environment == .sandbox || appTransaction.environment == .xcode
    }

    func loadProducts() async {
        guard products.isEmpty else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            products = try await Product.products(for: Entitlements.productIDs)
        } catch {
            purchaseError = error.localizedDescription
        }
    }

    func refreshEntitlements() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if Entitlements.productIDs.contains(transaction.productID), transaction.revocationDate == nil {
                active = true
            }
        }
        isPremium = active
    }

    private func observeTransactionUpdates() async {
        for await result in Transaction.updates {
            guard case .verified(let transaction) = result else { continue }
            await refreshEntitlements()
            await transaction.finish()
        }
    }

    func purchase(_ product: Product) async {
        purchaseError = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await refreshEntitlements()
                    await transaction.finish()
                }
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            purchaseError = error.localizedDescription
        }
    }

    func restorePurchases() async {
        purchaseError = nil
        do {
            try await AppStore.sync()
            await refreshEntitlements()
        } catch {
            purchaseError = error.localizedDescription
        }
    }

    func isUnlocked(_ feature: Entitlements.Feature) -> Bool {
        Self.resolvedUnlock(
            isPremium: isPremium,
            debugForceFreeTier: debugForceFreeTier,
            unlocksEverythingForTesting: unlocksEverythingForTesting
        )
    }

    /// Whether Premium is active for display purposes (Settings' status
    /// row), using the same precedence as `isUnlocked`.
    var isPremiumActive: Bool {
        Self.resolvedUnlock(
            isPremium: isPremium,
            debugForceFreeTier: debugForceFreeTier,
            unlocksEverythingForTesting: unlocksEverythingForTesting
        )
    }

    /// Pure decision function, pulled out of `isUnlocked` so the precedence
    /// (debug preview beats the sandbox/Xcode auto-unlock, which beats the
    /// real entitlement) is unit-testable without touching StoreKit.
    static func resolvedUnlock(isPremium: Bool, debugForceFreeTier: Bool, unlocksEverythingForTesting: Bool) -> Bool {
        if debugForceFreeTier { return false }
        if unlocksEverythingForTesting { return true }
        return isPremium
    }

    #if DEBUG
    func setUnlocksEverythingForTesting(_ unlocked: Bool) {
        unlocksEverythingForTesting = unlocked
    }
    #endif
}
