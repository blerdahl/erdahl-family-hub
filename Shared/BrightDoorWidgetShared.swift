import ActivityKit
import Foundation

/// Snapshot of the "<Name> now" card's status, written by the app and read
/// by BrightDoorWidgets through the shared app group container — the
/// widget extension runs in its own process and can't reach
/// `JackNativeLogStore` directly.
struct BrightDoorWidgetSnapshot: Codable, Equatable {
    var childName: String
    var lastFeedAt: Date?
    var lastFeedAmountText: String?
    var lastDiaperAt: Date?
    var lastDiaperKind: String?
    var sleepStartedAt: Date?
    var updatedAt: Date
}

/// Reads and writes the snapshot through the `group.com.erdahl.familyhub`
/// app group container, the only way the app and widget extension (separate
/// processes) can share this data.
enum BrightDoorWidgetStore {
    static let appGroupID = "group.com.erdahl.familyhub"
    private static let snapshotKey = "brightDoorWidgetSnapshot"

    static func write(_ snapshot: BrightDoorWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
    }

    static func read() -> BrightDoorWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return nil }
        guard let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(BrightDoorWidgetSnapshot.self, from: data)
    }
}

/// Shared with the widget extension so the sleep Live Activity the app
/// starts can be rendered (and, from the app side, ended) from either
/// process. Only `.sleep` is started today; `.feed` exists so a future
/// feed timer can reuse the same attributes without a schema change.
struct BrightDoorTimerAttributes: ActivityAttributes {
    enum Kind: String, Codable {
        case sleep
        case feed
    }

    var kind: Kind
    var childName: String

    struct ContentState: Codable, Hashable {
        var startedAt: Date
    }
}
