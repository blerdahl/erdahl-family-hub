import ActivityKit
import Foundation

/// Snapshot of the "<Name> now" card's status, written by the app and read
/// by BrightDoorWidgets through the shared app group container — the
/// widget extension runs in its own process and can't reach
/// `JackNativeLogStore` directly.
struct BrightDoorWidgetSnapshot: Codable, Equatable {
    var childName: String
    var childID: String?
    var lastFeedAt: Date?
    var lastFeedAmountText: String?
    /// Structured form of the last feed, carried alongside `lastFeedAmountText`
    /// so `LogFeedIntent` can repeat "the same thing Ben logged last time"
    /// (amount, unit, kind) with one tap rather than just displaying it.
    var lastFeedKindRaw: String?
    var lastFeedBottleAmount: Double?
    var lastFeedBottleUnitRaw: String?
    var lastFeedLeftSeconds: Double?
    var lastFeedRightSeconds: Double?
    var lastDiaperAt: Date?
    var lastDiaperKind: String?
    var sleepStartedAt: Date?
    /// The `NativeLogEntry.id` of the in-progress sleep, if any. Carried so
    /// `StartStopSleepIntent` can end the *same* record later rather than
    /// create an orphaned one — see `BrightDoorPendingLogStore`.
    var activeSleepEntryID: String?
    var updatedAt: Date
    /// Set by a widget intent right after it logs something, so the widget
    /// can show "Logged 4 oz bottle 6:12 PM" before the app has even seen the
    /// write. `JackNativeLogStore.refreshWidgetSnapshot()` never sets this,
    /// so the confirmation clears itself the next time the app rebuilds the
    /// snapshot from the real, synced data.
    var confirmationText: String?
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
    var childID: String?

    struct ContentState: Codable, Hashable {
        var startedAt: Date
    }
}

/// Deep link the widgets and Live Activity open: brightdoor://kids?child=<id>,
/// and brightdoor://diaper?child=<id> for the accessory Diaper widget, which
/// is too small to show a Wet/Dirty choice itself and instead opens the
/// Kids tab's quick diaper picker directly.
enum BrightDoorDeepLink {
    static let scheme = "brightdoor"

    static func kidsURL(childID: String?) -> URL? {
        url(host: "kids", childID: childID)
    }

    static func diaperPickerURL(childID: String?) -> URL? {
        url(host: "diaper", childID: childID)
    }

    private static func url(host: String, childID: String?) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        if let childID, !childID.isEmpty {
            components.queryItems = [URLQueryItem(name: "child", value: childID)]
        }
        return components.url
    }

    /// Returns nil when the URL is not a BrightDoor Kids link. The inner
    /// optional is the requested child id, if any.
    static func parseKids(_ url: URL) -> String?? {
        parse(url, host: "kids")
    }

    /// Returns nil when the URL is not a BrightDoor diaper-picker link. The
    /// inner optional is the requested child id, if any.
    static func parseDiaperPicker(_ url: URL) -> String?? {
        parse(url, host: "diaper")
    }

    private static func parse(_ url: URL, host: String) -> String?? {
        guard url.scheme?.lowercased() == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host?.lowercased() == host else { return nil }
        let child = components.queryItems?.first(where: { $0.name == "child" })?.value
        return .some(child)
    }
}

/// Formats a feed's amount for display ("4 oz", "10 min", "Solids") from
/// primitive values rather than `NativeFeedFields`, so both
/// `JackNativeLogStore` (app target) and `LogFeedIntent` (widget target,
/// which doesn't compile `JackNativeLogModels.swift`) describe a feed the
/// same way.
enum BrightDoorFeedText {
    static func amount(feedKindRaw: String, bottleAmount: Double?, bottleUnitRaw: String?, leftSeconds: Double?, rightSeconds: Double?) -> String? {
        switch feedKindRaw {
        case "bottle":
            guard let amount = bottleAmount, let unitRaw = bottleUnitRaw else { return nil }
            let label = unitRaw == "oz" ? "oz" : "mL"
            let formatted = amount.rounded() == amount ? String(Int(amount)) : String(format: "%.1f", amount)
            return "\(formatted) \(label)"
        case "breast":
            let seconds = max(leftSeconds ?? 0, rightSeconds ?? 0)
            guard seconds > 0 else { return nil }
            return "\(Int((seconds / 60).rounded())) min"
        case "solids":
            return "Solids"
        default:
            return nil
        }
    }
}

/// Short clock time ("6:12 PM") for a widget intent's confirmation text —
/// shared so `StartStopSleepIntent`, `LogFeedIntent`, and `LogDiaperIntent`
/// format theirs the same way.
enum BrightDoorTimeText {
    static func short(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - Pending widget-logged writes

/// What a widget `AppIntent` logged, queued through the app group container
/// until the app is foregrounded and can turn it into a real
/// `NativeLogEntry` saved (and synced to CloudKit) through
/// `JackNativeLogStore` — see that store's `drainPendingWidgetLogs()`. The
/// widget extension has no CloudKit entitlement of its own and can't reach
/// `FamilySyncStore` directly, so this queue is the only path a widget write
/// has into the family's data.
enum PendingWidgetLogAction: String, Codable {
    case sleepStart
    case sleepEnd
    case feed
    case diaper
}

/// Mirrors `NativeFeedFields` without depending on it, so this file can stay
/// buildable in the widget extension target, which doesn't compile
/// `JackNativeLogModels.swift`.
struct PendingWidgetFeedFields: Codable, Equatable {
    var feedKindRaw: String
    var bottleAmount: Double?
    var bottleUnitRaw: String?
    var leftSeconds: Double?
    var rightSeconds: Double?
}

struct PendingWidgetLogEntry: Codable, Equatable, Identifiable {
    var id: String
    var kidID: String
    var action: PendingWidgetLogAction
    var at: Date
    var feed: PendingWidgetFeedFields?
    /// Raw `JackDiaperKind` rawValue, set when `action == .diaper`.
    var diaperKindRaw: String?
}

/// Queues widget-logged writes in the `group.com.erdahl.familyhub` app group
/// container, the same way `BrightDoorWidgetStore` shares the status
/// snapshot — a plain `AppIntent` run from a widget button executes in the
/// extension process, which can append here but has nothing else able to
/// reach the family's synced data.
enum BrightDoorPendingLogStore {
    private static let key = "brightDoorPendingWidgetLogs"
    /// Defensive cap: the app drains this queue every time it's foregrounded,
    /// so it should never realistically approach this size.
    private static let maxQueueLength = 200

    static func append(_ entry: PendingWidgetLogEntry) {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID) else { return }
        var queue = readQueue(from: defaults)
        queue.append(entry)
        if queue.count > maxQueueLength {
            queue.removeFirst(queue.count - maxQueueLength)
        }
        write(queue, to: defaults)
    }

    /// Returns every queued entry and clears the queue. Called once, from
    /// the app, each time it drains the queue into `JackNativeLogStore`.
    static func drainAll() -> [PendingWidgetLogEntry] {
        guard let defaults = UserDefaults(suiteName: BrightDoorWidgetStore.appGroupID) else { return [] }
        let queue = readQueue(from: defaults)
        guard !queue.isEmpty else { return [] }
        defaults.removeObject(forKey: key)
        return queue
    }

    private static func readQueue(from defaults: UserDefaults) -> [PendingWidgetLogEntry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PendingWidgetLogEntry].self, from: data)) ?? []
    }

    private static func write(_ queue: [PendingWidgetLogEntry], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(queue) else { return }
        defaults.set(data, forKey: key)
    }
}
