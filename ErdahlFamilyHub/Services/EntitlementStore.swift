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
    /// When this device's own Premium runs out (nil if unknown or none).
    private(set) var ownPremiumUntil: Date?
    private(set) var products: [Product] = []
    private(set) var isLoadingProducts = false
    private(set) var purchaseError: String?
    /// A non-error purchase message, e.g. Ask to Buy waiting for approval.
    private(set) var purchaseNotice: String?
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
        /// The `premiumUntil` this device last wrote to the household record,
        /// so a refund or early end can pull back what it shared.
        static let sharedHouseholdUntil = "entitlements.sharedHouseholdPremiumUntil"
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

    /// Re-reads `Transaction.currentEntitlements` when the app comes
    /// forward. A subscription that lapses (or renews) while the app sits
    /// in memory doesn't always arrive through `Transaction.updates`, and
    /// the household record a partner relies on is only extended from here.
    /// No-op until `startIfNeeded` has run, so it never races the first load.
    func refreshOnForeground() async {
        guard hasStarted else { return }
        await refreshEntitlements()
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
            // Offline or the store is unreachable. Stay quiet: this isn't a
            // purchase, and an alert titled "Couldn't complete purchase"
            // would pop the next time the paywall opens. The store view
            // shows its own unavailable state, and the next open retries.
        }
    }

    func refreshEntitlements() async {
        var active = false
        // Non-consumables (the lifetime product) never carry an
        // `expirationDate`; treated as covering indefinitely, same as what
        // `HouseholdPremiumRecord.premiumUntil` stores for a lifetime
        // purchase shared with the household.
        var latestUntil: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if Entitlements.productIDs.contains(transaction.productID), transaction.revocationDate == nil {
                active = true
                let until = transaction.expirationDate ?? .distantFuture
                if until > (latestUntil ?? .distantPast) {
                    latestUntil = until
                }
            }
        }
        isPremium = active
        ownPremiumUntil = active ? latestUntil : nil
        await retractSharedPremiumIfNeeded(ownUntil: active ? latestUntil : nil)
        if active {
            await shareOwnPremiumWithHouseholdIfNeeded(until: ownPremiumUntil)
        }
    }

    /// After a refund, revocation, or a plan ending earlier than what this
    /// device shared, shortens (or clears) the household record — but only
    /// while that record is still the one this device wrote, so a partner's
    /// own longer purchase is never touched.
    private func retractSharedPremiumIfNeeded(ownUntil: Date?) async {
        guard let familySync, let shared = defaults.object(forKey: Key.sharedHouseholdUntil) as? Date else { return }
        // Household record not loaded yet (e.g. right at launch): decide later.
        guard let existing = householdPremiumUntil else { return }
        guard abs(existing.timeIntervalSince(shared)) < 1 else {
            // Someone else's purchase now backs the household record.
            defaults.removeObject(forKey: Key.sharedHouseholdUntil)
            return
        }
        guard Self.shouldRetract(sharedUntil: shared, ownUntil: ownUntil) else { return }
        let record = HouseholdPremiumRecord(premiumUntil: ownUntil, ownerName: ownUntil == nil ? nil : householdOwnerNameProvider?())
        guard let payload = record.encode() else { return }
        await familySync.save(key: FamilySyncKey.householdPremium, payload: payload)
        if let ownUntil {
            defaults.set(ownUntil, forKey: Key.sharedHouseholdUntil)
        } else {
            defaults.removeObject(forKey: Key.sharedHouseholdUntil)
        }
    }

    /// Whether what this device shared now reaches further than its own
    /// coverage (none at all when `ownUntil` is nil).
    nonisolated static func shouldRetract(sharedUntil: Date, ownUntil: Date?) -> Bool {
        guard let ownUntil else { return true }
        return ownUntil < sharedUntil.addingTimeInterval(-1)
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
        defaults.set(until, forKey: Key.sharedHouseholdUntil)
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
        purchaseNotice = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await refreshEntitlements()
                    await transaction.finish()
                } else {
                    purchaseError = "The App Store couldn't verify this purchase. Try Restore Purchases, or try again later."
                }
            case .pending:
                // Ask to Buy or another approval step; `Transaction.updates`
                // unlocks Premium once it's approved.
                purchaseNotice = "Your purchase is waiting for approval. Premium turns on automatically once it's approved."
            case .userCancelled:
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

    func clearPurchaseNotice() {
        purchaseNotice = nil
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
            isPremium: Entitlements.ownPremiumActive(isPremium: isPremium, until: ownPremiumUntil),
            debugForceFreeTier: debugForceFreeTier,
            unlocksEverythingForTesting: unlocksEverythingForTesting,
            householdPremiumActive: Entitlements.householdPremiumActive(until: householdPremiumUntil)
        )
    }

    /// Whether Premium is active for display purposes (Settings' status
    /// row), using the same precedence as `isUnlocked`.
    var isPremiumActive: Bool {
        Self.resolvedUnlock(
            isPremium: Entitlements.ownPremiumActive(isPremium: isPremium, until: ownPremiumUntil),
            debugForceFreeTier: debugForceFreeTier,
            unlocksEverythingForTesting: unlocksEverythingForTesting,
            householdPremiumActive: Entitlements.householdPremiumActive(until: householdPremiumUntil)
        )
    }

    /// `true` only when Premium is active *because of* a shared household
    /// purchase rather than this device's own — Settings' status row uses
    /// this to show "Premium (shared by <name>)" instead of plain "Active".
    var isPremiumViaHousehold: Bool {
        guard !Entitlements.ownPremiumActive(isPremium: isPremium, until: ownPremiumUntil), !debugForceFreeTier, !unlocksEverythingForTesting else { return false }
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
