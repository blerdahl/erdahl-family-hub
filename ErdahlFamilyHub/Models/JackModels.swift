import Foundation

/// Display units for a bottle. Huckleberry stores `ml` or `oz` on each entry
/// and remembers the last choice on `feed/{child}.prefs.bottleUnits`.
enum VolumeUnit: String, Equatable, Codable, Sendable {
    case ml
    case oz

    /// US fluid ounce. Huckleberry stores each bottle in one unit and does not
    /// publish a conversion, so the total is converted here for display.
    static let millilitersPerOunce = 29.5735295625

    var label: String {
        switch self {
        case .ml: return "mL"
        case .oz: return "oz"
        }
    }

    func amount(_ value: Double, convertedFrom source: VolumeUnit) -> Double {
        switch (source, self) {
        case (.ml, .ml), (.oz, .oz):
            return value
        case (.oz, .ml):
            return value * Self.millilitersPerOunce
        case (.ml, .oz):
            return value / Self.millilitersPerOunce
        }
    }

    static func parse(_ raw: String?) -> VolumeUnit? {
        guard let raw else { return nil }
        return VolumeUnit(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}

enum VolumeText {
    static func string(_ value: Double, unit: VolumeUnit, maximumFractionDigits: Int = 2) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maximumFractionDigits
        let number = formatter.string(from: NSNumber(value: value)) ?? String(value)
        return "\(number) \(unit.label)"
    }

    /// `value` is in `unit`. Shows mL and oz together, e.g. "120 mL · 4.1 oz",
    /// for dashboards and charts where both units are useful at a glance.
    static func bothUnits(_ value: Double, unit: VolumeUnit) -> String {
        let ml = VolumeUnit.ml.amount(value, convertedFrom: unit)
        let oz = VolumeUnit.oz.amount(value, convertedFrom: unit)
        return "\(string(ml, unit: .ml, maximumFractionDigits: 0)) · \(string(oz, unit: .oz, maximumFractionDigits: 1))"
    }
}

enum JackFeedKind: String, Equatable, Codable, Sendable {
    case breast
    case bottle
    case solids
}

struct JackFeedEvent: Equatable, Identifiable, Sendable {
    var id: String
    var start: Date
    var kind: JackFeedKind
    var bottleAmount: Double?
    var bottleUnit: VolumeUnit?
    var bottleType: String?
    var leftSeconds: Double?
    var rightSeconds: Double?
}

enum JackDiaperKind: String, Equatable, Codable, Sendable {
    case pee
    case poo
    case both
    case dry

    var title: String {
        switch self {
        case .pee: "Pee"
        case .poo: "Poo"
        case .both: "Pee and poo"
        case .dry: "Dry"
        }
    }

    var symbolName: String {
        switch self {
        case .pee: "drop.fill"
        case .poo: "circle.fill"
        case .both: "drop.circle.fill"
        case .dry: "drop"
        }
    }
}

struct JackDiaperEvent: Equatable, Identifiable, Sendable {
    var id: String
    var start: Date
    var kind: JackDiaperKind
}

struct JackPumpEvent: Equatable, Identifiable, Sendable {
    var id: String
    var start: Date
    /// Left plus right. Huckleberry stores a "total" entry split across the two sides.
    var amount: Double?
    var unit: VolumeUnit?
}

struct JackSleepEvent: Equatable, Identifiable, Sendable {
    var id: String
    var start: Date
    var end: Date

    var durationSeconds: Double { max(0, end.timeIntervalSince(start)) }
}

enum JackTimelineKind: String, Equatable, Sendable {
    case feed
    case diaper
    case pump
    case sleep
}

struct JackTimelineEntry: Identifiable, Equatable, Sendable {
    var id: String
    var kind: JackTimelineKind
    var title: String
    var timeLabel: String
    var symbolName: String
    var start: Date
}

/// Estimated next feed, from the last feed time plus the median of recent gaps.
struct JackNextFeedEstimate: Equatable, Sendable {
    var time: Date
    var timeText: String
    /// "in 1h 20m"; nil once the estimate has passed.
    var countdownText: String?

    var displayText: String {
        guard let countdownText else { return "Next feed ~\(timeText)" }
        return "Next feed ~\(timeText) (\(countdownText))"
    }
}

struct JackSummary: Equatable, Sendable {
    var childName: String
    var ageText: String?
    var diaperCountToday: Int
    var lastDiaperText: String?
    var lastDiaperAgo: String?
    var feedCountToday: Int
    var bottleTotalText: String?
    var lastFeedText: String?
    var lastFeedAgo: String?
    var nextFeed: JackNextFeedEstimate?
    var recent: [JackTimelineEntry]
    var skippedRecords: Int

    static let recentLimit = 8

    static func make(
        childName: String,
        birthdate: Date?,
        preferredUnits: String?,
        feeds: [JackFeedEvent],
        diapers: [JackDiaperEvent],
        pumps: [JackPumpEvent],
        sleeps: [JackSleepEvent] = [],
        skippedRecords: Int,
        now: Date,
        calendar: Calendar,
        locale: Locale = .current
    ) -> JackSummary {
        let window = JackCalendar.reportingWindow(containing: now, calendar: calendar)
        let feeds = feeds
            .filter { window.contains($0.start) }
            .sorted { $0.start < $1.start }
        let diapers = diapers
            .filter { window.contains($0.start) }
            .sorted { $0.start < $1.start }
        let pumps = pumps
            .filter { window.contains($0.start) }
            .sorted { $0.start < $1.start }
        let sleeps = sleeps
            .filter { window.contains($0.start) }
            .sorted { $0.start < $1.start }

        let diapersToday = diapers.filter { calendar.isDate($0.start, inSameDayAs: now) }
        let feedsToday = feeds.filter { calendar.isDate($0.start, inSameDayAs: now) }
        let pumpsToday = pumps.filter { calendar.isDate($0.start, inSameDayAs: now) }
        let sleepsToday = sleeps.filter { calendar.isDate($0.start, inSameDayAs: now) }

        let lastDiaper = diapers.last
        let lastFeed = feeds.last
        let displayUnit = preferredUnit(
            explicit: preferredUnits,
            bottles: feeds.filter { $0.kind == .bottle },
            locale: locale
        )
        let bottleTotal = bottleTotalText(feeds: feedsToday, unit: displayUnit)

        return JackSummary(
            childName: childName,
            ageText: birthdate.flatMap { ageText(birthdate: $0, now: now, calendar: calendar) },
            diaperCountToday: diapersToday.count,
            lastDiaperText: lastDiaper?.kind.title,
            lastDiaperAgo: lastDiaper.map { timeSince(from: $0.start, to: now) },
            feedCountToday: feedsToday.count,
            bottleTotalText: bottleTotal,
            lastFeedText: lastFeed.map(feedTitle),
            lastFeedAgo: lastFeed.map { timeSince(from: $0.start, to: now) },
            nextFeed: nextFeedEstimate(feeds: feeds, now: now, calendar: calendar),
            recent: recentEntries(
                feeds: feedsToday,
                diapers: diapersToday,
                pumps: pumpsToday,
                sleeps: sleepsToday,
                calendar: calendar
            ),
            skippedRecords: skippedRecords
        )
    }

    /// Elapsed time, not calendar-day labels, so a change just before midnight
    /// still reads as "1 hr ago" at 1:00.
    static func timeSince(from start: Date, to now: Date) -> String {
        let seconds = now.timeIntervalSince(start)
        if seconds < 60 { return "Just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 {
            return minutes == 1 ? "1 min ago" : "\(minutes) min ago"
        }
        let hours = minutes / 60
        let remain = minutes % 60
        if hours < 24 {
            let hourPart = hours == 1 ? "1 hr" : "\(hours) hr"
            if remain == 0 { return "\(hourPart) ago" }
            return "\(hourPart) \(remain) min ago"
        }
        let days = hours / 24
        if days == 1 { return "Yesterday" }
        return "\(days) days ago"
    }

    /// Compact relative time for equal-height care tiles, where
    /// "Last: 3 hr ago" was truncating to "Last: 3 hr a…" on the SE.
    /// Prefer this on Home and Kids tiles; keep `timeSince` for longer
    /// headlines that have more room.
    static func shortTimeSince(from start: Date, to now: Date) -> String {
        let seconds = now.timeIntervalSince(start)
        if seconds < 60 { return "Just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 {
            return minutes == 1 ? "1m ago" : "\(minutes)m ago"
        }
        let hours = minutes / 60
        if hours < 24 {
            return hours == 1 ? "1h ago" : "\(hours)h ago"
        }
        let days = hours / 24
        if days == 1 { return "Yesterday" }
        return "\(days)d ago"
    }


    /// Days/weeks while an infant, then months, then years — was unbounded
    /// in weeks past 8 weeks old (a preschooler read as "208 weeks old"
    /// rather than "4 years old"). Weeks only ever covers 4-7 weeks old
    /// (`days < 28` already peels off everything younger into days), so the
    /// switch to months at 8 weeks and years at 24 months doesn't touch the
    /// day/week wording infants still get.
    static func ageText(birthdate: Date, now: Date, calendar: Calendar) -> String? {
        let birthDay = calendar.startOfDay(for: birthdate)
        let today = calendar.startOfDay(for: now)
        guard birthDay <= today else { return nil }
        let days = calendar.dateComponents([.day], from: birthDay, to: today).day ?? 0
        if days == 0 { return "Born today" }
        if days == 1 { return "1 day old" }
        if days < 28 { return "\(days) days old" }
        let weeks = days / 7
        if weeks < 8 {
            return weeks == 1 ? "1 week old" : "\(weeks) weeks old"
        }
        let months = calendar.dateComponents([.month], from: birthDay, to: today).month ?? 0
        if months < 24 {
            return months <= 1 ? "1 month old" : "\(months) months old"
        }
        let years = months / 12
        return years == 1 ? "1 year old" : "\(years) years old"
    }

    /// Last feed time plus the median of up to the last 8 gaps between feeds
    /// logged within 48h of `now`. Needs at least 2 such feeds (1 gap).
    static func nextFeedEstimate(feeds: [JackFeedEvent], now: Date, calendar: Calendar) -> JackNextFeedEstimate? {
        let recent = feeds
            .filter { $0.start <= now && now.timeIntervalSince($0.start) <= 48 * 60 * 60 }
            .sorted { $0.start < $1.start }
            .suffix(9)
        guard let lastFeed = recent.last, recent.count >= 2 else { return nil }

        var gaps: [TimeInterval] = []
        var previous: Date?
        for feed in recent {
            if let previous {
                let gap = feed.start.timeIntervalSince(previous)
                if gap > 0 { gaps.append(gap) }
            }
            previous = feed.start
        }
        guard !gaps.isEmpty else { return nil }

        let estimate = lastFeed.start.addingTimeInterval(median(of: gaps))
        let remaining = estimate.timeIntervalSince(now)
        return JackNextFeedEstimate(
            time: estimate,
            timeText: timeLabel(estimate, calendar: calendar),
            countdownText: remaining > 0 ? shortDurationText(remaining) : nil
        )
    }

    private static func median(of values: [TimeInterval]) -> TimeInterval {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[mid - 1] + sorted[mid]) / 2
        }
        return sorted[mid]
    }

    /// "1h 20m" style, for the next-feed countdown.
    private static func shortDurationText(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int((interval / 60).rounded()))
        let hours = minutes / 60
        let remain = minutes % 60
        if hours == 0 { return "in \(remain)m" }
        if remain == 0 { return "in \(hours)h" }
        return "in \(hours)h \(remain)m"
    }

    static func timeLabel(_ date: Date, calendar: Calendar) -> String {
        let hour24 = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        if uses24HourClock(calendar) {
            return String(format: "%02d:%02d", hour24, minute)
        }
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        let suffix = hour24 < 12 ? "AM" : "PM"
        return String(format: "%d:%02d %@", hour12, minute, suffix)
    }

    /// `date`'s position on a 0...24 "hours since local midnight" timeline
    /// (`dayStart`, the caller's `calendar.startOfDay(for:)`), reading
    /// `date`'s wall-clock hour/minute/second from `calendar` rather than
    /// dividing `date.timeIntervalSince(dayStart)` by 3600 — the two agree
    /// every day except a DST transition, where the elapsed *real* seconds
    /// since midnight are an hour off from the elapsed *clock* time, which
    /// shifted a same-day mark away from the time its own label (also read
    /// via `calendar.component`, like `timeLabel` above) shows. Clamped to
    /// 0...24, with anything at or past the next midnight reading as 24
    /// rather than wrapping back to 0.
    static func hourOfDay(_ date: Date, dayStart: Date, calendar: Calendar) -> Double {
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return 0 }
        if date <= dayStart { return 0 }
        if date >= dayEnd { return 24 }
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let second = calendar.component(.second, from: date)
        let value = Double(hour) + Double(minute) / 60 + Double(second) / 3600
        return min(max(value, 0), 24)
    }

    static func feedTitle(_ feed: JackFeedEvent) -> String {
        switch feed.kind {
        case .breast:
            if let duration = durationText(left: feed.leftSeconds, right: feed.rightSeconds) {
                return "Nursing · \(duration)"
            }
            return "Nursing"
        case .bottle:
            var parts = ["Bottle"]
            if let amount = finiteAmount(feed.bottleAmount), let unit = feed.bottleUnit {
                parts.append(VolumeText.bothUnits(amount, unit: unit))
            }
            if let type = feed.bottleType?.nilIfBlank {
                parts.append(type)
            }
            return parts.joined(separator: " · ")
        case .solids:
            return "Solids"
        }
    }

    static func pumpTitle(_ pump: JackPumpEvent) -> String {
        guard let amount = finiteAmount(pump.amount), let unit = pump.unit else {
            return "Pump"
        }
        return "Pump · \(VolumeText.bothUnits(amount, unit: unit))"
    }

    static func sleepTitle(_ sleep: JackSleepEvent) -> String {
        if sleep.durationSeconds < 60 { return "Slept · under 1 min" }
        let minutes = Int((sleep.durationSeconds / 60).rounded())
        if minutes < 60 { return "Slept · \(minutes) min" }
        let hours = minutes / 60
        let remain = minutes % 60
        let hourPart = hours == 1 ? "1 hr" : "\(hours) hr"
        return remain == 0 ? "Slept · \(hourPart)" : "Slept · \(hourPart) \(remain) min"
    }

    private static func preferredUnit(
        explicit: String?,
        bottles: [JackFeedEvent],
        locale: Locale
    ) -> VolumeUnit {
        if let parsed = VolumeUnit.parse(explicit) {
            return parsed
        }
        if let latest = bottles.reversed().compactMap(\.bottleUnit).first {
            return latest
        }
        if locale.measurementSystem == .us {
            return .oz
        }
        return .ml
    }

    private static func bottleTotalText(feeds: [JackFeedEvent], unit: VolumeUnit) -> String? {
        var total = 0.0
        var counted = false
        for feed in feeds where feed.kind == .bottle {
            guard let amount = finiteAmount(feed.bottleAmount), let source = feed.bottleUnit else { continue }
            total += unit.amount(amount, convertedFrom: source)
            counted = true
        }
        guard counted else { return nil }
        return VolumeText.bothUnits(total, unit: unit)
    }

    private static func recentEntries(
        feeds: [JackFeedEvent],
        diapers: [JackDiaperEvent],
        pumps: [JackPumpEvent],
        sleeps: [JackSleepEvent],
        calendar: Calendar
    ) -> [JackTimelineEntry] {
        var entries: [JackTimelineEntry] = []
        entries += feeds.map { feed in
            JackTimelineEntry(
                id: "feed-\(feed.id)",
                kind: .feed,
                title: feedTitle(feed),
                timeLabel: timeLabel(feed.start, calendar: calendar),
                symbolName: symbolName(for: feed.kind),
                start: feed.start
            )
        }
        entries += diapers.map { diaper in
            JackTimelineEntry(
                id: "diaper-\(diaper.id)",
                kind: .diaper,
                title: diaper.kind.title,
                timeLabel: timeLabel(diaper.start, calendar: calendar),
                symbolName: diaper.kind.symbolName,
                start: diaper.start
            )
        }
        entries += pumps.map { pump in
            JackTimelineEntry(
                id: "pump-\(pump.id)",
                kind: .pump,
                title: pumpTitle(pump),
                timeLabel: timeLabel(pump.start, calendar: calendar),
                symbolName: "timer",
                start: pump.start
            )
        }
        entries += sleeps.map { sleep in
            JackTimelineEntry(
                id: "sleep-\(sleep.id)",
                kind: .sleep,
                title: sleepTitle(sleep),
                timeLabel: timeLabel(sleep.start, calendar: calendar),
                symbolName: "moon.zzz.fill",
                start: sleep.start
            )
        }
        return entries
            .sorted { lhs, rhs in
                if lhs.start != rhs.start { return lhs.start > rhs.start }
                return lhs.id < rhs.id
            }
            .prefix(recentLimit)
            .map { $0 }
    }

    private static func symbolName(for kind: JackFeedKind) -> String {
        switch kind {
        case .breast: "heart.fill"
        case .bottle: "waterbottle.fill"
        case .solids: "fork.knife"
        }
    }

    private static func durationText(left: Double?, right: Double?) -> String? {
        guard left != nil || right != nil else { return nil }
        let total = (left ?? 0) + (right ?? 0)
        guard total > 0, total.isFinite else { return nil }
        if total < 60 { return "under 1 min" }
        let minutes = Int((total / 60).rounded())
        if minutes == 1 { return "1 min" }
        return "\(minutes) min"
    }

    private static func finiteAmount(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func uses24HourClock(_ calendar: Calendar) -> Bool {
        let locale = calendar.locale ?? .current
        switch locale.hourCycle {
        case .zeroToTwentyThree, .oneToTwentyFour:
            return true
        case .zeroToEleven, .oneToTwelve:
            return false
        @unknown default:
            let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? ""
            return !format.contains("a")
        }
    }
}

enum JackCalendar {
    /// Last 7 local days through the end of tomorrow. Tomorrow is included so a
    /// listener attached in the morning still matches a log made after midnight.
    static func reportingWindow(containing now: Date, calendar: Calendar) -> DateInterval {
        let startOfToday = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -7, to: startOfToday)
            ?? startOfToday.addingTimeInterval(-7 * 24 * 60 * 60)
        let end = calendar.date(byAdding: .day, value: 2, to: startOfToday)
            ?? startOfToday.addingTimeInterval(2 * 24 * 60 * 60)
        return DateInterval(start: start, end: end)
    }
}

struct HuckleberryChildChoice: Equatable, Sendable {
    var id: String
    var nickname: String?
}

enum HuckleberryChildPicker {
    /// Prefer a child whose nickname or profile name contains `preferredName`
    /// (the kid selected in BrightDoor), then the account's last-opened child,
    /// then the first child.
    static func pick(
        children: [HuckleberryChildChoice],
        namesByID: [String: String] = [:],
        lastChildID: String?,
        preferredName: String? = nil
    ) -> String? {
        if let match = children.first(where: { matches($0.nickname, preferredName: preferredName) }) {
            return match.id
        }
        if let match = children.first(where: { matches(namesByID[$0.id], preferredName: preferredName) }) {
            return match.id
        }
        if let lastChildID, children.contains(where: { $0.id == lastChildID }) {
            return lastChildID
        }
        return children.first?.id
    }

    static func matches(_ name: String?, preferredName: String?) -> Bool {
        guard let name, let preferred = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines), !preferred.isEmpty else {
            return false
        }
        return name.range(of: preferred, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
