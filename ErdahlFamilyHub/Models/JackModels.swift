import Foundation

/// Display units for a bottle: `ml` or `oz`, stored per entry.
enum VolumeUnit: String, Equatable, Codable, Sendable {
    case ml
    case oz

    /// US fluid ounce, so a total logged in one unit can be converted for display.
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
        let formatter = (0...2).contains(maximumFractionDigits)
            ? cachedFormatters[maximumFractionDigits]
            : makeFormatter(maximumFractionDigits: maximumFractionDigits)
        let number = formatter.string(from: NSNumber(value: value)) ?? String(value)
        return "\(number) \(unit.label)"
    }

    /// Built once for the common 0, 1 and 2 fraction-digit cases (indexed
    /// by digit count): feed amounts render in every log row.
    private static let cachedFormatters: [NumberFormatter] = (0...2).map { makeFormatter(maximumFractionDigits: $0) }

    private static func makeFormatter(maximumFractionDigits: Int) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maximumFractionDigits
        return formatter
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

    /// Whether this feed should count toward feed totals, averages, and
    /// next-feed predictions. Solids aren't a milk feed, and a nursing
    /// session with under 60 seconds of banked time (the same threshold
    /// `NursingTimerStore.stopAndSave` prompts about) is too short to treat
    /// as a real feed for pace purposes — it can still show in the timeline.
    var countsTowardFeedTally: Bool {
        switch kind {
        case .solids:
            return false
        case .breast:
            return (leftSeconds ?? 0) + (rightSeconds ?? 0) >= 60
        case .bottle:
            return true
        }
    }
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

    /// Confirmation shown after a one-tap log, using the same Wet/Dirty
    /// wording the quick-log buttons use (not the pee/poo model titles).
    var quickLogConfirmation: String {
        switch self {
        case .pee: "Wet diaper logged"
        case .poo: "Dirty diaper logged"
        case .both: "Wet & dirty diaper logged"
        case .dry: "Diaper logged"
        }
    }
}

/// Stool color for a dirty diaper, optional Huckleberry-style detail on top
/// of the always-on wet/dirty/both quick log. `isPediatricianFlag` colors
/// aren't an emergency on their own — just the ones worth a gentle mention,
/// shown in the editor and pediatrician PDF via `pediatricianMentionText`.
enum DiaperStoolColor: String, Equatable, Codable, Sendable, CaseIterable, Identifiable {
    case yellow
    case green
    case brown
    case black
    case orange
    case red
    case whiteGray

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yellow: "Yellow"
        case .green: "Green"
        case .brown: "Brown"
        case .black: "Black"
        case .orange: "Orange"
        case .red: "Red"
        case .whiteGray: "White or gray"
        }
    }

    var isPediatricianFlag: Bool {
        switch self {
        case .red, .black, .whiteGray: true
        case .yellow, .green, .brown, .orange: false
        }
    }

    /// Gentle, non-alarming wording shared by the diaper editor and the
    /// pediatrician PDF whenever a flagged color is logged.
    static let pediatricianMentionText = "Red, black, or white or gray stool can be worth mentioning to a pediatrician."
}

enum DiaperStoolConsistency: String, Equatable, Codable, Sendable, CaseIterable, Identifiable {
    case runny
    case seedy
    case soft
    case formed
    case hard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .runny: "Runny"
        case .seedy: "Seedy"
        case .soft: "Soft"
        case .formed: "Formed"
        case .hard: "Hard"
        }
    }
}

enum DiaperAmount: String, Equatable, Codable, Sendable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }
}

struct JackDiaperEvent: Equatable, Identifiable, Sendable {
    var id: String
    var start: Date
    var kind: JackDiaperKind
    /// Optional Huckleberry-style details — all nil for a one-tap quick log
    /// from the widgets, Watch, Siri, or Control Center, which never set them.
    var stoolColor: DiaperStoolColor? = nil
    var consistency: DiaperStoolConsistency? = nil
    var wetAmount: DiaperAmount? = nil
    var dirtyAmount: DiaperAmount? = nil
    /// `nil` = not noted, `true`/`false` = an explicit yes/no.
    var hasRash: Bool? = nil
    var note: String? = nil
}

extension JackDiaperEvent {
    /// Whether any optional detail beyond kind/time was ever set — used to
    /// decide whether a history row or PDF entry has anything extra to show.
    var hasAnyDetails: Bool {
        stoolColor != nil || consistency != nil || wetAmount != nil || dirtyAmount != nil || hasRash != nil || !(note ?? "").isEmpty
    }

    /// Compact summary of whatever optional details are set, e.g. "Yellow ·
    /// Seedy · Medium · Rash" — omits any field that wasn't set, and omits
    /// the note (too long for a compact row; the PDF detail list shows it
    /// in full). `nil` when nothing optional was logged.
    var compactDetailsText: String? {
        var parts: [String] = []
        if let stoolColor { parts.append(stoolColor.title) }
        if let consistency { parts.append(consistency.title) }
        switch kind {
        case .pee:
            if let wetAmount { parts.append(wetAmount.title) }
        case .poo:
            if let dirtyAmount { parts.append(dirtyAmount.title) }
        case .both:
            if let wetAmount { parts.append("Wet \(wetAmount.title)") }
            if let dirtyAmount { parts.append("Dirty \(dirtyAmount.title)") }
        case .dry:
            break
        }
        if hasRash == true { parts.append("Rash") }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }
}

struct JackPumpEvent: Equatable, Identifiable, Sendable {
    var id: String
    var start: Date
    /// Left plus right, as one total amount rather than split across sides.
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

/// Estimated next nap window: the end of the most recent sleep plus an
/// age-appropriate wake window, personalized toward the child's own recent
/// daytime wake gaps when there's enough history. General guidance only,
/// not medical advice.
struct JackNextNapEstimate: Equatable, Sendable {
    var windowStart: Date
    var windowEnd: Date
    /// "1:40–2:10 PM", formatted at creation like `JackNextFeedEstimate.timeText`.
    var rangeText: String

    var displayText: String { "Next nap ~\(rangeText)" }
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
    var nextNap: JackNextNapEstimate?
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
        activeSleepStart: Date? = nil,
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
            feedCountToday: feedsToday.filter(\.countsTowardFeedTally).count,
            bottleTotalText: bottleTotal,
            lastFeedText: lastFeed.map(feedTitle),
            lastFeedAgo: lastFeed.map { timeSince(from: $0.start, to: now) },
            nextFeed: nextFeedEstimate(feeds: feeds, now: now, calendar: calendar),
            nextNap: nextNapEstimate(sleeps: sleeps, activeSleepStart: activeSleepStart, birthdate: birthdate, now: now, calendar: calendar),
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
            .filter { $0.countsTowardFeedTally && $0.start <= now && now.timeIntervalSince($0.start) <= 48 * 60 * 60 }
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

        let interval = median(of: gaps)
        guard interval > 0 else { return nil }
        var estimate = lastFeed.start.addingTimeInterval(interval)
        // Roll forward by the child's typical gap so a passed prediction
        // (e.g. "4:49 AM" shown later in the morning) never displays a stale past time.
        if estimate <= now {
            let elapsed = now.timeIntervalSince(estimate)
            let steps = floor(elapsed / interval) + 1
            estimate = estimate.addingTimeInterval(steps * interval)
        }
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

    /// The end of the most recent sleep plus an age-appropriate wake window
    /// (`ageWakeWindowMinutes`), personalized toward the child's own recent
    /// daytime wake gaps when there's enough history
    /// (`personalizedWakeWindowMinutes`). `nil` while asleep right now, with
    /// no birthday on file, past the age naps are tracked for, if no sleep
    /// has been logged in the last 24h, or if the window would land at or
    /// after typical bedtime — better to say nothing than guess a bedtime.
    static func nextNapEstimate(
        sleeps: [JackSleepEvent],
        activeSleepStart: Date?,
        birthdate: Date?,
        now: Date,
        calendar: Calendar
    ) -> JackNextNapEstimate? {
        guard activeSleepStart == nil else { return nil }
        guard let birthdate else { return nil }
        guard let lastSleep = sleeps.filter({ $0.end <= now }).max(by: { $0.end < $1.end }) else { return nil }
        guard now.timeIntervalSince(lastSleep.end) <= 24 * 60 * 60 else { return nil }

        let ageInMonths = JackInsightsData.ageInMonths(birthdate: birthdate, now: now, calendar: calendar)
        guard let ageRange = ageWakeWindowMinutes(ageInMonths: ageInMonths) else { return nil }

        let personalizedMedian = personalizedWakeWindowMinutes(sleeps: sleeps, now: now, calendar: calendar)
        let blended = blendedWakeWindow(ageRange: ageRange, personalizedMedianMinutes: personalizedMedian)

        let windowStart = lastSleep.end.addingTimeInterval(blended.min * 60)
        let windowEnd = lastSleep.end.addingTimeInterval(blended.max * 60)
        // Once the whole window has passed, a stale past-tense range isn't useful.
        guard windowEnd > now else { return nil }

        // Past typical bedtime territory (the same evening cutoff
        // `JackSleepPatternData` uses to split naps from night sleep) —
        // keep this honest rather than guessing a bedtime.
        guard calendar.component(.hour, from: windowStart) < 18,
              calendar.component(.hour, from: windowEnd) < 18 else { return nil }

        return JackNextNapEstimate(
            windowStart: windowStart,
            windowEnd: windowEnd,
            rangeText: timeRangeText(windowStart, windowEnd, calendar: calendar)
        )
    }

    /// General-guidance wake windows by whole months old, in minutes —
    /// conservative ranges, not medical advice. `nil` past about 3 years,
    /// when naps aren't expected to follow a predictable daily rhythm.
    private static func ageWakeWindowMinutes(ageInMonths: Int) -> (min: Double, max: Double)? {
        let table: [(upperMonthsExclusive: Int, min: Double, max: Double)] = [
            (1, 35, 60),
            (2, 45, 75),
            (3, 60, 90),
            (4, 75, 120),
            (6, 105, 150),
            (8, 120, 180),
            (10, 150, 210),
            (14, 180, 240),
            (24, 240, 360),
            (36, 300, 360)
        ]
        guard let entry = table.first(where: { ageInMonths < $0.upperMonthsExclusive }) else { return nil }
        return (entry.min, entry.max)
    }

    /// Median of the last 7 days' daytime (nap-to-nap) wake gaps, in
    /// minutes — `nil` with fewer than 3 plausible gaps. Night sleep is
    /// excluded on both ends of a gap so an overnight stretch never counts
    /// as "how long they stayed awake."
    private static func personalizedWakeWindowMinutes(sleeps: [JackSleepEvent], now: Date, calendar: Calendar) -> Double? {
        let cutoff = calendar.date(byAdding: .day, value: -7, to: now) ?? now.addingTimeInterval(-7 * 24 * 60 * 60)
        let recent = sleeps
            .filter { $0.start >= cutoff && $0.start <= now }
            .sorted { $0.start < $1.start }

        var gapsSeconds: [TimeInterval] = []
        for (previous, current) in zip(recent, recent.dropFirst()) {
            guard isDaytimeWakeSleep(previous, calendar: calendar), isDaytimeWakeSleep(current, calendar: calendar) else { continue }
            let gap = current.start.timeIntervalSince(previous.end)
            guard gap >= 5 * 60, gap <= 8 * 60 * 60 else { continue }
            gapsSeconds.append(gap)
        }
        guard gapsSeconds.count >= 3 else { return nil }
        return median(of: gapsSeconds) / 60
    }

    /// A sleep session starting between 6am and 6pm counts as a nap for
    /// wake-gap personalization — the same clock-time split
    /// `JackSleepPatternData` uses for naps vs. night sleep.
    private static func isDaytimeWakeSleep(_ sleep: JackSleepEvent, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: sleep.start)
        return hour >= 6 && hour < 18
    }

    /// Blends the age-based wake window toward `personalizedMedianMinutes`
    /// (clamped to within 30% of the age range) by averaging each bound
    /// with where that bound would land if the window were centered on the
    /// personalized median. `nil` personalization just returns the age
    /// range unchanged.
    private static func blendedWakeWindow(
        ageRange: (min: Double, max: Double),
        personalizedMedianMinutes: Double?
    ) -> (min: Double, max: Double) {
        guard let personalizedMedianMinutes else { return ageRange }
        let clampedMedian = min(max(personalizedMedianMinutes, ageRange.min * 0.7), ageRange.max * 1.3)
        let width = ageRange.max - ageRange.min
        let personalizedMin = clampedMedian - width / 2
        let personalizedMax = clampedMedian + width / 2
        return ((ageRange.min + personalizedMin) / 2, (ageRange.max + personalizedMax) / 2)
    }

    /// "1:40–2:10 PM" — both times via `timeLabel`, with a shared AM/PM
    /// suffix shown once rather than on both ends.
    private static func timeRangeText(_ start: Date, _ end: Date, calendar: Calendar) -> String {
        let startText = timeLabel(start, calendar: calendar)
        let endText = timeLabel(end, calendar: calendar)
        for suffix in [" AM", " PM"] where endText.hasSuffix(suffix) && startText.hasSuffix(suffix) {
            return "\(startText.dropLast(suffix.count))\u{2013}\(endText)"
        }
        return "\(startText)\u{2013}\(endText)"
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

/// Parses a number typed into a `.decimalPad` field. The decimal pad shows
/// the locale's separator, so "4,5" (most of Europe) is read the same as
/// "4.5" — `Double("4,5")` is nil, which silently disabled Save. Anything
/// that isn't a finite, non-negative number at or below `max` (a pasted
/// "nan", "1e400", or a 21-digit run that later traps in `Int(...)`) is
/// rejected rather than stored and synced.
enum DecimalInput {
    static func parse(_ text: String, max: Double) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.filter { $0 != " " && $0 != "\u{00A0}" }.replacingOccurrences(of: ",", with: ".")
        guard normalized.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              normalized.filter({ $0 == "." }).count <= 1,
              let value = Double(normalized),
              value.isFinite, value >= 0, value <= max else { return nil }
        return value
    }

    /// Upper bounds well past anything real, only there to keep junk out.
    static let maxFeedAmount: Double = 5_000      // ml (or oz)
    static let maxPounds: Double = 400
    static let maxOunces: Double = 6_400
    static let maxInches: Double = 100
    static let maxTemperature: Double = 200
    static let maxFormulaOunces: Double = 100_000
}
