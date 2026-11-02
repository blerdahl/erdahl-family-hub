import Combine
import Foundation
import Observation
import WidgetKit

/// BrightDoor's own feed/sleep/diaper log, synced through `FamilySyncStore` so
/// both phones see the same entries without depending on the unofficial
/// Huckleberry API. One record per entry, keyed by the entry's id, the same
/// pattern `JackSolidsStore` uses — so a feed Ben logs and one Jordyn logs
/// around the same time don't clobber each other. Deleting an entry writes a
/// tombstone payload rather than removing the record, since
/// `FamilySyncStore` has no delete.
///
/// Every save/delete also refreshes the `BrightDoorWidgets` snapshot and the
/// sleep Live Activity, since those read `familyProfile`'s selected kid the
/// same way this store's callers do — undoing a log is just another
/// save/delete, so undo stays in sync for free.
@MainActor
@Observable
final class JackNativeLogStore {
    private static let keyPrefix = "nativelog:"
    private static let deletedPayload = "deleted"

    private let familySync: FamilySyncStore
    private let familyProfile: FamilyProfileStore
    private var cancellable: AnyCancellable?

    private(set) var entries: [NativeLogEntry] = []

    init(familySync: FamilySyncStore, familyProfile: FamilyProfileStore) {
        self.familySync = familySync
        self.familyProfile = familyProfile
        entries = Self.parseEntries(from: familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.entries = Self.parseEntries(from: records)
            }
    }

    func fetchAll() async {
        await familySync.fetchAll()
    }

    func save(_ entry: NativeLogEntry) async {
        guard let payload = Self.encode(entry) else { return }
        await familySync.save(key: FamilySyncKey.nativeLog(entry.id), payload: payload)
        refreshWidgetSnapshot()
        if entry.kind == .sleep {
            if entry.sleep?.end != nil {
                LiveActivityManager.shared.endSleepActivities()
            } else {
                LiveActivityManager.shared.startSleep(childName: displayName(forKidID: entry.kidID), childID: entry.kidID, startedAt: entry.start)
            }
        }
    }

    func delete(id: String) async {
        let deletedEntry = entries.first { $0.id == id }
        await familySync.save(key: FamilySyncKey.nativeLog(id), payload: Self.deletedPayload)
        refreshWidgetSnapshot()
        if let deletedEntry, deletedEntry.kind == .sleep, deletedEntry.sleep?.end == nil {
            LiveActivityManager.shared.endSleepActivities()
        }
    }

    /// Feed events for `kidID`, converted to `JackFeedEvent` for merging
    /// into the Huckleberry-sourced charts, insights, and next-feed estimate.
    func feedEvents(forKidID kidID: String) -> [JackFeedEvent] {
        entries.feedEvents(forKidID: kidID)
    }

    /// Completed sleep events for `kidID`, converted to `JackSleepEvent` for
    /// merging into the Huckleberry-sourced sleep charts and insights.
    func sleepEvents(forKidID kidID: String) -> [JackSleepEvent] {
        entries.sleepEvents(forKidID: kidID)
    }

    /// Diaper events for `kidID`, converted to `JackDiaperEvent` for merging
    /// into the Huckleberry-sourced diaper chart and insights.
    func diaperEvents(forKidID kidID: String) -> [JackDiaperEvent] {
        entries.diaperEvents(forKidID: kidID)
    }

    /// The sleep currently running for `kidID` (started but not stopped), if any.
    func activeSleep(forKidID kidID: String) -> NativeLogEntry? {
        entries.activeSleep(forKidID: kidID)
    }

    private static func parseEntries(from records: [String: FamilyExtraRecord]) -> [NativeLogEntry] {
        records.values
            .compactMap { record -> NativeLogEntry? in
                guard record.key.hasPrefix(keyPrefix), record.payload != deletedPayload else { return nil }
                return decode(record.payload)
            }
            .sorted { $0.start < $1.start }
    }

    private static func encode(_ entry: NativeLogEntry) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entry) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ payload: String) -> NativeLogEntry? {
        guard let data = payload.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(NativeLogEntry.self, from: data)
    }

    // MARK: - BrightDoorWidgets

    /// Rebuilds the widget snapshot from `familySync.records` directly
    /// rather than `entries`, since the Combine sink that refreshes
    /// `entries` dispatches onto the main queue and hasn't necessarily run
    /// yet immediately after `await familySync.save(...)` returns.
    private func refreshWidgetSnapshot() {
        guard let kid = familyProfile.selectedKid else { return }
        let currentEntries = Self.parseEntries(from: familySync.records)
        let kidEntries = currentEntries.filter { $0.kidID == kid.id }
        let lastFeed = kidEntries.filter { $0.kind == .feed }.max { $0.start < $1.start }
        let lastDiaper = kidEntries.filter { $0.kind == .diaper }.max { $0.start < $1.start }
        let activeSleep = kidEntries.activeSleep(forKidID: kid.id)
        let snapshot = BrightDoorWidgetSnapshot(
            childName: familyProfile.kidName,
            childID: kid.id,
            lastFeedAt: lastFeed?.start,
            lastFeedAmountText: lastFeed.flatMap(Self.feedAmountText),
            lastDiaperAt: lastDiaper?.start,
            lastDiaperKind: lastDiaper?.diaper?.kind.title,
            sleepStartedAt: activeSleep?.start,
            updatedAt: Date()
        )
        BrightDoorWidgetStore.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func feedAmountText(_ entry: NativeLogEntry) -> String? {
        guard let feed = entry.feed else { return nil }
        switch feed.feedKind {
        case .bottle:
            guard let amount = feed.bottleAmount, let unit = feed.bottleUnit else { return nil }
            let formatted = amount.rounded() == amount ? String(Int(amount)) : String(format: "%.1f", amount)
            return "\(formatted) \(unit.label)"
        case .breast:
            let seconds = max(feed.leftSeconds ?? 0, feed.rightSeconds ?? 0)
            guard seconds > 0 else { return nil }
            return "\(Int((seconds / 60).rounded())) min"
        case .solids:
            return "Solids"
        }
    }

    private func displayName(forKidID kidID: String) -> String {
        guard let kid = familyProfile.profile?.kids.first(where: { $0.id == kidID }) else {
            return familyProfile.kidName
        }
        let trimmed = kid.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? familyProfile.kidName : trimmed
    }
}
