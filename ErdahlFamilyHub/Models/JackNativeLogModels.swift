import Foundation

/// Where a logged event came from. Every entry logged in BrightDoor is
/// `.native`. `.huckleberry` is unused going forward but kept so a
/// persisted entry from the removed Huckleberry-import feature still
/// decodes instead of crashing.
enum NativeLogSource: String, Codable, Equatable, Sendable {
    case native
    case huckleberry
}

enum NativeLogKind: String, Codable, Equatable, Sendable {
    case feed
    case sleep
    case diaper
}

/// Feed-specific fields for a `NativeLogEntry` of kind `.feed`. Mirrors
/// `JackFeedEvent`'s shape so a native feed converts into the same charts,
/// insights, and next-feed estimate.
struct NativeFeedFields: Codable, Equatable, Sendable {
    var feedKind: JackFeedKind
    var bottleAmount: Double?
    var bottleUnit: VolumeUnit?
    var leftSeconds: Double?
    var rightSeconds: Double?
    /// The `SolidFoodEntry.id` this feed is linked to, when `feedKind == .solids`.
    var solidFoodID: String?
}

/// Typed-in left/right minutes for a breast feed, the alternative to running
/// `NursingTimerCard`'s live timer — shared by `NewBreastFeedCard` (a new
/// feed) and `FeedLogEditorSheet`'s `existingEntryBreastSection` (editing an
/// already-saved one) so both build `NativeFeedFields` the same way. Whole
/// minutes only — matches the stepper UI, and a typed fractional value (e.g.
/// "8.5") is rejected to 0 by `minutes(fromText:)` rather than rounded, so a
/// half-typed field never silently saves a number the parent didn't enter.
struct BreastManualEntry: Equatable, Sendable {
    var leftMinutes: Int
    var rightMinutes: Int
    var start: Date

    init(leftMinutes: Int = 0, rightMinutes: Int = 0, start: Date = Date()) {
        self.leftMinutes = leftMinutes
        self.rightMinutes = rightMinutes
        self.start = start
    }

    /// `nil`, not `0`, when a side wasn't fed on — mirrors
    /// `NursingTimerStore.stopAndSave`'s "only banked time counts" rule.
    var leftSeconds: Double? { leftMinutes > 0 ? Double(leftMinutes * 60) : nil }
    var rightSeconds: Double? { rightMinutes > 0 ? Double(rightMinutes * 60) : nil }

    /// Whether there's enough here to log — at least one side greater than zero.
    var isSavable: Bool { leftMinutes > 0 || rightMinutes > 0 }

    /// `NativeFeedFields` for this entry, or `nil` when `isSavable` is false
    /// — the Save/Log button's disabled condition.
    var fields: NativeFeedFields? {
        guard isSavable else { return nil }
        var fields = NativeFeedFields(feedKind: .breast)
        fields.leftSeconds = leftSeconds
        fields.rightSeconds = rightSeconds
        return fields
    }

    /// Parses a typed minutes field: whole minutes only, clamped to zero or
    /// above. An empty, fractional, or otherwise invalid string (e.g. "",
    /// "8.5", "-1") parses to 0, the same as "nothing typed yet."
    static func minutes(fromText text: String) -> Int {
        max(0, Int(text) ?? 0)
    }
}

/// Sleep-specific fields for a `NativeLogEntry` of kind `.sleep`. Mirrors
/// `JackSleepEvent`'s shape so a native sleep converts into the same sleep
/// charts and insights.
struct NativeSleepFields: Codable, Equatable, Sendable {
    /// Nil while the sleep is still running (started but not yet stopped);
    /// set once stopped or for a manual entry. Running sleeps are excluded
    /// from the merged charts/insights until they have an end.
    var end: Date?
}

/// Diaper-specific fields for a `NativeLogEntry` of kind `.diaper`. Mirrors
/// `JackDiaperEvent`'s shape so a native diaper converts into the same
/// diaper chart and insights.
struct NativeDiaperFields: Codable, Equatable, Sendable {
    var kind: JackDiaperKind
    /// Optional Huckleberry-style details — all nil for a one-tap quick log.
    /// Every field defaults to nil so an entry encoded before these existed
    /// (missing keys) still decodes.
    var stoolColor: DiaperStoolColor? = nil
    var consistency: DiaperStoolConsistency? = nil
    var wetAmount: DiaperAmount? = nil
    var dirtyAmount: DiaperAmount? = nil
    var hasRash: Bool? = nil
    var note: String? = nil

    /// Same rule as `JackDiaperEvent.hasAnyDetails` — used by the editor to
    /// decide whether "Add details" should start expanded.
    var hasAnyDetails: Bool {
        stoolColor != nil || consistency != nil || wetAmount != nil || dirtyAmount != nil || hasRash != nil || !(note ?? "").isEmpty
    }
}

/// One feed, sleep, or diaper event logged for a kid, stored and synced
/// through `FamilySyncStore` the same way as growth entries and solid
/// foods — one record per entry, keyed by the entry's id.
struct NativeLogEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var kidID: String
    var kind: NativeLogKind
    var start: Date
    var source: NativeLogSource
    var feed: NativeFeedFields?
    var sleep: NativeSleepFields? = nil
    var diaper: NativeDiaperFields? = nil
    /// The adult on duty (`OnDutyShiftStore`) when this was logged, filled
    /// in by `JackNativeLogStore.persist` so every caller gets the same
    /// default without having to know about shifts itself. Optional only so
    /// an entry logged before this field existed decodes; nil also just
    /// means no shift was active, so there's no attribution to show.
    var loggedBy: String? = nil

    static func feed(
        id: String = UUID().uuidString,
        kidID: String,
        start: Date = Date(),
        fields: NativeFeedFields
    ) -> NativeLogEntry {
        NativeLogEntry(id: id, kidID: kidID, kind: .feed, start: start, source: .native, feed: fields)
    }

    static func sleep(
        id: String = UUID().uuidString,
        kidID: String,
        start: Date = Date(),
        end: Date? = nil
    ) -> NativeLogEntry {
        NativeLogEntry(id: id, kidID: kidID, kind: .sleep, start: start, source: .native, feed: nil, sleep: NativeSleepFields(end: end))
    }

    static func diaper(
        id: String = UUID().uuidString,
        kidID: String,
        start: Date = Date(),
        kind: JackDiaperKind,
        stoolColor: DiaperStoolColor? = nil,
        consistency: DiaperStoolConsistency? = nil,
        wetAmount: DiaperAmount? = nil,
        dirtyAmount: DiaperAmount? = nil,
        hasRash: Bool? = nil,
        note: String? = nil
    ) -> NativeLogEntry {
        let fields = NativeDiaperFields(
            kind: kind,
            stoolColor: stoolColor,
            consistency: consistency,
            wetAmount: wetAmount,
            dirtyAmount: dirtyAmount,
            hasRash: hasRash,
            note: note
        )
        return NativeLogEntry(id: id, kidID: kidID, kind: .diaper, start: start, source: .native, feed: nil, diaper: fields)
    }
}

extension NativeLogEntry {
    /// Converts a `.feed` entry into a `JackFeedEvent`, the shape
    /// dashboards, insights, and the next-feed estimate all read.
    var asJackFeedEvent: JackFeedEvent? {
        guard kind == .feed, let feed else { return nil }
        return JackFeedEvent(
            id: id,
            start: start,
            kind: feed.feedKind,
            bottleAmount: feed.bottleAmount,
            bottleUnit: feed.bottleUnit,
            bottleType: nil,
            leftSeconds: feed.leftSeconds,
            rightSeconds: feed.rightSeconds
        )
    }
}

extension NativeLogEntry {
    /// Converts a `.sleep` entry into a `JackSleepEvent`, once it has an
    /// end — a still-running sleep has nothing to merge yet.
    var asJackSleepEvent: JackSleepEvent? {
        guard kind == .sleep, let end = sleep?.end else { return nil }
        return JackSleepEvent(id: id, start: start, end: end)
    }
}

extension NativeLogEntry {
    /// Converts a `.diaper` entry into a `JackDiaperEvent`, the shape
    /// dashboards and insights read.
    var asJackDiaperEvent: JackDiaperEvent? {
        guard kind == .diaper, let diaper else { return nil }
        return JackDiaperEvent(
            id: id,
            start: start,
            kind: diaper.kind,
            stoolColor: diaper.stoolColor,
            consistency: diaper.consistency,
            wetAmount: diaper.wetAmount,
            dirtyAmount: diaper.dirtyAmount,
            hasRash: diaper.hasRash,
            note: diaper.note
        )
    }
}

extension [NativeLogEntry] {
    /// `kidID`'s entries with cross-device duplicates collapsed — see
    /// `JackEventMerge.dedupedAcrossDevices`. Every accessor below reads
    /// through this, so a feed/diaper/sleep both parents logged by hand on
    /// their own phones within the same couple of minutes shows once
    /// everywhere merged native events are displayed, without ever
    /// deleting either underlying record.
    private func dedupedEntries(forKidID kidID: String) -> [NativeLogEntry] {
        JackEventMerge.dedupedAcrossDevices(filter { $0.kidID == kidID })
    }

    /// Feed events for `kidID`, converted to `JackFeedEvent`.
    func feedEvents(forKidID kidID: String) -> [JackFeedEvent] {
        dedupedEntries(forKidID: kidID).compactMap(\.asJackFeedEvent)
    }

    /// Completed sleep events for `kidID`, converted to `JackSleepEvent`.
    func sleepEvents(forKidID kidID: String) -> [JackSleepEvent] {
        dedupedEntries(forKidID: kidID).compactMap(\.asJackSleepEvent)
    }

    /// Diaper events for `kidID`, converted to `JackDiaperEvent`.
    func diaperEvents(forKidID kidID: String) -> [JackDiaperEvent] {
        dedupedEntries(forKidID: kidID).compactMap(\.asJackDiaperEvent)
    }

    /// The most recent sleep for `kidID` that hasn't been stopped yet, if any.
    func activeSleep(forKidID kidID: String) -> NativeLogEntry? {
        dedupedEntries(forKidID: kidID).last { $0.kind == .sleep && $0.sleep?.end == nil }
    }
}

extension NativeLogEntry {
    /// True when `entry` would open a second sleep for a child who already
    /// has one running (or whose start is still being saved). Re-saving the
    /// running sleep itself (same id) is never a duplicate.
    static func isDuplicateSleepStart(_ entry: NativeLogEntry, existing: [NativeLogEntry], inFlightKidIDs: Set<String>) -> Bool {
        guard entry.kind == .sleep, entry.sleep?.end == nil else { return false }
        if let running = existing.activeSleep(forKidID: entry.kidID) {
            return running.id != entry.id
        }
        return inFlightKidIDs.contains(entry.kidID)
    }
}
