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

    /// Turns every log a widget `AppIntent` queued (through the app group
    /// container, while this app wasn't running to save it directly) into a
    /// real `NativeLogEntry`, synced the same way an in-app log is. Safe to
    /// call on every foreground: the queue is empty, and this is a no-op,
    /// unless a widget actually logged something since the last drain.
    ///
    /// A sleep start and its matching end can both be queued before the app
    /// ever runs in between (sleep can be short); `startsByID` catches that
    /// so the pair becomes one entry instead of an orphaned "end" with
    /// nothing to attach to. If only the end is queued, the matching start
    /// was already drained in an earlier foreground, so it's looked up in
    /// `entries` instead.
    func drainPendingWidgetLogs() async {
        let pending = BrightDoorPendingLogStore.drainAll()
        guard !pending.isEmpty else { return }
        let startsByID = Dictionary(
            uniqueKeysWithValues: pending.filter { $0.action == .sleepStart }.map { ($0.id, $0) }
        )
        for entry in pending.sorted(by: { $0.at < $1.at }) {
            switch entry.action {
            case .sleepStart:
                await save(.sleep(id: entry.id, kidID: entry.kidID, start: entry.at, end: nil))
            case .sleepEnd:
                if let start = startsByID[entry.id] {
                    await save(.sleep(id: entry.id, kidID: entry.kidID, start: start.at, end: entry.at))
                } else if var existing = entries.first(where: { $0.id == entry.id && $0.kind == .sleep }) {
                    existing.sleep?.end = entry.at
                    await save(existing)
                }
            case .feed:
                guard let feed = entry.feed else { continue }
                let fields = NativeFeedFields(
                    feedKind: JackFeedKind(rawValue: feed.feedKindRaw) ?? .bottle,
                    bottleAmount: feed.bottleAmount,
                    bottleUnit: feed.bottleUnitRaw.flatMap(VolumeUnit.init(rawValue:)),
                    leftSeconds: feed.leftSeconds,
                    rightSeconds: feed.rightSeconds,
                    solidFoodID: nil
                )
                await save(.feed(id: entry.id, kidID: entry.kidID, start: entry.at, fields: fields))
            case .diaper:
                let kind = entry.diaperKindRaw.flatMap(JackDiaperKind.init(rawValue:)) ?? .pee
                await save(.diaper(id: entry.id, kidID: entry.kidID, start: entry.at, kind: kind))
            }
        }
    }

    func save(_ entry: NativeLogEntry) async {
        guard let payload = Self.encode(entry) else { return }
        await familySync.save(key: FamilySyncKey.nativeLog(entry.id), payload: payload)
        refreshWidgetSnapshots()
        if entry.kind == .sleep {
            if entry.sleep?.end != nil {
                LiveActivityManager.shared.endSleepActivities(childID: entry.kidID)
            } else {
                LiveActivityManager.shared.startSleep(childName: displayName(forKidID: entry.kidID), childID: entry.kidID, startedAt: entry.start)
            }
        }
    }

    func delete(id: String) async {
        let deletedEntry = entries.first { $0.id == id }
        await familySync.save(key: FamilySyncKey.nativeLog(id), payload: Self.deletedPayload)
        refreshWidgetSnapshots()
        if let deletedEntry, deletedEntry.kind == .sleep, deletedEntry.sleep?.end == nil {
            LiveActivityManager.shared.endSleepActivities(childID: deletedEntry.kidID)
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

    /// Rebuilds every kid's widget snapshot (not just the selected one) from
    /// `familySync.records` directly rather than `entries`, since the
    /// Combine sink that refreshes `entries` dispatches onto the main queue
    /// and hasn't necessarily run yet immediately after
    /// `await familySync.save(...)` returns. Each kid's widgets (configured
    /// via `ChildEntity`/`SelectChildIntent`) read their own snapshot, so
    /// every kid needs an up-to-date one regardless of which kid is
    /// currently selected in the app. Also refreshes the kid roster
    /// (`ChildEntity`'s picker) and the default child id widgets fall back
    /// to when left unconfigured — so this is also the right place to call
    /// after a kid is added, renamed, or removed, not just after a log write.
    func refreshWidgetSnapshots() {
        let kids = familyProfile.profile?.kids ?? []
        BrightDoorWidgetStore.writeChildren(kids.map { BrightDoorChildSummary(id: $0.id, name: $0.name) })
        BrightDoorWidgetStore.setDefaultChildID(familyProfile.selectedKidID ?? kids.first?.id)
        guard !kids.isEmpty else { return }
        let currentEntries = Self.parseEntries(from: familySync.records)
        for kid in kids {
            let kidEntries = currentEntries.filter { $0.kidID == kid.id }
            let lastFeed = kidEntries.filter { $0.kind == .feed }.max { $0.start < $1.start }
            let lastDiaper = kidEntries.filter { $0.kind == .diaper }.max { $0.start < $1.start }
            let activeSleep = kidEntries.activeSleep(forKidID: kid.id)
            let snapshot = BrightDoorWidgetSnapshot(
                childName: displayName(forKidID: kid.id),
                childID: kid.id,
                lastFeedAt: lastFeed?.start,
                lastFeedAmountText: lastFeed.flatMap(Self.feedAmountText),
                lastFeedKindRaw: lastFeed?.feed?.feedKind.rawValue,
                lastFeedBottleAmount: lastFeed?.feed?.bottleAmount,
                lastFeedBottleUnitRaw: lastFeed?.feed?.bottleUnit?.rawValue,
                lastFeedLeftSeconds: lastFeed?.feed?.leftSeconds,
                lastFeedRightSeconds: lastFeed?.feed?.rightSeconds,
                lastDiaperAt: lastDiaper?.start,
                lastDiaperKind: lastDiaper?.diaper?.kind.title,
                sleepStartedAt: activeSleep?.start,
                activeSleepEntryID: activeSleep?.id,
                updatedAt: Date()
            )
            BrightDoorWidgetStore.write(snapshot, forChildID: kid.id)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Delegates to `BrightDoorFeedText`, shared with `LogFeedIntent`, so
    /// the app and a widget's one-tap feed describe an amount identically.
    private static func feedAmountText(_ entry: NativeLogEntry) -> String? {
        guard let feed = entry.feed else { return nil }
        return BrightDoorFeedText.amount(
            feedKindRaw: feed.feedKind.rawValue,
            bottleAmount: feed.bottleAmount,
            bottleUnitRaw: feed.bottleUnit?.rawValue,
            leftSeconds: feed.leftSeconds,
            rightSeconds: feed.rightSeconds
        )
    }

    private func displayName(forKidID kidID: String) -> String {
        guard let kid = familyProfile.profile?.kids.first(where: { $0.id == kidID }) else {
            return familyProfile.kidName
        }
        let trimmed = kid.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? familyProfile.kidName : trimmed
    }
}
