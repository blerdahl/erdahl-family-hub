import Foundation

/// One thing the other household member did, for a heads-up.
enum PartnerActivity: Equatable, Codable {
    /// A baby log ("a feed", "a diaper change", "a sleep") with its time.
    case logged(what: String, at: Date)
    /// A to-do or grocery item checked off.
    case checkedOff(title: String)
}

/// Pure logic behind Settings > Notifications > Engagement "Partner
/// heads-ups": what counts as new partner activity, when a heads-up may
/// fire (at most one per `minimumInterval`, batched, and held until the
/// quiet hours end rather than dropped),
/// and its wording. `PartnerHeadsUpMonitor` owns the I/O.
enum PartnerHeadsUp {
    static let notificationID = "partner-heads-up"
    static let minimumInterval: TimeInterval = 20 * 60
    /// A synced record older than this is a catch-up/import, not news.
    static let maximumAge: TimeInterval = 2 * 60 * 60
    /// Most completed to-do / grocery ids kept in the snapshot, newest first.
    static let completedSnapshotLimit = 500
    /// Most activities held for one batched (or overnight) heads-up.
    static let pendingLimit = 50

    /// Baby-log keys that are new since `previousKeys`, recent, and weren't
    /// saved from this device. Never anything on the first look
    /// (`previousKeys == nil`), which only seeds the snapshot.
    static func newPartnerLogKeys(
        previousKeys: Set<String>?,
        current: [String: Date],
        localKeys: Set<String>,
        now: Date
    ) -> [String] {
        guard let previousKeys else { return [] }
        var keys: [String] = []
        for (key, updatedAt) in current {
            guard !previousKeys.contains(key), !localKeys.contains(key) else { continue }
            guard now.timeIntervalSince(updatedAt) <= maximumAge else { continue }
            keys.append(key)
        }
        return keys.sorted()
    }

    /// Items checked off since the last look that this device didn't check
    /// off itself. Nothing on the first look.
    static func newPartnerCompletions(
        previousCompleted: Set<String>?,
        currentCompleted: Set<String>,
        localIDs: Set<String>
    ) -> Set<String> {
        guard let previousCompleted else { return [] }
        return currentCompleted.subtracting(previousCompleted).subtracting(localIDs)
    }

    /// Hour-of-day quiet window (e.g. 22...6), same wrap rule as Night Mode.
    static func isQuiet(now: Date, startHour: Int, endHour: Int, calendar: Calendar) -> Bool {
        NightModeSchedule.isWithinWindow(hour: calendar.component(.hour, from: now), startHour: startHour, endHour: endHour)
    }

    /// The next moment the quiet window ends (`endHour:00`) after `date`, or
    /// nil when there's no quiet window. `nextDate(matching:)` keeps this on
    /// the wall-clock hour across DST changes.
    static func quietEnd(after date: Date, startHour: Int, endHour: Int, calendar: Calendar) -> Date? {
        guard startHour != endHour else { return nil }
        return calendar.nextDate(
            after: date,
            matching: DateComponents(hour: endHour, minute: 0, second: 0),
            matchingPolicy: .nextTime,
            direction: .forward
        )
    }

    /// When a heads-up may go out, honouring both the throttle and the quiet
    /// window: anything that would land during quiet hours is held until
    /// they end, so overnight activity arrives as one morning heads-up.
    static func deliveryDate(now: Date, lastFired: Date?, startHour: Int, endHour: Int, calendar: Calendar) -> Date {
        let throttled = fireDate(now: now, lastFired: lastFired)
        guard isQuiet(now: throttled, startHour: startHour, endHour: endHour, calendar: calendar),
              let end = quietEnd(after: throttled, startHour: startHour, endHour: endHour, calendar: calendar) else {
            return throttled
        }
        return end
    }

    /// Completed ids worth remembering: newest first, at most `limit`, so
    /// the UserDefaults snapshot can't grow without bound.
    static func completedSnapshot(_ completed: [(id: String, completedAt: Date?)], limit: Int = completedSnapshotLimit) -> [String] {
        completed
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            .prefix(limit)
            .map { $0.id }
    }

    /// When the next heads-up may go out: right away if the last one was at
    /// least `minimumInterval` ago, otherwise at the end of that window (the
    /// caller replaces any pending one, so changes in the window batch up).
    static func fireDate(now: Date, lastFired: Date?) -> Date {
        guard let lastFired else { return now }
        let windowEnd = lastFired.addingTimeInterval(minimumInterval)
        return windowEnd > now ? windowEnd : now
    }

    static func title(partnerName: String?) -> String {
        let name = partnerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Your partner" : name
    }

    static func body(_ items: [PartnerActivity], calendar: Calendar) -> String? {
        guard !items.isEmpty else { return nil }
        if items.count == 1, let only = items.first {
            switch only {
            case let .logged(what, at):
                return "Logged \(what) at \(JackSummary.timeLabel(at, calendar: calendar))."
            case let .checkedOff(title):
                return "Checked off \(title)."
            }
        }
        let logs = items.filter { if case .logged = $0 { return true } else { return false } }.count
        let checks = items.count - logs
        var parts: [String] = []
        if logs > 0 {
            parts.append(logs == 1 ? "logged 1 thing" : "logged \(logs) things")
        }
        if checks > 0 {
            parts.append(checks == 1 ? "checked off 1 item" : "checked off \(checks) items")
        }
        let sentence = parts.joined(separator: " and ")
        let first = String(sentence.prefix(1)).uppercased()
        let rest = String(sentence.dropFirst())
        return first + rest + "."
    }

    static func describe(_ kind: NativeLogKind) -> String {
        switch kind {
        case .feed: return "a feed"
        case .diaper: return "a diaper change"
        case .sleep: return "a sleep"
        }
    }
}
