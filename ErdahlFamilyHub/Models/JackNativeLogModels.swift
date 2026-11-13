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
        kind: JackDiaperKind
    ) -> NativeLogEntry {
        NativeLogEntry(id: id, kidID: kidID, kind: .diaper, start: start, source: .native, feed: nil, diaper: NativeDiaperFields(kind: kind))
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
        return JackDiaperEvent(id: id, start: start, kind: diaper.kind)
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
