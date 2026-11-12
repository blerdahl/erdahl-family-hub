import CloudKit
import Foundation
import Observation

/// Moves family data off the public database (shared between every install
/// under one container, with no real privacy boundary) and onto a zone that
/// is private to one family and explicitly shared between the two parents'
/// own Apple IDs — differentiation.md's "Built for two partners... through
/// CloudKit sharing, so no one shares a login" principle.
///
/// The family owner (whichever phone sets up sharing first) keeps a custom
/// "Family" zone in their own PRIVATE database and shares the whole zone
/// with one zone-wide `CKShare`. A partner who accepts that invite reads and
/// writes the same zone through `sharedCloudDatabase` instead of a private
/// database of their own.
///
/// Besides the zone, the share, and the invite/accept flow, this is also
/// where `FamilySyncStore` and `MilestonePhotoStore` get the zone and
/// database they read and write through, and where the one-time copy of
/// this family's pre-sharing data out of the public database happens (see
/// `migratePublicRecordsIfNeeded`).
///
/// Gated the same way as `EFHCloudKit`: silently unavailable unless
/// `EFHCloudKitEnabled` is set and the device has an iCloud account. Every
/// operation is best-effort and reports through `errorMessage` instead of
/// throwing past its own boundary, so a CloudKit failure never crashes the
/// app or blocks local use.
@MainActor
@Observable
final class FamilyCloud: HubErrorReporting {
    static let zoneName = "Family"

    var errorMessage: String?
    private(set) var share: CKShare?
    private(set) var isSettingUp = false

    /// True once the owner's zone is confirmed to exist in CloudKit this
    /// launch, so repeated calls from `FamilySyncStore` and
    /// `MilestonePhotoStore` don't each re-check it over the network.
    private var hasEnsuredZone = false
    private var isMigratingPublicRecords = false

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `nil` whenever CloudKit sharing shouldn't be touched: the entitlement
    /// is off in Info.plist, or this device has no active iCloud account.
    private var container: CKContainer? {
        guard EFHCloudKit.isAvailable else { return nil }
        return CKContainer(identifier: EFHCloudKit.containerIdentifier)
    }

    /// Exposed for `CloudSharingPresenter`, which needs the same container
    /// the share was created or accepted through.
    var sharingContainer: CKContainer? { container }

    /// True once this device has accepted an invite into a partner's zone,
    /// rather than owning the "Family" zone it set up itself. CloudKit keeps
    /// no "am I the owner" flag once a share exists, so this is tracked
    /// locally, per device.
    private(set) var isParticipant: Bool {
        get { defaults.bool(forKey: Key.isParticipant) }
        set { defaults.set(newValue, forKey: Key.isParticipant) }
    }

    /// True once this device has copied this family's pre-sharing
    /// `FamilyExtra` and `MilestonePhoto` records out of the public
    /// database and into the private zone (or confirmed there was nothing
    /// to copy). Sticky per device, like `isParticipant`.
    private(set) var hasMigratedPublicRecords: Bool {
        get { defaults.bool(forKey: Key.hasMigratedPublicRecords) }
        set { defaults.set(newValue, forKey: Key.hasMigratedPublicRecords) }
    }

    /// The owner-scoped zone id a participant captured from the share's
    /// metadata when accepting, since a participant's zone id carries the
    /// owner's record name rather than `CKCurrentUserDefaultName`.
    private var participantZoneID: CKRecordZone.ID? {
        get {
            guard let ownerName = defaults.string(forKey: Key.participantZoneOwnerName) else { return nil }
            return CKRecordZone.ID(zoneName: Self.zoneName, ownerName: ownerName)
        }
        set {
            defaults.set(newValue?.ownerName, forKey: Key.participantZoneOwnerName)
        }
    }

    /// The zone this device's family records belong to: the captured zone
    /// from an accepted invite, or this device's own "Family" zone if it is
    /// the owner. `nil` when CloudKit isn't available.
    var zoneID: CKRecordZone.ID? {
        guard container != nil else { return nil }
        return isParticipant ? participantZoneID : CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
    }

    /// The database family records should go through on this device: the
    /// shared database once a partner has accepted an invite into someone
    /// else's zone, otherwise this device's own private database. `nil`
    /// when CloudKit isn't available.
    var database: CKDatabase? {
        guard let container else { return nil }
        return isParticipant ? container.sharedCloudDatabase : container.privateCloudDatabase
    }

    /// Creates the private "Family" zone if it doesn't exist yet, then
    /// fetches its existing zone-wide `CKShare` or creates and saves a new
    /// one. Fails with `.alreadyParticipant` when this device joined
    /// someone else's family (only the owner can invite), `.entitlementDisabled`
    /// or `.account` when CloudKit itself isn't usable, or `.cloudKit`/`.other`
    /// when the network call fails — every failure is also reported through
    /// `errorMessage` for consistency with the rest of this type, but the
    /// `Result` is what callers should show to the user, since `errorMessage`
    /// alone can't distinguish these cases.
    func createOrFetchShare() async -> Result<CKShare, ShareError> {
        guard !isParticipant else { return .failure(.alreadyParticipant) }
        guard EFHCloudKit.isEntitlementEnabled else {
            return .failure(.entitlementDisabled)
        }
        guard let container else {
            // `container` is nil because `EFHCloudKit.isAvailable` saw no
            // ubiquity identity token; ask CloudKit directly for *why* so
            // the alert can say something more useful than "unavailable".
            let diagnosticContainer = CKContainer(identifier: EFHCloudKit.containerIdentifier)
            let status = (try? await diagnosticContainer.accountStatus()) ?? .couldNotDetermine
            return .failure(.account(status))
        }
        isSettingUp = true
        defer { isSettingUp = false }

        let database = container.privateCloudDatabase
        let ownZoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        do {
            try await ensureZoneExists(ownZoneID, in: database)
            if let existing = try await fetchExistingShare(for: ownZoneID, in: database) {
                share = existing
                return .success(existing)
            }
            let newShare = CKShare(recordZoneID: ownZoneID)
            newShare[CKShare.SystemFieldKey.title] = "Family" as CKRecordValue
            newShare.publicPermission = .none
            let saved = try await database.save(newShare)
            let savedShare = (saved as? CKShare) ?? newShare
            share = savedShare
            return .success(savedShare)
        } catch let error as CKError {
            report(error)
            return .failure(.cloudKit(error))
        } catch {
            report(error)
            return .failure(.other(error))
        }
    }

    /// Why `createOrFetchShare()` couldn't hand back a share, specific
    /// enough that `FamilyProfileEditView` can show a real explanation
    /// instead of silently doing nothing.
    enum ShareError: Error {
        /// This device already accepted an invite into someone else's
        /// family; only the owner's device holds the zone to share.
        case alreadyParticipant
        /// `EFHCloudKitEnabled` is off in this build's Info.plist.
        case entitlementDisabled
        /// No usable iCloud account on this device, with the specific
        /// reason from `CKContainer.accountStatus()`.
        case account(CKAccountStatus)
        /// The share/zone CloudKit call itself failed.
        case cloudKit(CKError)
        case other(Error)

        /// User-facing explanation, specific enough to act on: tells a
        /// signed-out user to sign in, and — for the handful of CKError
        /// codes a Production environment missing its schema would throw —
        /// points at the real cause instead of a generic CloudKit error.
        var alertMessage: String {
            switch self {
            case .alreadyParticipant:
                return "This phone already joined a family as a partner. Only the phone that first set up the family can invite someone else."
            case .entitlementDisabled:
                return "This build doesn't have iCloud sharing turned on."
            case .account(let status):
                return Self.message(for: status)
            case .cloudKit(let error):
                return Self.message(for: error)
            case .other(let error):
                return error.localizedDescription
            }
        }

        private static func message(for status: CKAccountStatus) -> String {
            switch status {
            case .available:
                return "iCloud is available, but setting up sharing failed. Try again."
            case .noAccount:
                return "This phone isn't signed into iCloud. Turn on iCloud in Settings to invite a partner."
            case .restricted:
                return "iCloud is restricted on this phone (parental controls or a device policy), so it can't invite a partner."
            case .temporarilyUnavailable:
                return "iCloud is temporarily unavailable. Try again in a moment."
            case .couldNotDetermine:
                return "iCloud's status can't be determined right now. Check Settings > iCloud and try again."
            @unknown default:
                return "iCloud is unavailable on this phone right now."
            }
        }

        /// Used both for `.cloudKit` here and for errors `UICloudSharingController`
        /// itself reports after this returns a share (see `CloudSharingPresenter`),
        /// so every CloudKit failure in the invite flow reads the same way.
        static func message(for error: Error) -> String {
            guard let ckError = error as? CKError else { return error.localizedDescription }
            let base = "\(ckError.localizedDescription) (CKError.\(ckError.code), \(ckError.code.rawValue))"
            switch ckError.code {
            case .unknownItem, .invalidArguments, .serverRejectedRequest, .incompatibleVersion, .constraintViolation:
                return base + "\n\nThis can happen when the CloudKit schema (the \"Family\" zone's record types) hasn't been deployed from Development to the Production environment yet — TestFlight always runs against Production. Check CloudKit Console."
            case .notAuthenticated:
                return "This phone isn't signed into iCloud. Turn on iCloud in Settings to invite a partner."
            case .networkUnavailable, .networkFailure:
                return "No network connection. Try again once you're back online."
            case .quotaExceeded:
                return "This iCloud account is out of storage space."
            case .permissionFailure:
                return base + "\n\nCheck this app's iCloud permissions in Settings."
            default:
                return base
            }
        }
    }

    /// Processes a share invite accepted outside the app (Messages, Mail, or
    /// the system share sheet), which lands here through
    /// `application(_:userDidAcceptCloudKitShareWith:)`. Marks this device
    /// as a participant and remembers the shared zone so `database` and
    /// `zoneID` route through `sharedCloudDatabase` from then on.
    func acceptShare(metadata: CKShare.Metadata) async {
        guard let container else {
            errorMessage = "Couldn't join the family share — try opening the invite again."
            return
        }
        let operation = CKAcceptSharesOperation(shareMetadatas: [metadata])
        // `rootRecordID` is only valid for a share of a single record tree and
        // traps for a zone-wide share; the share's own `recordID.zoneID` is
        // the shared zone in both cases, so it's the only safe way to read it.
        let zoneID = metadata.share.recordID.zoneID
        let result = await Self.runAcceptShares(operation, in: container)
        if case .failure(let error) = result {
            // Leads with a clear, actionable message — `report(error)`
            // alone surfaces only the raw CKError description, which told
            // a partner nothing about what to do next.
            errorMessage = "Couldn't join the family share — try opening the invite again.\n\n" + ShareError.message(for: error)
        } else {
            isParticipant = true
            participantZoneID = zoneID
        }
    }

    /// Makes sure this device can read and write the family zone before
    /// `FamilySyncStore` or `MilestonePhotoStore` touch it: a participant's
    /// zone already exists (the owner created it when sharing), and the
    /// owner creates it here on first use. Cached in memory for the rest of
    /// this launch so every fetch doesn't re-check CloudKit.
    func ensureZoneReady() async -> Bool {
        guard let zoneID else { return false }
        if isParticipant || hasEnsuredZone { return true }
        guard let database else { return false }
        do {
            try await ensureZoneExists(zoneID, in: database)
            hasEnsuredZone = true
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// Everything that changed in the family zone since `token`, fetched
    /// through `CKFetchRecordZoneChangesOperation` so a sync after the
    /// first one only pulls the delta rather than every record. `nil` when
    /// CloudKit or the zone isn't ready. The caller filters `changed` by
    /// its own record type (the zone holds more than one) and is
    /// responsible for persisting the returned token for next time.
    func fetchZoneChanges(since token: CKServerChangeToken?) async -> (changed: [CKRecord], deletedIDs: [CKRecord.ID], token: CKServerChangeToken?)? {
        guard let zoneID, let database else { return nil }

        let configuration = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
        configuration.previousServerChangeToken = token
        let operation = CKFetchRecordZoneChangesOperation(
            recordZoneIDs: [zoneID],
            configurationsByRecordZoneID: [zoneID: configuration]
        )
        operation.fetchAllChanges = true

        let outcome = await Self.runZoneChanges(operation, in: database)
        if let error = outcome.error { report(error) }
        return (outcome.changed, outcome.deletedIDs, outcome.token)
    }

    private nonisolated static func runAcceptShares(
        _ operation: CKAcceptSharesOperation,
        in container: CKContainer
    ) async -> Result<Void, Error> {
        await withCheckedContinuation { continuation in
            operation.acceptSharesResultBlock = { @Sendable result in
                continuation.resume(returning: result)
            }
            container.add(operation)
        }
    }

    /// Runs the operation from a nonisolated context so CloudKit's
    /// background-queue callbacks are never inferred as MainActor-isolated
    /// (which traps at runtime when they fire off the main thread).
    private nonisolated static func runZoneChanges(
        _ operation: CKFetchRecordZoneChangesOperation,
        in database: CKDatabase
    ) async -> (changed: [CKRecord], deletedIDs: [CKRecord.ID], token: CKServerChangeToken?, error: Error?) {
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var changed: [CKRecord] = []
            var deletedIDs: [CKRecord.ID] = []
            var token: CKServerChangeToken?
        }
        let box = Box()
        operation.recordWasChangedBlock = { @Sendable _, result in
            if case .success(let record) = result {
                box.lock.lock(); box.changed.append(record); box.lock.unlock()
            }
        }
        operation.recordWithIDWasDeletedBlock = { @Sendable recordID, _ in
            box.lock.lock(); box.deletedIDs.append(recordID); box.lock.unlock()
        }
        operation.recordZoneFetchResultBlock = { @Sendable _, result in
            if case .success(let success) = result {
                box.lock.lock(); box.token = success.serverChangeToken; box.lock.unlock()
            }
        }
        return await withCheckedContinuation { continuation in
            operation.fetchRecordZoneChangesResultBlock = { @Sendable result in
                var error: Error?
                if case .failure(let failure) = result { error = failure }
                box.lock.lock()
                let value = (box.changed, box.deletedIDs, box.token, error)
                box.lock.unlock()
                continuation.resume(returning: value)
            }
            database.add(operation)
        }
    }

    /// Record types this family's data lived under in the public database
    /// before zone sharing existed, migrated once by `migratePublicRecordsIfNeeded`.
    private static let migratedRecordTypes = [FamilySyncStore.recordType, MilestonePhotoStore.recordType]

    /// Copies this family's existing `FamilyExtra` and `MilestonePhoto`
    /// records out of the shared public database and into the private
    /// "Family" zone, once, and only on the device that owns that zone —
    /// never a participant, since the owner's copy already reaches them
    /// through the share once they accept it. Deletes each public original
    /// right after it's safely copied, so the public database ends up
    /// empty once this finishes. That's what keeps a brand-new family's own
    /// first run of this same check — every install runs it once — from
    /// finding (and copying in) another family's old data: there's nothing
    /// left there to find once an existing install like Ben and Jordyn's
    /// has migrated.
    @ObservationIgnored private var attemptedPublicMigrationThisLaunch = false

    func migratePublicRecordsIfNeeded() async {
        guard !hasMigratedPublicRecords, !isParticipant, !isMigratingPublicRecords else { return }
        // Once per launch: the 60-second foreground poll (8801) calls this
        // through `FamilySyncStore.fetchAll()`, and a migration that keeps
        // failing shouldn't re-query the public database and re-raise its
        // error every minute.
        guard !attemptedPublicMigrationThisLaunch else { return }
        guard let publicDatabase = EFHCloudKit.publicDatabase else { return }
        isMigratingPublicRecords = true
        defer { isMigratingPublicRecords = false }

        guard await ensureZoneReady(), let zoneID, let privateDatabase = database else { return }
        attemptedPublicMigrationThisLaunch = true
        do {
            for recordType in Self.migratedRecordTypes {
                try await copyRecords(ofType: recordType, from: publicDatabase, to: privateDatabase, zoneID: zoneID)
            }
            hasMigratedPublicRecords = true
        } catch {
            report(error)
        }
    }

    private func copyRecords(ofType recordType: String, from source: CKDatabase, to destination: CKDatabase, zoneID: CKRecordZone.ID) async throws {
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        let (matches, _) = try await source.records(matching: query)
        for (_, result) in matches {
            guard case .success(let record) = result else { continue }
            let copyID = CKRecord.ID(recordName: record.recordID.recordName, zoneID: zoneID)
            // A record with this id can already be sitting in the private
            // zone if an earlier run copied it but then failed (and, before
            // `deleteRecordRetrying`, silently gave up) deleting the public
            // original — that left `hasMigratedPublicRecords` unset, so a
            // later run would otherwise copy the same record again. Skip
            // the copy in that case; still try to finish cleaning up the
            // public original below.
            if await recordExists(copyID, in: destination) == false {
                let copy = CKRecord(recordType: record.recordType, recordID: copyID)
                for key in record.allKeys() {
                    copy[key] = record[key]
                }
                _ = try await destination.save(copy)
            }
            await deleteRecordRetrying(record.recordID, from: source)
        }
    }

    /// Whether `id` already exists in `database` — `record(for:)` throws
    /// `CKError.unknownItem` (among other errors) when it doesn't, so any
    /// failure is treated as "doesn't exist" and falls through to copying,
    /// same as before this check existed.
    private func recordExists(_ id: CKRecord.ID, in database: CKDatabase) async -> Bool {
        do {
            _ = try await database.record(for: id)
            return true
        } catch {
            return false
        }
    }

    /// Deletes the public original once it's safely copied (or already was,
    /// per `recordExists` above). Retries once instead of the previous
    /// `try?`, which swallowed the failure outright and let the source
    /// record linger for `migratePublicRecordsIfNeeded` to find — and
    /// potentially re-copy — on a later run. A failure that survives the
    /// retry is reported through `errorMessage` rather than discarded, but
    /// doesn't stop the migration from moving on to the next record.
    private func deleteRecordRetrying(_ id: CKRecord.ID, from source: CKDatabase) async {
        for attempt in 1...2 {
            do {
                try await source.deleteRecord(withID: id)
                return
            } catch {
                if attempt == 2 {
                    report(error)
                }
            }
        }
    }

    /// Called from Settings' "Delete all my data". The owner's "Family" zone
    /// holds the zone-wide `CKShare`, so deleting the zone also revokes the
    /// partner's access to it — there's no data left to share once this
    /// finishes. A participant never deletes the owner's zone (that would
    /// destroy the owner's data and the share out from under them); it only
    /// forgets its own participant state so this device stops reading or
    /// writing the shared zone, leaving the owner's share intact.
    func deleteFamilyData() async {
        guard !isParticipant else {
            isParticipant = false
            participantZoneID = nil
            hasMigratedPublicRecords = false
            share = nil
            hasEnsuredZone = false
            return
        }
        if let container, let zoneID {
            do {
                try await container.privateCloudDatabase.deleteRecordZone(withID: zoneID)
            } catch {
                report(error)
            }
        }
        share = nil
        hasEnsuredZone = false
        hasMigratedPublicRecords = false
    }

    /// Called from Settings' "Leave family": unlike `deleteFamilyData()`
    /// (which also erases every record in the owner's zone, for "Delete all
    /// my data"), this only revokes sharing — the owner's zone and its
    /// records stay in CloudKit untouched, so sharing can be set up again
    /// later if needed.
    ///
    /// For a participant, deletes this device's own copy of the share
    /// record from the shared database — CloudKit's documented way for a
    /// participant to leave a share on their own, without the owner's
    /// involvement; the owner and any other participant keep their access.
    /// For the owner, deletes the zone-wide share record itself from their
    /// private database, which revokes every participant's access at once.
    /// Nothing to delete (CloudKit unavailable, or there was never a share)
    /// still counts as success, since the caller resets this device's local
    /// state either way.
    func leaveFamily() async -> Result<Void, ShareError> {
        guard let container else { return .success(()) }
        do {
            if isParticipant {
                if let zoneID {
                    let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
                    try await container.sharedCloudDatabase.deleteRecord(withID: shareID)
                }
                isParticipant = false
                participantZoneID = nil
            } else {
                let ownZoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
                var existingShare = share
                if existingShare == nil {
                    existingShare = try await fetchExistingShare(for: ownZoneID, in: container.privateCloudDatabase)
                }
                if let existingShare {
                    try await container.privateCloudDatabase.deleteRecord(withID: existingShare.recordID)
                }
            }
            share = nil
            return .success(())
        } catch let error as CKError where error.code == .unknownItem {
            // Already gone: never shared, or already left from another device.
            share = nil
            isParticipant = false
            participantZoneID = nil
            return .success(())
        } catch let error as CKError {
            report(error)
            return .failure(.cloudKit(error))
        } catch {
            report(error)
            return .failure(.other(error))
        }
    }

    private func ensureZoneExists(_ zoneID: CKRecordZone.ID, in database: CKDatabase) async throws {
        do {
            _ = try await database.recordZone(for: zoneID)
        } catch let error as CKError where error.code == .zoneNotFound {
            _ = try await database.save(CKRecordZone(zoneID: zoneID))
        }
    }

    private func fetchExistingShare(for zoneID: CKRecordZone.ID, in database: CKDatabase) async throws -> CKShare? {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        do {
            return try await database.record(for: shareID) as? CKShare
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    private enum Key {
        static let isParticipant = "familyCloud.isParticipant"
        static let participantZoneOwnerName = "familyCloud.participantZoneOwnerName"
        static let hasMigratedPublicRecords = "familyCloud.hasMigratedPublicRecords"
        static let hasCreatedPrivateSubscription = "familyCloud.hasCreatedPrivateSubscription"
        static let hasCreatedSharedSubscription = "familyCloud.hasCreatedSharedSubscription"
    }

    // MARK: - CloudKit push (see `FeatureFlags.cloudKitPushEnabled`)

    private var hasCreatedPrivateSubscription: Bool {
        get { defaults.bool(forKey: Key.hasCreatedPrivateSubscription) }
        set { defaults.set(newValue, forKey: Key.hasCreatedPrivateSubscription) }
    }

    private var hasCreatedSharedSubscription: Bool {
        get { defaults.bool(forKey: Key.hasCreatedSharedSubscription) }
        set { defaults.set(newValue, forKey: Key.hasCreatedSharedSubscription) }
    }

    /// Creates a silent `CKDatabaseSubscription` (no alert, just a
    /// background-fetch wake-up) on whichever database this device reads
    /// the family zone through — the owner's private database, or a
    /// participant's shared database — once per device, tracked the same
    /// sticky-per-device way as `hasMigratedPublicRecords`/`isParticipant`
    /// above. No-ops entirely while `FeatureFlags.cloudKitPushEnabled` is
    /// `false`, which it is until Ben turns on the Push Notifications
    /// capability (see that flag's doc comment for the full checklist).
    /// Called from `FamilyCloudAppDelegate` right after this device
    /// registers for remote notifications.
    func ensureCloudKitSubscriptions() async {
        guard FeatureFlags.cloudKitPushEnabled, let container else { return }
        if isParticipant {
            guard !hasCreatedSharedSubscription else { return }
            if await saveDatabaseSubscription(id: "familyhub-shared", in: container.sharedCloudDatabase) {
                hasCreatedSharedSubscription = true
            }
        } else {
            guard !hasCreatedPrivateSubscription else { return }
            if await saveDatabaseSubscription(id: "familyhub-private", in: container.privateCloudDatabase) {
                hasCreatedPrivateSubscription = true
            }
        }
    }

    private func saveDatabaseSubscription(id: String, in database: CKDatabase) async -> Bool {
        let subscription = CKDatabaseSubscription(subscriptionID: id)
        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        subscription.notificationInfo = notificationInfo
        do {
            _ = try await database.save(subscription)
            return true
        } catch let error as CKError where error.code == .serverRejectedRequest {
            // Already exists from an earlier run that saved the
            // subscription but crashed/was killed before the local flag
            // above got set — treat that as success rather than retrying
            // forever.
            return true
        } catch {
            report(error)
            return false
        }
    }
}
