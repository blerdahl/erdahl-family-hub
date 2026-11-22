import Combine
import Foundation
import Observation
import StoreKit

/// StoreKit 2 subscription status for BrightDoor Premium. Reads entitlements
/// from `Transaction.currentEntitlements` at launch and stays current via
/// `Transaction.updates`, so there's no server and no receipt plumbing.
///
/// In DEBUG builds only, a sandbox or Xcode `AppTransaction` unlocks
/// everything automatically so the family is never blocked testing the
/// app on a debug build. In non-DEBUG builds (including TestFlight and App
/// Store review, which also report a sandbox/Xcode `AppTransaction`
/// environment) this auto-unlock never fires, so reviewers and TestFlight
/// testers see the real free/Premium split. The hidden Settings debug toggle
/// (`debugForceFreeTier`) overrides the DEBUG auto-unlock, so the free tier
/// can still be previewed on a debug test device.
@MainActor
@Observable
final class EntitlementStore {
    private(set) var isPremium = false
    private(set) var products: [Product] = []
    private(set) var isLoadingProducts = false
    private(set) var purchaseError: String?
    private(set) var unlocksEverythingForTesting = false
    #if DEBUG
    private var demoOverrideActive = false
    #endif
    var debugForceFreeTier: Bool {
        didSet { defaults.set(debugForceFreeTier, forKey: Key.debugForceFreeTier) }
    }
    /// How long a household member's own verified purchase covers the
    /// family share, synced in from `FamilySyncStore`'s `householdPremium`
    /// record — see `observeHouseholdPremium`. `nil` until that record is
    /// read, or once a previously-shared Premium purchase has lapsed.
    private(set) var householdPremiumUntil: Date?
    /// Display name of whichever adult's purchase is backing
    /// `householdPremiumUntil`, for Settings' status row. Optional even
    /// when `householdPremiumUntil` is set — an older record, or one from
    /// a household person not yet matched to a profile, has no name.
    private(set) var householdPremiumOwnerName: String?

    private let defaults: UserDefaults
    @ObservationIgnored nonisolated(unsafe) private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var familySync: FamilySyncStore?
    @ObservationIgnored private var householdOwnerNameProvider: (() -> String?)?
    @ObservationIgnored private var householdPremiumCancellable: AnyCancellable?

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
        #if DEBUG
        if demoOverrideActive { return }
        guard let verification = try? await AppTransaction.shared else {
            unlocksEverythingForTesting = false
            return
        }
        guard case .verified(let appTransaction) = verification else {
            unlocksEverythingForTesting = false
            return
        }
        unlocksEverythingForTesting = appTransaction.environment == .sandbox || appTransaction.environment == .xcode
        #else
        unlocksEverythingForTesting = false
        #endif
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
        // Non-consumables (the lifetime product) never carry an
        // `expirationDate`; treated as covering indefinitely, same as what
        // `HouseholdPremiumRecord.premiumUntil` stores for a lifetime
        // purchase shared with the household.
        var ownPremiumUntil: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if Entitlements.productIDs.contains(transaction.productID), transaction.revocationDate == nil {
                active = true
                let until = transaction.expirationDate ?? .distantFuture
                if until > (ownPremiumUntil ?? .distantPast) {
                    ownPremiumUntil = until
                }
            }
        }
        isPremium = active
        if active {
            await shareOwnPremiumWithHouseholdIfNeeded(until: ownPremiumUntil)
        }
    }

    /// Wires this device to the family's shared `FamilySyncStore` so a
    /// household member's verified Premium purchase covers every device on
    /// the same family share: reads the current `householdPremium` record
    /// right away, keeps reading it as `familySync.records` changes, and
    /// (from `refreshEntitlements`) writes this device's own real purchase
    /// back for the rest of the household. Called once, from the app's
    /// root (`AppGraph.init`). `ownerName` resolves lazily — rather than
    /// being captured now — since the household person can be set up after
    /// this device's purchase already exists.
    func observeHouseholdPremium(familySync: FamilySyncStore, ownerName: @escaping () -> String?) {
        self.familySync = familySync
        householdOwnerNameProvider = ownerName
        applyHouseholdPremiumRecord(familySync.records[FamilySyncKey.householdPremium]?.payload)
        householdPremiumCancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.applyHouseholdPremiumRecord(records[FamilySyncKey.householdPremium]?.payload)
            }
    }

    private func applyHouseholdPremiumRecord(_ payload: String?) {
        let record = HouseholdPremiumRecord.decode(payload)
        householdPremiumUntil = record?.premiumUntil
        householdPremiumOwnerName = record?.ownerName
    }

    /// Only pushes when this device's own coverage reaches further than
    /// whatever is already synced, so an older or shorter purchase on one
    /// phone never clobbers a longer one the partner already shared.
    private func shareOwnPremiumWithHouseholdIfNeeded(until: Date?) async {
        guard let familySync, let until else { return }
        if let existing = householdPremiumUntil, existing >= until { return }
        let record = HouseholdPremiumRecord(premiumUntil: until, ownerName: householdOwnerNameProvider?())
        guard let payload = record.encode() else { return }
        await familySync.save(key: FamilySyncKey.householdPremium, payload: payload)
    }

    #if DEBUG
    /// Lets `ScenarioWidgetsSettingsPremiumTests` feed a household record
    /// directly, without a real `FamilySyncStore`/CloudKit round trip.
    func setHouseholdPremium(until: Date?, ownerName: String? = nil) {
        householdPremiumUntil = until
        householdPremiumOwnerName = ownerName
    }
    #endif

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

    func clearPurchaseError() {
        purchaseError = nil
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
            unlocksEverythingForTesting: unlocksEverythingForTesting,
            householdPremiumActive: Entitlements.householdPremiumActive(until: householdPremiumUntil)
        )
    }

    /// Whether Premium is active for display purposes (Settings' status
    /// row), using the same precedence as `isUnlocked`.
    var isPremiumActive: Bool {
        Self.resolvedUnlock(
            isPremium: isPremium,
            debugForceFreeTier: debugForceFreeTier,
            unlocksEverythingForTesting: unlocksEverythingForTesting,
            householdPremiumActive: Entitlements.householdPremiumActive(until: householdPremiumUntil)
        )
    }

    /// `true` only when Premium is active *because of* a shared household
    /// purchase rather than this device's own — Settings' status row uses
    /// this to show "Premium (shared by <name>)" instead of plain "Active".
    var isPremiumViaHousehold: Bool {
        guard !isPremium, !debugForceFreeTier, !unlocksEverythingForTesting else { return false }
        return Entitlements.householdPremiumActive(until: householdPremiumUntil)
    }

    /// Pure decision function, pulled out of `isUnlocked` so the precedence
    /// (debug preview beats the sandbox/Xcode auto-unlock, which beats a
    /// real entitlement — this device's own purchase or one shared by the
    /// household) is unit-testable without touching StoreKit.
    static func resolvedUnlock(
        isPremium: Bool,
        debugForceFreeTier: Bool,
        unlocksEverythingForTesting: Bool,
        householdPremiumActive: Bool = false
    ) -> Bool {
        if debugForceFreeTier { return false }
        if unlocksEverythingForTesting { return true }
        return isPremium || householdPremiumActive
    }

    #if DEBUG
    func setUnlocksEverythingForTesting(_ unlocked: Bool) {
        unlocksEverythingForTesting = unlocked
    }

    func setDemoEntitlements(unlocked: Bool) {
        demoOverrideActive = true
        debugForceFreeTier = !unlocked
        unlocksEverythingForTesting = unlocked
    }
    #endif
}
