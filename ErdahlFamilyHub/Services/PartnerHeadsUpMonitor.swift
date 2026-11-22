import Combine
import Foundation
import UserNotifications

/// Watches synced data for things the other household member did — new
/// baby logs arriving through `FamilySyncStore`, and to-dos/groceries
/// checked off on another phone — and posts one gentle, throttled local
/// notification (Settings > Notifications > Engagement "Partner
/// heads-ups"). Anything this device saved or checked off itself is
/// skipped; the first look after install only seeds the snapshot. Pure
/// rules live in `PartnerHeadsUp`.
@MainActor
final class PartnerHeadsUpMonitor {
    static let shared = PartnerHeadsUpMonitor()

    private enum Key {
        static let seenLogKeys = "partnerHeadsUp.recentLogKeys"
        static let completedIDs = "partnerHeadsUp.completedIDs"
        static let lastFired = "partnerHeadsUp.lastFired"
        static let pending = "partnerHeadsUp.pending"
        static let pendingFireDate = "partnerHeadsUp.pendingFireDate"
    }

    /// A burst bigger than this is a resync or first big download, not one
    /// person's activity — seed silently instead of notifying.
    private static let resyncThreshold = 10
    private static let logKeyPrefix = "nativelog:"

    private let defaults = UserDefaults.standard
    private var cancellable: AnyCancellable?
    private weak var settings: HubSettings?
    private weak var familyProfile: FamilyProfileStore?
    private var localLogKeys: Set<String> = []
    private var localCompletionIDs: Set<String> = []
    private var pending: [PartnerActivity] = []
    private var pendingFireDate: Date?

    private init() {
        // Restore anything held for the morning so a relaunch overnight
        // doesn't drop it from the batched heads-up.
        if let data = defaults.data(forKey: Key.pending),
           let saved = try? JSONDecoder().decode([PartnerActivity].self, from: data) {
            pending = saved
        }
        pendingFireDate = defaults.object(forKey: Key.pendingFireDate) as? Date
    }

    private func persistPending() {
        if pending.isEmpty {
            defaults.removeObject(forKey: Key.pending)
        } else if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: Key.pending)
        }
        if let pendingFireDate {
            defaults.set(pendingFireDate, forKey: Key.pendingFireDate)
        } else {
            defaults.removeObject(forKey: Key.pendingFireDate)
        }
    }

    func start(familySync: FamilySyncStore, settings: HubSettings, familyProfile: FamilyProfileStore) {
        self.settings = settings
        self.familyProfile = familyProfile
        guard cancellable == nil else { return }
        recordsChanged(familySync.records)
        cancellable = familySync.$records
            .receive(on: DispatchQueue.main)
            .sink { [weak self] records in
                self?.recordsChanged(records)
            }
    }

    /// Called by `FamilySyncStore.save` before the record lands locally, so
    /// this device's own logs never read as the partner's.
    func noteLocalSave(key: String) {
        guard key.hasPrefix(Self.logKeyPrefix) else { return }
        localLogKeys.insert(key)
    }

    /// Called by `ReminderStore.setCompleted` for this device's own taps.
    func noteLocalCompletion(id: String) {
        localCompletionIDs.insert(id)
    }

    // MARK: - Baby logs

    private func recordsChanged(_ records: [String: FamilyExtraRecord]) {
        let now = Date()
        var recent: [String: Date] = [:]
        for (key, record) in records where key.hasPrefix(Self.logKeyPrefix) {
            if now.timeIntervalSince(record.updatedAt) <= PartnerHeadsUp.maximumAge {
                recent[key] = record.updatedAt
            }
        }
        let previous = defaults.stringArray(forKey: Key.seenLogKeys).map { Set($0) }
        // Only recent keys are kept, so this list stays small.
        defaults.set(Array(recent.keys), forKey: Key.seenLogKeys)

        guard let settings, settings.partnerHeadsUpsEnabled else { return }
        let newKeys = PartnerHeadsUp.newPartnerLogKeys(previousKeys: previous, current: recent, localKeys: localLogKeys, now: now)
        guard !newKeys.isEmpty, newKeys.count <= Self.resyncThreshold else { return }

        let me = settings.householdPerson?.rawValue
        var items: [PartnerActivity] = []
        var loggedBy: String?
        for key in newKeys {
            guard let record = records[key],
                  let data = record.payload.data(using: .utf8),
                  let entry = try? JSONDecoder().decode(NativeLogEntry.self, from: data) else { continue }
            if let me, entry.loggedBy == me { continue }
            loggedBy = loggedBy ?? entry.loggedBy
            items.append(.logged(what: PartnerHeadsUp.describe(entry.kind), at: entry.start))
        }
        enqueue(items, loggedBy: loggedBy)
    }

    // MARK: - To-dos and groceries

    /// Called from `RootTabView` whenever `ReminderStore.revision` changes.
    func remindersChanged(_ items: [ReminderItem], hasLoaded: Bool) {
        guard hasLoaded else { return }
        let completedItems = items.filter(\.isCompleted)
        let completed = Set(completedItems.map(\.id))
        let previous = defaults.stringArray(forKey: Key.completedIDs).map { Set($0) }
        defaults.set(
            PartnerHeadsUp.completedSnapshot(completedItems.map { (id: $0.id, completedAt: $0.completionDate) }),
            forKey: Key.completedIDs
        )

        guard let settings, settings.partnerHeadsUpsEnabled else { return }
        let newIDs = PartnerHeadsUp.newPartnerCompletions(previousCompleted: previous, currentCompleted: completed, localIDs: localCompletionIDs)
        guard !newIDs.isEmpty, newIDs.count <= Self.resyncThreshold else { return }
        let now = Date()
        let titles = items
            .filter { newIDs.contains($0.id) }
            // An old completion resurfacing (e.g. after the capped snapshot
            // dropped it) isn't news.
            .filter { item in
                guard let done = item.completionDate else { return true }
                return now.timeIntervalSince(done) <= PartnerHeadsUp.maximumAge
            }
            .map { PartnerActivity.checkedOff(title: $0.displayTitle) }
        enqueue(titles, loggedBy: nil)
    }

    // MARK: - Delivery

    private func enqueue(_ items: [PartnerActivity], loggedBy: String?) {
        guard !items.isEmpty, let settings else { return }
        let now = Date()
        let calendar = Calendar.current

        var lastFired = defaults.object(forKey: Key.lastFired) as? Date
        if let pendingFireDate, pendingFireDate <= now {
            // The batched heads-up already went out.
            lastFired = pendingFireDate
            defaults.set(pendingFireDate, forKey: Key.lastFired)
            pending = []
            self.pendingFireDate = nil
        }
        pending.append(contentsOf: items)
        if pending.count > PartnerHeadsUp.pendingLimit {
            pending.removeFirst(pending.count - PartnerHeadsUp.pendingLimit)
        }
        // During 3 AM mode hours this is held until the window ends instead
        // of being dropped, so overnight activity arrives in the morning.
        let fireDate = PartnerHeadsUp.deliveryDate(
            now: now,
            lastFired: lastFired,
            startHour: settings.nightModeStartHour,
            endHour: settings.nightModeEndHour,
            calendar: calendar
        )
        guard let body = PartnerHeadsUp.body(pending, calendar: calendar) else { return }
        let title = PartnerHeadsUp.title(partnerName: partnerFirstName(loggedBy: loggedBy))

        if fireDate <= now {
            defaults.set(now, forKey: Key.lastFired)
            pending = []
            pendingFireDate = nil
        } else {
            pendingFireDate = fireDate
        }
        persistPending()
        let interval = max(1, fireDate.timeIntervalSince(now))
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else { return }
            center.removePendingNotificationRequests(withIdentifiers: [PartnerHeadsUp.notificationID])
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.threadIdentifier = PartnerHeadsUp.notificationID
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: PartnerHeadsUp.notificationID, content: content, trigger: trigger))
        }
    }

    /// The other adult's first name: the logger when an entry says who, or
    /// the one adult who isn't this phone's person in a two-adult family.
    private func partnerFirstName(loggedBy: String?) -> String? {
        let adults = familyProfile?.profile?.adults ?? []
        let me = settings?.householdPerson?.rawValue
        let partner: FamilyAdultProfile?
        if let loggedBy, loggedBy != me {
            partner = adults.first { $0.id == loggedBy }
        } else if let me, adults.count == 2 {
            partner = adults.first { $0.id != me }
        } else {
            partner = nil
        }
        return partner?.name.split(separator: " ").first.map(String.init)
    }

    /// Settings toggle off: drop anything queued.
    func cancelPending() {
        pending = []
        pendingFireDate = nil
        persistPending()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [PartnerHeadsUp.notificationID])
    }
}
