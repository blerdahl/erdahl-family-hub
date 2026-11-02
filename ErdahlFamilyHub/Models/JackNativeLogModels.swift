import Foundation

/// Where a logged event came from. Every entry logged in FamWise is
/// `.native`; the `.huckleberry` case exists so a later step (the
/// Huckleberry toggle) can tag copied-in Huckleberry history the same way
/// without a schema change.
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
/// insights, and next-feed estimate as a Huckleberry one.
struct NativeFeedFields: Codable, Equatable, Sendable {
    var feedKind: JackFeedKind
    var bottleAmount: Double?
    var bottleUnit: VolumeUnit?
    var leftSeconds: Double?
    var rightSeconds: Double?
    /// The `SolidFoodEntry.id` this feed is linked to, when `feedKind == .solids`.
    var solidFoodID: String?
}

/// One feed, sleep, or diaper event logged for a kid, stored and synced
/// through `FamilySyncStore` the same way as growth entries and solid
/// foods — one record per entry, keyed by the entry's id. Sleep and diaper
/// logging land in later steps; `feed` is the only populated case today.
struct NativeLogEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var kidID: String
    var kind: NativeLogKind
    var start: Date
    var source: NativeLogSource
    var feed: NativeFeedFields?

    static func feed(
        id: String = UUID().uuidString,
        kidID: String,
        start: Date = Date(),
        fields: NativeFeedFields
    ) -> NativeLogEntry {
        NativeLogEntry(id: id, kidID: kidID, kind: .feed, start: start, source: .native, feed: fields)
    }
}

extension NativeLogEntry {
    /// Converts a `.feed` entry into the same `JackFeedEvent` shape
    /// Huckleberry feeds decode into, so dashboards, insights, and the
    /// next-feed estimate can merge both sources without caring where a
    /// feed came from.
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

extension [NativeLogEntry] {
    /// Feed events for `kidID`, converted for merging with Huckleberry's.
    func feedEvents(forKidID kidID: String) -> [JackFeedEvent] {
        filter { $0.kidID == kidID }.compactMap(\.asJackFeedEvent)
    }
}
