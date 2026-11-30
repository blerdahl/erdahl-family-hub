import Combine
import Foundation
import Observation

/// BrightDoor's own feed/sleep/diaper log, synced through `FamilySyncStore` so
/// both phones see the same entries. One record per entry, keyed by the
/// entry's id, the same pattern `JackSolidsStore` uses — so a feed one parent
/// logs and one the other parent logs around the same time don't clobber each other, the
/// same pattern `JackSolidsStore` uses — so a feed one parent logs and one the other parent logs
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
    private let onDutyShift: OnDutyShiftStore
    private var cancellable: AnyCancellable?
    private var widgetRefreshTask: Task<Void, Never>?
    /// Kids whose "start sleep" write is still in flight, so a double tap
    /// (or two start buttons at once) can't open two sleeps for one child.
    @ObservationIgnored private var startingSleepKidIDs: Set<String> = []
    /// Optional hook so the phone can also push the Watch application
    /// context after a roster or log change, without this store importing
    /// WatchConnectivity.
    var afterSnapshotRefresh: (() -> Void)?

    private(set) var entries: [NativeLogEntry] = []
    /// Called after every records update (including a partner's synced
    /// log), so the first child's `JackStore` dashboard, Home card and Ask
    /// facts refresh right away instead of on the next foreground.
    @ObservationIgnored var onEntriesChanged: (() -> Void)?

    init(familySync: FamilySyncStore, familyProfile: FamilyProfileStore, onDutyShift: OnDutyShiftStore) {
        self.familySync = familySync
        self.familyProfile = familyProfile
        self.onDutyShift = onDutyShift
        entries = Self.parseEntries(from: familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                #if DEBUG
                if DemoSeed.isActive { return }
                #endif
                guard let self else { return }
                let parsed = Self.parseEntries(from: records)
                let changed = parsed != self.entries
                self.entries = parsed
                if changed { self.onEntriesChanged?() }
                LiveActivityManager.shared.endStaleActivities(activeKidIDs: self.activeSleepKidIDs)
                // Catches a partner's CloudKit sync landing (or any other
                // record change not already followed by a direct
                // `refreshWidgetSnapshots()` call below) — debounced since
                // one `fetchAll()` can apply many changed records in a
                // tight loop, each publishing its own `records` update.
                self.scheduleWidgetSnapshotRefresh()
            }
    }

    /// Kids with a sleep that has started and not ended.
    var activeSleepKidIDs: Set<String> {
        Set(entries.filter { $0.kind == .sleep && $0.sleep?.end == nil }.map { $0.kidID })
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
            pending.filter { $0.action == .sleepStart }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        // Persists every queued entry first and reloads widget timelines
        // once at the end, rather than once per entry — a drain can carry
        // several queued logs (sleep can be short enough that both its
        // start and end queue before the app ever runs in between) and
        // each one doesn't need its own full `WidgetCenter` reload.
        var skippedStartIDs = Set<String>()
        for entry in pending.sorted(by: { $0.at < $1.at }) {
            switch entry.action {
            case .sleepStart:
                let logEntry = NativeLogEntry.sleep(id: entry.id, kidID: entry.kidID, start: entry.at, end: nil)
                // A widget/Siri start queued while the app (or a partner)
                // already started this child's sleep: keep the one running.
                if NativeLogEntry.isDuplicateSleepStart(logEntry, existing: entries, inFlightKidIDs: []) {
                    skippedStartIDs.insert(entry.id)
                    continue
                }
                await persist(logEntry)
                applyLiveActivity(for: logEntry)
            case .sleepEnd:
                if skippedStartIDs.contains(entry.id) {
                    // Its start was dropped in favour of the sleep already
                    // running, so this stop ends that one instead.
                    if var running = entries.activeSleep(forKidID: entry.kidID), entry.at >= running.start {
                        running.sleep?.end = entry.at
                        await persist(running)
                        applyLiveActivity(for: running)
                    }
                    continue
                }
                if let start = startsByID[entry.id] {
                    let logEntry = NativeLogEntry.sleep(id: entry.id, kidID: entry.kidID, start: start.at, end: entry.at)
                    await persist(logEntry)
                    applyLiveActivity(for: logEntry)
                } else if var existing = entries.first(where: { $0.id == entry.id && $0.kind == .sleep }) {
                    existing.sleep?.end = entry.at
                    await persist(existing)
                    applyLiveActivity(for: existing)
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
                await persist(.feed(id: entry.id, kidID: entry.kidID, start: entry.at, fields: fields))
            case .diaper:
                let kind = entry.diaperKindRaw.flatMap(JackDiaperKind.init(rawValue:)) ?? .pee
                await persist(.diaper(id: entry.id, kidID: entry.kidID, start: entry.at, kind: kind))
            }
        }
        refreshWidgetSnapshots()
    }

    func save(_ entry: NativeLogEntry) async {
        let startsSleep = entry.kind == .sleep && entry.sleep?.end == nil
        if startsSleep {
            if NativeLogEntry.isDuplicateSleepStart(entry, existing: entries, inFlightKidIDs: startingSleepKidIDs) { return }
            startingSleepKidIDs.insert(entry.kidID)
        }
        defer { if startsSleep { startingSleepKidIDs.remove(entry.kidID) } }
        await persist(entry)
        refreshWidgetSnapshots()
        applyLiveActivity(for: entry)
    }

    func delete(id: String) async {
        let deletedEntry = entries.first { $0.id == id }
        await familySync.save(key: FamilySyncKey.nativeLog(id), payload: Self.deletedPayload)
        syncEntriesFromRecords()
        refreshWidgetSnapshots()
        if let deletedEntry, deletedEntry.kind == .sleep, deletedEntry.sleep?.end == nil {
            LiveActivityManager.shared.endSleepActivities(childID: deletedEntry.kidID)
        }
    }

    /// The CloudKit write only, with none of `save(_:)`'s widget/Live
    /// Activity side effects — split out so `drainPendingWidgetLogs()` can
    /// persist several queued entries and apply those side effects once at
    /// the end instead of per entry.
    ///
    /// Defaults `loggedBy` to whoever was on duty when the logged event
    /// happened, so every call site (quick-log tiles, Ask, widgets, the
    /// full editor sheets) gets the same attribution without each needing
    /// to know about shifts itself. Never overwrites an attribution an
    /// entry already carries (e.g. re-saving an edited sleep end).
    private func persist(_ entry: NativeLogEntry) async {
        var entry = entry
        if entry.loggedBy == nil, let onDutyPerson = onDutyShift.activeShift(at: entry.start)?.personID {
            entry.loggedBy = onDutyPerson
        }
        guard let payload = Self.encode(entry) else { return }
        await familySync.save(key: FamilySyncKey.nativeLog(entry.id), payload: payload)
        syncEntriesFromRecords()
    }

    /// `familySync.save` applies the record locally right away, but the
    /// `$records` sink only lands on the next main-queue turn — so anything
    /// read right after `await save` (Ask's reply, `jack.recomputeFromCache()`,
    /// the widget snapshot) saw the log without the entry just written.
    /// Re-parses now; the sink then finds nothing changed.
    private func syncEntriesFromRecords() {
        #if DEBUG
        if DemoSeed.isActive { return }
        #endif
        let parsed = Self.parseEntries(from: familySync.records)
        guard parsed != entries else { return }
        entries = parsed
        onEntriesChanged?()
    }

    private func applyLiveActivity(for entry: NativeLogEntry) {
        guard entry.kind == .sleep else { return }
        if entry.sleep?.end != nil {
            LiveActivityManager.shared.endSleepActivities(childID: entry.kidID)
        } else {
            LiveActivityManager.shared.startSleep(childName: displayName(forKidID: entry.kidID), childID: entry.kidID, startedAt: entry.start)
        }
    }

    /// Debounced entry point for refresh triggers that can fire in a burst
    /// — several `FamilySyncStore.records` changes from one `fetchAll()`, or
    /// a `JackStore` recompute landing right after this store's own write
    /// already refreshed. Collapses a burst into one `refreshWidgetSnapshots()`
    /// call ~0.3s later instead of reloading every widget timeline per change.
    func scheduleWidgetSnapshotRefresh() {
        widgetRefreshTask?.cancel()
        widgetRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.refreshWidgetSnapshots()
        }
    }

    /// Feed events for `kidID`, converted to `JackFeedEvent` for the charts,
    /// insights, and next-feed estimate.
    func feedEvents(forKidID kidID: String) -> [JackFeedEvent] {
        entries.feedEvents(forKidID: kidID)
    }

    /// Completed sleep events for `kidID`, converted to `JackSleepEvent` for
    /// the sleep charts and insights.
    func sleepEvents(forKidID kidID: String) -> [JackSleepEvent] {
        entries.sleepEvents(forKidID: kidID)
    }

    /// Diaper events for `kidID`, converted to `JackDiaperEvent` for the
    /// diaper chart and insights.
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
        widgetRefreshTask?.cancel()
        let kids = familyProfile.profile?.kids ?? []
        BrightDoorWidgetStore.writeChildren(kids.map { BrightDoorChildSummary(id: $0.id, name: $0.name) })
        BrightDoorWidgetStore.setDefaultChildID(familyProfile.selectedKidID ?? kids.first?.id)
        guard !kids.isEmpty else { return }
        // Only with a loaded, non-empty kid list: an empty one can just mean
        // the profile hasn't loaded yet, and wiping then would blank every
        // widget. (Delete all my data clears the app group itself.)
        BrightDoorWidgetStore.pruneSnapshots(keeping: Set(kids.map(\.id)))
        let currentEntries = Self.parseEntries(from: familySync.records)
        for kid in kids {
            let kidEntries = currentEntries.filter { $0.kidID == kid.id }
            let activeSleep = kidEntries.activeSleep(forKidID: kid.id)

            let feedsSource = kidEntries.feedEvents(forKidID: kid.id)
            let diapersSource = kidEntries.diaperEvents(forKidID: kid.id)
            let lastFeed = feedsSource.max { $0.start < $1.start }
            let lastDiaper = diapersSource.max { $0.start < $1.start }
            let sleepEvents = kidEntries.sleepEvents(forKidID: kid.id)
            let lastSleepEnd = sleepEvents.max { $0.end < $1.end }?.end
            let todaySleepSeconds = sleepEvents
                .filter { Calendar.current.isDateInToday($0.start) }
                .reduce(0.0) { $0 + $1.durationSeconds }
            let todayFeedCount = feedsSource.filter { Calendar.current.isDateInToday($0.start) }.count
            let todayDiaperCount = diapersSource.filter { Calendar.current.isDateInToday($0.start) }.count
            // Carried forward rather than recomputed here: groceries aren't
            // scoped to a kid, so only `ReminderStore` (via
            // `BrightDoorWidgetStore.writeGroceryRemainingCount`) ever sets
            // these — this rebuild would otherwise wipe them back to nil
            // every time a feed/diaper/sleep is logged.
            let existingSnapshot = BrightDoorWidgetStore.readExact(childID: kid.id)

            let snapshot = BrightDoorWidgetSnapshot(
                childName: displayName(forKidID: kid.id),
                childID: kid.id,
                lastFeedAt: lastFeed?.start,
                lastFeedAmountText: lastFeed.flatMap(Self.feedAmountText),
                lastFeedKindRaw: lastFeed?.kind.rawValue,
                lastFeedBottleAmount: lastFeed?.bottleAmount,
                lastFeedBottleUnitRaw: lastFeed?.bottleUnit?.rawValue,
                lastFeedLeftSeconds: lastFeed?.leftSeconds,
                lastFeedRightSeconds: lastFeed?.rightSeconds,
                lastDiaperAt: lastDiaper?.start,
                lastDiaperKind: lastDiaper?.kind.title,
                sleepStartedAt: activeSleep?.start,
                lastSleepEndAt: lastSleepEnd,
                activeSleepEntryID: activeSleep?.id,
                todayFeedCount: todayFeedCount,
                todayDiaperCount: todayDiaperCount,
                todaySleepSeconds: todaySleepSeconds,
                updatedAt: Date(),
                groceryRemainingCount: existingSnapshot?.groceryRemainingCount,
                groceryUpdatedAt: existingSnapshot?.groceryUpdatedAt
            )
            BrightDoorWidgetStore.write(snapshot, forChildID: kid.id)
        }
        // Every field for every kid may have changed, so every widget kind
        // genuinely needs reloading — unlike a single widget intent, which
        // only touches one kid's one kind (see `BrightDoorWidgetReload`).
        BrightDoorWidgetReload.reloadAll()
        afterSnapshotRefresh?()
    }

    /// Delegates to `BrightDoorFeedText`, shared with `LogFeedIntent`, so
    /// the app and a widget's one-tap feed describe an amount identically.
    private static func feedAmountText(_ feed: JackFeedEvent) -> String? {
        BrightDoorFeedText.amount(
            feedKindRaw: feed.kind.rawValue,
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


#if DEBUG
extension JackNativeLogStore {
    /// Sets `entries` immediately for a screenshot scenario. The `$records`
    /// sink no-ops while `DemoSeed.isActive`, so this isn't overwritten by
    /// the profile record being seeded into `FamilySyncStore`.
    func applyDemoEntries(_ entries: [NativeLogEntry]) {
        self.entries = entries
    }
}
#endif
