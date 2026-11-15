import Foundation

/// A small, Codable snapshot of Home's glanceable content — the "up next"
/// item, at-a-glance counts, and the baby's next-feed estimate — persisted
/// so the next cold launch can paint instantly while Reminders, Calendar,
/// and Kids tracking refresh for real in the background. Never includes a
/// child's name; `HomeView` supplies that itself from live data.
struct HomeSnapshot: Codable, Equatable {
    struct Event: Codable, Equatable {
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool
    }

    struct Task: Codable, Equatable {
        var title: String
        var isOverdue: Bool
        var dueDescription: String?
    }

    var updatedAt: Date
    var nextEvent: Event?
    var mostUrgentTask: Task?
    var overdueCount: Int
    var dueTodayCount: Int
    var groceryCount: Int
    var babyNextFeedText: String?
    var babyNextNapText: String?
}

@MainActor
enum HomeSnapshotCache {
    private static let key = "homeSnapshotCacheV1"

    static func load() -> HomeSnapshot? {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID) else { return nil }
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HomeSnapshot.self, from: data)
    }

    static func save(_ snapshot: HomeSnapshot) {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID) else { return }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }
}
