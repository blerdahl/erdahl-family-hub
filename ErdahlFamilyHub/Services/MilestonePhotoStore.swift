import CloudKit
import Foundation
import Observation
import UIKit

private struct MilestonePhotoMeta: Codable {
    var milestoneID: String
    var updatedAt: Date
}

/// Optional photo attached to a baby milestone or memory, keyed by the
/// milestone's Reminders identifier or, for a memory, `JackMemoryPhotoKey`.
/// The JPEG always lands in Application Support first; `FamilyCloud`'s
/// private "Family" zone is a best-effort mirror on top so the other phone
/// sees it too, the same way `FamilySyncStore` works — see `FamilyCloud`
/// and differentiation.md's "Private and on-device" principle. An install
/// that predates zone sharing also reads the old shared public database as
/// a fallback until `FamilyCloud` finishes copying its records into the
/// zone; a new family's install never has anything there and never writes
/// to it.
@MainActor
@Observable
final class MilestonePhotoStore: HubErrorReporting {
    static let recordType = "MilestonePhoto"
    private static let maxDimension: CGFloat = 1600
    private static let jpegQuality: CGFloat = 0.7
    private static let zoneChangeTokenKey = "milestonePhotos.zoneChangeToken"

    /// Internal (not `fileprivate`) so `FamilyCloudRecordCopy` can read these
    /// same key names when migrating a public-database record into the
    /// private zone, rather than duplicating the string literals.
    enum Field {
        static let milestoneKey = "milestoneKey"
        static let image = "image"
        static let updatedAt = "updatedAt"
    }

    private(set) var photoIDs: Set<String> = []
    var errorMessage: String?

    private let familyCloud: FamilyCloud
    private let defaults: UserDefaults
    private let photosDirectory: URL
    private let metaURL: URL
    private var meta: [String: MilestonePhotoMeta] = [:]
    private let cache = NSCache<NSString, UIImage>()

    init(familyCloud: FamilyCloud, defaults: UserDefaults = .standard) {
        self.familyCloud = familyCloud
        self.defaults = defaults
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        photosDirectory = base.appendingPathComponent("MilestonePhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
        metaURL = base.appendingPathComponent("MilestonePhotos.json")
        meta = Self.loadMeta(from: metaURL)
        photoIDs = Set(meta.keys).filter { FileManager.default.fileExists(atPath: Self.fileURL(for: $0, in: photosDirectory).path) }
    }

    /// The change token from the last successful zone delta fetch, so the
    /// next one only pulls what changed since then.
    private var zoneChangeToken: CKServerChangeToken? {
        get {
            guard let data = defaults.data(forKey: Self.zoneChangeTokenKey) else { return nil }
            return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
        }
        set {
            guard let newValue, let data = try? NSKeyedArchiver.archivedData(withRootObject: newValue, requiringSecureCoding: true) else {
                defaults.removeObject(forKey: Self.zoneChangeTokenKey)
                return
            }
            defaults.set(data, forKey: Self.zoneChangeTokenKey)
        }
    }

    func hasPhoto(for milestoneID: String) -> Bool {
        photoIDs.contains(milestoneID)
    }

    /// Reads the cached JPEG for `milestoneID`, if any. Backed by an
    /// in-memory cache since the timeline re-reads this on every render.
    func thumbnail(for milestoneID: String) -> UIImage? {
        if let cached = cache.object(forKey: milestoneID as NSString) {
            return cached
        }
        guard let data = try? Data(contentsOf: Self.fileURL(for: milestoneID, in: photosDirectory)),
              let image = UIImage(data: data) else {
            return nil
        }
        cache.setObject(image, forKey: milestoneID as NSString)
        return image
    }

    /// Downscales to at most 1600px on the long side, saves the JPEG
    /// locally right away, then best-effort pushes it to the family zone.
    /// Never writes to the legacy public database.
    func savePhoto(_ image: UIImage, for milestoneID: String) async {
        guard let jpeg = Self.downscaledJPEG(image) else { return }
        let url = Self.fileURL(for: milestoneID, in: photosDirectory)
        do {
            try jpeg.write(to: url, options: .atomic)
        } catch {
            report(error)
            return
        }
        let record = MilestonePhotoMeta(milestoneID: milestoneID, updatedAt: Date())
        meta[milestoneID] = record
        saveMeta()
        photoIDs.insert(milestoneID)
        cache.removeObject(forKey: milestoneID as NSString)

        guard await familyCloud.ensureZoneReady(), let database = familyCloud.database, let zoneID = familyCloud.zoneID else { return }
        try? await push(jpeg, record: record, to: database, zoneID: zoneID)
    }

    func removePhoto(for milestoneID: String) {
        try? FileManager.default.removeItem(at: Self.fileURL(for: milestoneID, in: photosDirectory))
        meta.removeValue(forKey: milestoneID)
        saveMeta()
        photoIDs.remove(milestoneID)
        cache.removeObject(forKey: milestoneID as NSString)

        guard let database = familyCloud.database, let zoneID = familyCloud.zoneID else { return }
        Task {
            try? await database.deleteRecord(withID: CKRecord.ID(recordName: milestoneID, zoneID: zoneID))
        }
    }

    /// Pulls everything that changed in the family zone since the last
    /// sync and saves any that are new or newer than what is cached
    /// locally. Until this device's one-time migration out of the legacy
    /// public database finishes, also pulls everything from there the same
    /// way, so an existing install keeps seeing both sides while it catches
    /// up.
    func fetchAll() async {
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
        familyCloud.migratePublicRecordsIfNeeded()

        if await familyCloud.ensureZoneReady(), let changes = await familyCloud.fetchZoneChanges(since: zoneChangeToken) {
            for ckRecord in changes.changed where ckRecord.recordType == Self.recordType {
                await applyRemote(ckRecord)
            }
            for deletedID in changes.deletedIDs {
                removeLocal(milestoneID: deletedID.recordName)
            }
            zoneChangeToken = changes.token
        }

        guard !familyCloud.hasMigratedPublicRecords, let legacyDatabase = EFHCloudKit.publicDatabase else { return }
        let query = CKQuery(recordType: Self.recordType, predicate: NSPredicate(value: true))
        guard let (matches, _) = try? await legacyDatabase.records(matching: query) else { return }
        for (_, result) in matches {
            guard case .success(let ckRecord) = result, await familyCloud.isOwnLegacyRecord(ckRecord) else { continue }
            await applyRemote(ckRecord)
        }
    }

    /// Drops a photo the family zone no longer has, reported through
    /// `CKFetchRecordZoneChangesOperation`'s deleted-record ids.
    private func removeLocal(milestoneID: String) {
        guard meta.removeValue(forKey: milestoneID) != nil else { return }
        saveMeta()
        try? FileManager.default.removeItem(at: Self.fileURL(for: milestoneID, in: photosDirectory))
        photoIDs.remove(milestoneID)
        cache.removeObject(forKey: milestoneID as NSString)
    }

    private func applyRemote(_ ckRecord: CKRecord) async {
        guard let milestoneID = ckRecord[Field.milestoneKey] as? String,
              let updatedAt = ckRecord[Field.updatedAt] as? Date,
              let asset = ckRecord[Field.image] as? CKAsset,
              let fileURL = asset.fileURL else {
            return
        }
        if let existing = meta[milestoneID], existing.updatedAt >= updatedAt {
            return
        }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard (try? data.write(to: Self.fileURL(for: milestoneID, in: photosDirectory), options: .atomic)) != nil else {
            return
        }
        meta[milestoneID] = MilestonePhotoMeta(milestoneID: milestoneID, updatedAt: updatedAt)
        saveMeta()
        photoIDs.insert(milestoneID)
        cache.removeObject(forKey: milestoneID as NSString)
    }

    private func push(_ jpeg: Data, record: MilestonePhotoMeta, to database: CKDatabase, zoneID: CKRecordZone.ID) async throws {
        let recordID = CKRecord.ID(recordName: record.milestoneID, zoneID: zoneID)
        let ckRecord: CKRecord
        if let existing = try? await database.record(for: recordID) {
            ckRecord = existing
        } else {
            ckRecord = CKRecord(recordType: Self.recordType, recordID: recordID)
        }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: false)
            .appendingPathExtension("jpg")
        try jpeg.write(to: tempURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        ckRecord[Field.milestoneKey] = record.milestoneID
        ckRecord[Field.image] = CKAsset(fileURL: tempURL)
        ckRecord[Field.updatedAt] = record.updatedAt
        _ = try await database.save(ckRecord)
    }

    private static func fileURL(for milestoneID: String, in directory: URL) -> URL {
        directory.appendingPathComponent(milestoneID).appendingPathExtension("jpg")
    }

    /// Resizes so the longest side is at most 1600px, then re-encodes as a
    /// ~0.7 quality JPEG, matching what both the local cache and the
    /// CloudKit asset store.
    private static func downscaledJPEG(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(maxDimension / longest, 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: jpegQuality)
    }

    /// Called from Settings' "Delete all my data": removes every cached
    /// JPEG and the metadata file, and forgets the zone change token.
    /// `FamilyCloud.deleteFamilyData()` handles the CloudKit side.
    func deleteAllLocalData() {
        for id in photoIDs {
            try? FileManager.default.removeItem(at: Self.fileURL(for: id, in: photosDirectory))
        }
        meta = [:]
        photoIDs = []
        cache.removeAllObjects()
        zoneChangeToken = nil
        try? FileManager.default.removeItem(at: metaURL)
    }

    private func saveMeta() {
        do {
            let data = try JSONEncoder().encode(meta)
            try data.write(to: metaURL, options: .atomic)
        } catch {
            report(error)
        }
    }

    private static func loadMeta(from url: URL) -> [String: MilestonePhotoMeta] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: MilestonePhotoMeta].self, from: data)) ?? [:]
    }
}
