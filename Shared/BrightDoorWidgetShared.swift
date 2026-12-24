import ActivityKit
import Foundation
import WidgetKit

/// Snapshot of the "<Name> now" card's status, written by the app and read
/// by BrightDoorWidgets through the shared app group container — the
/// widget extension runs in its own process and can't reach
/// `JackNativeLogStore` directly.
struct BrightDoorWidgetSnapshot: Codable, Equatable {
    var childName: String
    var childID: String? = nil
    var lastFeedAt: Date? = nil
    var lastFeedAmountText: String? = nil
    /// Structured form of the last feed, carried alongside `lastFeedAmountText`
    /// so `LogFeedIntent` can repeat "the same thing someone logged last time"
    /// (amount, unit, kind) with one tap rather than just displaying it.
    var lastFeedKindRaw: String? = nil
    var lastFeedBottleAmount: Double? = nil
    var lastFeedBottleUnitRaw: String? = nil
    var lastFeedLeftSeconds: Double? = nil
    var lastFeedRightSeconds: Double? = nil
    var lastDiaperAt: Date? = nil
    var lastDiaperKind: String? = nil
    var sleepStartedAt: Date? = nil
    /// When the most recent *completed* sleep ended — nil while nothing has
    /// ever been logged. Lets the denser `.systemMedium` status layout show
    /// "Awake since 2:14 PM" when nothing is currently running, the same way
    /// `sleepStartedAt` lets it show "Asleep since …" while one is.
    var lastSleepEndAt: Date? = nil
    /// The `NativeLogEntry.id` of the in-progress sleep, if any. Carried so
    /// `StartStopSleepIntent` can end the *same* record later rather than
    /// create an orphaned one — see `BrightDoorPendingLogStore`.
    var activeSleepEntryID: String? = nil
    /// Feeds and completed sleep starting since local midnight, as of
    /// `updatedAt` — carried for the "How's the baby doing" Siri intent,
    /// which (like every other read-only intent) only ever reads this
    /// snapshot rather than touching `JackNativeLogStore`/CloudKit directly.
    var todayFeedCount: Int = 0
    var todayDiaperCount: Int = 0
    var todaySleepSeconds: Double = 0
    var updatedAt: Date
    /// Set by a widget intent right after it logs something, so the widget
    /// can show "Logged 4 oz bottle 6:12 PM" before the app has even seen the
    /// write. `JackNativeLogStore.refreshWidgetSnapshots()` never sets this,
    /// so the confirmation clears itself the next time the app rebuilds the
    /// snapshot from the real, synced data.
    var confirmationText: String? = nil
    /// Completed `ReminderStore.incompleteGroceryCount` is written here on
    /// every grocery refresh/mutate, duplicated onto every kid's snapshot
    /// since it isn't scoped to a particular kid — the Groceries widget
    /// just reads whichever snapshot `BrightDoorWidgetStore.read(childID:)`
    /// resolves, the same fallback every other widget kind already uses.
    /// Optional (decodes via `decodeIfPresent` like every other optional
    /// field here) so a snapshot written before this field existed still
    /// decodes; `nil` means "not known yet", not "zero".
    var groceryRemainingCount: Int? = nil
    var groceryUpdatedAt: Date? = nil
}

extension BrightDoorWidgetSnapshot {
    /// Custom decode (declared in an extension so the synthesized
    /// memberwise initializer other call sites rely on stays intact) for
    /// just one reason: `todayDiaperCount` is non-optional with a default
    /// value, but Swift's synthesized `Decodable` ignores that default and
    /// requires the key to be present. A snapshot written by build 8701 (or
    /// earlier), before this field existed, has no such key — decoding it
    /// would otherwise throw and the whole app-group snapshot dictionary
    /// would fail to decode. Falls back to `0`, same as the property's
    /// declared default, instead of losing every other field on that
    /// snapshot.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        childName = try container.decode(String.self, forKey: .childName)
        childID = try container.decodeIfPresent(String.self, forKey: .childID)
        lastFeedAt = try container.decodeIfPresent(Date.self, forKey: .lastFeedAt)
        lastFeedAmountText = try container.decodeIfPresent(String.self, forKey: .lastFeedAmountText)
        lastFeedKindRaw = try container.decodeIfPresent(String.self, forKey: .lastFeedKindRaw)
        lastFeedBottleAmount = try container.decodeIfPresent(Double.self, forKey: .lastFeedBottleAmount)
        lastFeedBottleUnitRaw = try container.decodeIfPresent(String.self, forKey: .lastFeedBottleUnitRaw)
        lastFeedLeftSeconds = try container.decodeIfPresent(Double.self, forKey: .lastFeedLeftSeconds)
        lastFeedRightSeconds = try container.decodeIfPresent(Double.self, forKey: .lastFeedRightSeconds)
        lastDiaperAt = try container.decodeIfPresent(Date.self, forKey: .lastDiaperAt)
        lastDiaperKind = try container.decodeIfPresent(String.self, forKey: .lastDiaperKind)
        sleepStartedAt = try container.decodeIfPresent(Date.self, forKey: .sleepStartedAt)
        lastSleepEndAt = try container.decodeIfPresent(Date.self, forKey: .lastSleepEndAt)
        activeSleepEntryID = try container.decodeIfPresent(String.self, forKey: .activeSleepEntryID)
        todayFeedCount = try container.decodeIfPresent(Int.self, forKey: .todayFeedCount) ?? 0
        todayDiaperCount = try container.decodeIfPresent(Int.self, forKey: .todayDiaperCount) ?? 0
        todaySleepSeconds = try container.decodeIfPresent(Double.self, forKey: .todaySleepSeconds) ?? 0
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        confirmationText = try container.decodeIfPresent(String.self, forKey: .confirmationText)
        groceryRemainingCount = try container.decodeIfPresent(Int.self, forKey: .groceryRemainingCount)
        groceryUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .groceryUpdatedAt)
    }
}

/// A family kid, just enough to populate a widget's child-configuration
/// picker and label a snapshot — see `ChildEntity` (`BrightDoorChildEntity.swift`).
struct BrightDoorChildSummary: Codable, Equatable, Identifiable {
    var id: String
    var name: String
}

/// Reads and writes per-child snapshots, the family's kid roster, and which
/// kid is "selected" in the app right now, all through the
/// `group.com.erdahl.familyhub` app group container — the only way the app
/// and widget extension (separate processes) can share this data.
///
/// Snapshots are keyed by kid id so each kid's widgets (configured via
/// `ChildEntity`/`SelectChildIntent`) show and log that kid's own data
/// independently of whichever kid is selected in the app. A widget left
/// unconfigured, or an intent run from Siri with no child specified, falls
/// back to `defaultChildID()` — the app keeps this in sync with
/// `FamilyProfileStore.selectedKidID` — and finally to whichever kid's
/// snapshot happens to exist, so a single-kid family never has to configure
/// anything.
enum BrightDoorWidgetStore {
    static let appGroupID = "group.com.erdahl.familyhub"
    /// Overridable so tests can use an isolated suite without touching the
    /// real app group. Production always uses `appGroupID`.
    static var defaultsSuiteName = appGroupID
    private static let snapshotsKey = "brightDoorWidgetSnapshots"
    private static let snapshotKeyPrefix = "brightDoorWidgetSnapshot."
    private static let groceryCountKey = "brightDoorGroceryRemainingCount"
    private static let groceryUpdatedAtKey = "brightDoorGroceryUpdatedAt"
    private static let childrenKey = "brightDoorFamilyChildren"
    private static let defaultChildIDKey = "brightDoorDefaultChildID"

    private static func defaults() -> UserDefaults? {
        UserDefaults(suiteName: defaultsSuiteName)
    }

    /// Writes only this child's key, so a concurrent write for a different
    /// kid (or a grocery-count stamp) can no longer clobber it by replacing
    /// the whole snapshot dictionary.
    static func write(_ snapshot: BrightDoorWidgetSnapshot, forChildID childID: String) {
        guard let defaults = defaults() else { return }
        migrateLegacyIfNeeded(in: defaults)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKeyPrefix + childID)
    }

    /// `childID` nil means "whichever widget/intent didn't get configured
    /// with a specific child" — falls back to the app's selected kid, then
    /// to any snapshot at all.
    static func read(childID: String?) -> BrightDoorWidgetSnapshot? {
        guard let defaults = defaults() else { return nil }
        let all = readAll(from: defaults)
        if let childID, let match = all[childID] { return match }
        if let defaultChildID = defaultChildID(), let match = all[defaultChildID] { return match }
        return all.values.first
    }

    /// That child's snapshot only. Unlike `read(childID:)`, this does not
    /// fall back to another kid — Siri asking about one child must not
    /// answer with another's last feed.
    static func readExact(childID: String) -> BrightDoorWidgetSnapshot? {
        guard let defaults = defaults() else { return nil }
        return readAll(from: defaults)[childID]
    }

    /// Drops snapshots for kids no longer in the family, so a widget
    /// configured for a removed child (or the "any child" fallback) stops
    /// showing that child's name and last logs.
    static func pruneSnapshots(keeping childIDs: Set<String>) {
        guard let defaults = defaults() else { return }
        migrateLegacyIfNeeded(in: defaults)
        let all = readAll(from: defaults)
        for id in all.keys where !childIDs.contains(id) {
            defaults.removeObject(forKey: snapshotKeyPrefix + id)
        }
    }

    static func writeChildren(_ children: [BrightDoorChildSummary]) {
        guard let defaults = defaults() else { return }
        guard let data = try? JSONEncoder().encode(children) else { return }
        defaults.set(data, forKey: childrenKey)
    }

    static func readChildren() -> [BrightDoorChildSummary] {
        guard let defaults = defaults() else { return [] }
        guard let data = defaults.data(forKey: childrenKey) else { return [] }
        return (try? JSONDecoder().decode([BrightDoorChildSummary].self, from: data)) ?? []
    }

    static func setDefaultChildID(_ childID: String?) {
        guard let defaults = defaults() else { return }
        if let childID {
            defaults.set(childID, forKey: defaultChildIDKey)
        } else {
            defaults.removeObject(forKey: defaultChildIDKey)
        }
    }

    static func defaultChildID() -> String? {
        defaults()?.string(forKey: defaultChildIDKey)
    }

    /// Stores the household grocery count in its own key rather than
    /// rewriting every child's snapshot dictionary (which raced with
    /// `write(_:forChildID:)` and could drop a just-logged feed).
    static func writeGroceryRemainingCount(_ count: Int) {
        guard let defaults = defaults() else { return }
        migrateLegacyIfNeeded(in: defaults)
        if defaults.object(forKey: groceryCountKey) as? Int == count { return }
        if defaults.object(forKey: groceryCountKey) == nil {
            let all = readAll(from: defaults)
            if !all.isEmpty, !needsGroceryRemainingCountUpdate(all, count: count) {
                defaults.set(count, forKey: groceryCountKey)
                return
            }
        }
        defaults.set(count, forKey: groceryCountKey)
        defaults.set(Date().timeIntervalSince1970, forKey: groceryUpdatedAtKey)
        BrightDoorWidgetReload.reload([.groceries])
    }

    /// Whether any snapshot still disagrees with `count` — pulled out of
    /// `writeGroceryRemainingCount` so it's unit-testable on its own.
    /// Checks every snapshot rather than an arbitrary one (the previous
    /// `values.first` read a non-representative element): a newly-added
    /// kid's snapshot still carrying `nil` here could otherwise be skipped
    /// forever whenever some other kid's snapshot already happened to match
    /// `count`.
    static func needsGroceryRemainingCountUpdate(_ snapshots: [String: BrightDoorWidgetSnapshot], count: Int) -> Bool {
        !snapshots.isEmpty && snapshots.values.contains { $0.groceryRemainingCount != count }
    }

    /// The household grocery count, independent of any one kid — `nil`
    /// means no snapshot has ever carried one yet (fresh install, or a
    /// device that hasn't foregrounded the app since this field shipped).
    static func readGroceryRemainingCount() -> Int? {
        guard let defaults = defaults() else { return nil }
        migrateLegacyIfNeeded(in: defaults)
        if defaults.object(forKey: groceryCountKey) != nil {
            return defaults.object(forKey: groceryCountKey) as? Int
        }
        return read(childID: nil)?.groceryRemainingCount
    }

    private static func readAll(from defaults: UserDefaults) -> [String: BrightDoorWidgetSnapshot] {
        migrateLegacyIfNeeded(in: defaults)
        var all: [String: BrightDoorWidgetSnapshot] = [:]
        for (key, value) in defaults.dictionaryRepresentation() {
            guard key.hasPrefix(snapshotKeyPrefix), let data = value as? Data,
                  let snapshot = try? JSONDecoder().decode(BrightDoorWidgetSnapshot.self, from: data) else { continue }
            let id = String(key.dropFirst(snapshotKeyPrefix.count))
            all[id] = snapshot
        }
        overlayGrocery(onto: &all, from: defaults)
        return all
    }

    private static func overlayGrocery(onto snapshots: inout [String: BrightDoorWidgetSnapshot], from defaults: UserDefaults) {
        guard let count = defaults.object(forKey: groceryCountKey) as? Int else { return }
        let updatedAt = (defaults.object(forKey: groceryUpdatedAtKey) as? TimeInterval)
            .map { Date(timeIntervalSince1970: $0) }
        for key in snapshots.keys {
            guard var snapshot = snapshots[key] else { continue }
            snapshot.groceryRemainingCount = count
            snapshot.groceryUpdatedAt = updatedAt ?? snapshot.groceryUpdatedAt
            snapshots[key] = snapshot
        }
    }

    /// Moves the legacy single-dictionary key into per-child keys and a
    /// dedicated grocery key, then drops the dictionary so later writes
    /// cannot clobber the new layout.
    private static func migrateLegacyIfNeeded(in defaults: UserDefaults) {
        guard let data = defaults.data(forKey: snapshotsKey),
              let legacy = try? JSONDecoder().decode([String: BrightDoorWidgetSnapshot].self, from: data) else {
            return
        }
        for (id, snapshot) in legacy {
            if defaults.data(forKey: snapshotKeyPrefix + id) == nil,
               let encoded = try? JSONEncoder().encode(snapshot) {
                defaults.set(encoded, forKey: snapshotKeyPrefix + id)
            }
        }
        if defaults.object(forKey: groceryCountKey) == nil {
            if let grocery = legacy.values.compactMap(\.groceryRemainingCount).first {
                defaults.set(grocery, forKey: groceryCountKey)
                if let at = legacy.values.compactMap(\.groceryUpdatedAt).first {
                    defaults.set(at.timeIntervalSince1970, forKey: groceryUpdatedAtKey)
                }
            }
        }
        defaults.removeObject(forKey: snapshotsKey)
    }
}

enum BrightDoorWidgetKind: String, CaseIterable {
    case status = "BrightDoorStatusWidget"
    case sleep = "BrightDoorSleepWidget"
    case feed = "BrightDoorFeedWidget"
    case diaper = "BrightDoorDiaperWidget"
    case quickLog = "BrightDoorQuickLogWidget"
    case groceries = "BrightDoorGroceryWidget"
    case today = "BrightDoorTodayWidget"
}

/// Centralizes every `WidgetCenter` reload call so a widget `AppIntent`
/// only pays for the Lock Screen/Home Screen timelines its own tap actually
/// changed, rather than every BrightDoor widget kind, which is otherwise
/// easy to over-reload one call site at a time and burn through the
/// system's daily reload budget faster than necessary.
enum BrightDoorWidgetReload {
    /// Reloads just the given kinds — e.g. logging a feed only needs to
    /// refresh the Status, Feed, and Quick Log widgets, never Sleep or Diaper.
    static func reload(_ kinds: [BrightDoorWidgetKind]) {
        for kind in kinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
        }
    }

    /// Every snapshot field for every kid changed (or might have) — used by
    /// `JackNativeLogStore.refreshWidgetSnapshots()`, the one place that
    /// genuinely can't narrow down which kind needs it.
    static func reloadAll() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Lock Screen refresh cadence shared by every `AppIntentTimelineProvider`
/// in `BrightDoorWidgets`: a run of entries 15 minutes apart for the next
/// few hours, rather than one entry far in the future. The displayed "time
/// since" text already ticks on its own (`Text(_:style:)` with `.relative`
/// or `.timer`), so this isn't needed for that — it exists so WidgetKit
/// re-polls `BrightDoorWidgetStore`'s app-group snapshot periodically on its
/// own, catching a change that arrived without an explicit `WidgetCenter`
/// reload (e.g. a partner's CloudKit sync landing while this device has no
/// silent-push capability to be told about it immediately).
enum BrightDoorTimelineSchedule {
    private static let stepMinutes = 15
    private static let stepCount = 16

    /// `stepCount + 1` dates, `now` through `now + stepCount * stepMinutes`.
    static func entryDates(from now: Date = .now) -> [Date] {
        (0...stepCount).map { now.addingTimeInterval(TimeInterval($0 * stepMinutes * 60)) }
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

    /// Not kid-scoped, unlike `kidsURL`/`diaperPickerURL` — groceries are
    /// shared across the whole family rather than any one kid.
    static func groceriesURL() -> URL? {
        url(host: "groceries", childID: nil)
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

    /// `true` when `url` is a BrightDoor groceries link — unlike the other
    /// `parse*` helpers there's no child id to return, just whether it matched.
    static func parseGroceries(_ url: URL) -> Bool {
        parse(url, host: "groceries") != nil
    }

    static func importRecipeURL(urlString: String?) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "import-recipe"
        if let urlString, !urlString.isEmpty {
            components.queryItems = [URLQueryItem(name: "url", value: urlString)]
        }
        return components.url
    }

    /// Returns nil when `url` is not a `brightdoor://import-recipe` deep link.
    /// The inner optional is the `url` query parameter, if provided.
    static func parseImportRecipe(_ url: URL) -> String?? {
        guard url.scheme?.lowercased() == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host?.lowercased() == "import-recipe" else { return nil }
        let shared = components.queryItems?.first(where: { $0.name == "url" })?.value
        return .some(shared)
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
/// `JackNativeLogStore` (app target) and `LogFeedIntent` (shared by the
/// app and the widget, which doesn't compile `JackNativeLogModels.swift`)
/// describe a feed the same way.
enum BrightDoorFeedText {
    static func amount(feedKindRaw: String, bottleAmount: Double?, bottleUnitRaw: String?, leftSeconds: Double?, rightSeconds: Double?) -> String? {
        switch feedKindRaw {
        case "bottle":
            guard let amount = bottleAmount, let unitRaw = bottleUnitRaw,
                  amount.isFinite, abs(amount) < 1_000_000 else { return nil }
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
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    static func short(_ date: Date) -> String {
        formatter.string(from: date)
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
    /// Legacy single-array key, still read once and split into per-entry
    /// keys so a log queued by an older build isn't dropped.
    private static let legacyKey = "brightDoorPendingWidgetLogs"
    /// One UserDefaults key per queued log. Append and drain then only
    /// touch their own keys, so a widget log at the exact moment the app
    /// drains the queue is no longer overwritten and lost.
    private static let keyPrefix = "brightDoorPendingWidgetLog."
    /// Defensive cap: the app drains this queue every time it's foregrounded,
    /// so it should never realistically approach this size.
    private static let maxQueueLength = 200

    /// Tests replace this with a throwaway suite so they don't touch the
    /// real app group.
    static var defaultsSuiteName = BrightDoorWidgetStore.appGroupID

    static func append(_ entry: PendingWidgetLogEntry) {
        guard let defaults = UserDefaults(suiteName: defaultsSuiteName) else { return }
        migrateLegacyArray(in: defaults)
        writeEntry(entry, to: defaults)
        capQueueIfNeeded(in: defaults)
    }

    /// Returns every queued entry and clears the keys that were read.
    /// Entries appended after the read are left in place.
    static func drainAll() -> [PendingWidgetLogEntry] {
        guard let defaults = UserDefaults(suiteName: defaultsSuiteName) else { return [] }
        migrateLegacyArray(in: defaults)
        let queue = allEntries(in: defaults)
        guard !queue.isEmpty else { return [] }
        let drainedIDs = Set(queue.map(\.id))
        removeEntries(drainedIDs, from: defaults)
        return queue
    }

    /// Kids whose most recent queued sleep action is a start the app
    /// hasn't drained yet. Read-only: leaves the queue as it is.
    static func pendingSleepKidIDs() -> Set<String> {
        guard let defaults = UserDefaults(suiteName: defaultsSuiteName) else { return [] }
        migrateLegacyArray(in: defaults)
        var latest: [String: PendingWidgetLogEntry] = [:]
        for entry in allEntries(in: defaults) where entry.action == .sleepStart || entry.action == .sleepEnd {
            if let current = latest[entry.kidID], current.at > entry.at { continue }
            latest[entry.kidID] = entry
        }
        return Set(latest.values.filter { $0.action == .sleepStart }.map { $0.kidID })
    }

    private static func migrateLegacyArray(in defaults: UserDefaults) {
        guard let data = defaults.data(forKey: legacyKey) else { return }
        defaults.removeObject(forKey: legacyKey)
        let legacy = (try? JSONDecoder().decode([PendingWidgetLogEntry].self, from: data)) ?? []
        for entry in legacy {
            writeEntry(entry, to: defaults)
        }
    }

    private static func writeEntry(_ entry: PendingWidgetLogEntry, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(entry) else { return }
        defaults.set(data, forKey: keyPrefix + entry.id)
    }

    private static func allEntries(in defaults: UserDefaults) -> [PendingWidgetLogEntry] {
        var entries: [PendingWidgetLogEntry] = []
        for (key, value) in defaults.dictionaryRepresentation() {
            guard key.hasPrefix(keyPrefix), let data = value as? Data,
                  let entry = try? JSONDecoder().decode(PendingWidgetLogEntry.self, from: data) else { continue }
            entries.append(entry)
        }
        return entries.sorted { $0.at < $1.at }
    }

    private static func removeEntries(_ ids: Set<String>, from defaults: UserDefaults) {
        for id in ids {
            defaults.removeObject(forKey: keyPrefix + id)
        }
    }

    private static func capQueueIfNeeded(in defaults: UserDefaults) {
        let queue = allEntries(in: defaults)
        guard queue.count > maxQueueLength else { return }
        let overflow = queue.prefix(queue.count - maxQueueLength)
        removeEntries(Set(overflow.map(\.id)), from: defaults)
    }

    #if DEBUG
    /// Read the queue without clearing it, so a test can append in the
    /// window between "the app already read these ids" and "it removes them".
    static func peekAllForTesting() -> [PendingWidgetLogEntry] {
        guard let defaults = UserDefaults(suiteName: defaultsSuiteName) else { return [] }
        migrateLegacyArray(in: defaults)
        return allEntries(in: defaults)
    }

    static func removeForTesting(_ ids: Set<String>) {
        guard let defaults = UserDefaults(suiteName: defaultsSuiteName) else { return }
        removeEntries(ids, from: defaults)
    }
    #endif
}
