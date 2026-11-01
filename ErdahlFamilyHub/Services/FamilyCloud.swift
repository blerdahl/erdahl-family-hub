import CloudKit
import Foundation
import Observation

/// First step of moving family data off `FamilySyncStore`'s public database
/// (shared between every install under one container, with no real privacy
/// boundary) and onto a zone that is private to one family and explicitly
/// shared between the two parents' own Apple IDs — differentiation.md's
/// "Built for two partners... through CloudKit sharing, so no one shares a
/// login" principle.
///
/// The family owner (whichever phone sets up sharing first) keeps a custom
/// "Family" zone in their own PRIVATE database and shares the whole zone
/// with one zone-wide `CKShare`. A partner who accepts that invite reads and
/// writes the same zone through `sharedCloudDatabase` instead of a private
/// database of their own.
///
/// This only stands up the zone, the share, and the invite/accept flow.
/// Nothing reads or writes family data through it yet — `FamilySyncStore`
/// and every existing caller are untouched, so Ben, Jordyn, and Jack's data
/// keeps working exactly as before until a later pass migrates callers over
/// one at a time.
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

    /// Exposed for `CloudSharingView`, which needs the same container the
    /// share was created or accepted through.
    var sharingContainer: CKContainer? { container }

    /// True once this device has accepted an invite into a partner's zone,
    /// rather than owning the "Family" zone it set up itself. CloudKit keeps
    /// no "am I the owner" flag once a share exists, so this is tracked
    /// locally, per device.
    private(set) var isParticipant: Bool {
        get { defaults.bool(forKey: Key.isParticipant) }
        set { defaults.set(newValue, forKey: Key.isParticipant) }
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
    /// one. Returns `nil` when CloudKit isn't available, this device is a
    /// participant (only the owner can invite), or the operation fails;
    /// every failure is reported through `errorMessage` rather than thrown.
    func createOrFetchShare() async -> CKShare? {
        guard let container, !isParticipant else { return nil }
        isSettingUp = true
        defer { isSettingUp = false }

        let database = container.privateCloudDatabase
        let ownZoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        do {
            try await ensureZoneExists(ownZoneID, in: database)
            if let existing = try await fetchExistingShare(for: ownZoneID, in: database) {
                share = existing
                return existing
            }
            let newShare = CKShare(recordZoneID: ownZoneID)
            newShare[CKShare.SystemFieldKey.title] = "Family" as CKRecordValue
            let saved = try await database.save(newShare)
            let savedShare = (saved as? CKShare) ?? newShare
            share = savedShare
            return savedShare
        } catch {
            report(error)
            return nil
        }
    }

    /// Processes a share invite accepted outside the app (Messages, Mail, or
    /// the system share sheet), which lands here through
    /// `application(_:userDidAcceptCloudKitShareWith:)`. Marks this device
    /// as a participant and remembers the shared zone so `database` and
    /// `zoneID` route through `sharedCloudDatabase` from then on.
    func acceptShare(metadata: CKShare.Metadata) async {
        guard let container else { return }
        let operation = CKAcceptSharesOperation(shareMetadatas: [metadata])
        // `rootRecordID` is only valid for a share of a single record tree and
        // traps for a zone-wide share; the share's own `recordID.zoneID` is
        // the shared zone in both cases, so it's the only safe way to read it.
        let zoneID = metadata.share.recordID.zoneID
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            operation.acceptSharesResultBlock = { [weak self] result in
                Task { @MainActor in
                    if case .failure(let error) = result {
                        self?.report(error)
                    } else {
                        self?.isParticipant = true
                        self?.participantZoneID = zoneID
                    }
                    continuation.resume()
                }
            }
            container.add(operation)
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
    }
}
