import Foundation

/// One day's feed/sleep totals and raw event times, for the last
/// `Entitlements.freeHistoryDays` days' time-of-day strip on the Kids tab's
/// "This week" screen.
struct WeeklyPatternSleepInterval: Equatable, Sendable {
    var start: Date
    var end: Date
}

struct WeeklyPatternDay: Identifiable, Equatable, Sendable {
    var date: Date
    var feedCount: Int
    var feedTimes: [Date]
    /// Bottle total for the day, in `WeeklyPatternsData.milkUnit`.
    var bottleAmount: Double
    var nursingMinutes: Double
    var sleepHours: Double
    var sleepIntervals: [WeeklyPatternSleepInterval]

    var id: Date { date }
}

/// Per-day feeding/sleep totals, a time-of-day pattern, and a few
/// plain-language insights for the last 7 days — computed on-device from
/// the same feed/sleep events `JackDashboardData`/`JackSleepPatternData`
/// already chart. General guidance only, not medical advice.
struct WeeklyPatternsData: Equatable, Sendable {
    var days: [WeeklyPatternDay]
    var milkUnit: VolumeUnit?
    var insights: [String]

    var hasData: Bool {
        days.contains { $0.feedCount > 0 || $0.sleepHours > 0 }
    }

    static func make(
        feeds: [JackFeedEvent],
        sleeps: [JackSleepEvent],
        preferredUnits: String?,
        now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> WeeklyPatternsData {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -(Entitlements.freeHistoryDays - 1), to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86400)
        let currentWindow = DateInterval(start: first, end: tomorrow)
        let priorStart = calendar.date(byAdding: .day, value: -Entitlements.freeHistoryDays, to: first) ?? first
        let priorWindow = DateInterval(start: priorStart, end: first)

        let currentFeeds = feeds.filter { currentWindow.contains($0.start) }
        let currentSleeps = sleeps.filter { currentWindow.contains($0.start) }
        let priorFeeds = feeds.filter { priorWindow.contains($0.start) }
        let priorSleeps = sleeps.filter { priorWindow.contains($0.start) }

        let unit = displayUnit(preferredUnits: preferredUnits, feeds: currentFeeds, locale: locale)
        let showsMilk = currentFeeds.contains { $0.kind == .bottle && finiteAmount($0.bottleAmount) != nil && $0.bottleUnit != nil }

        var days: [WeeklyPatternDay] = []
        for offset in 0..<Entitlements.freeHistoryDays {
            guard let start = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            let dayFeeds = currentFeeds.filter { calendar.isDate($0.start, inSameDayAs: start) }
            let daySleeps = currentSleeps.filter { calendar.isDate($0.start, inSameDayAs: start) }
            var bottleAmount = 0.0
            var nursingSeconds = 0.0
            for feed in dayFeeds {
                if feed.kind == .bottle, let amount = finiteAmount(feed.bottleAmount), let feedUnit = feed.bottleUnit {
                    bottleAmount += unit.amount(amount, convertedFrom: feedUnit)
                }
                if feed.kind == .breast {
                    nursingSeconds += (feed.leftSeconds ?? 0) + (feed.rightSeconds ?? 0)
                }
            }
            days.append(
                WeeklyPatternDay(
                    date: start,
                    feedCount: dayFeeds.filter(\.countsTowardFeedTally).count,
                    feedTimes: dayFeeds.map(\.start),
                    bottleAmount: bottleAmount,
                    nursingMinutes: nursingSeconds / 60,
                    sleepHours: daySleeps.reduce(0.0) { $0 + $1.durationSeconds / 3600 },
                    sleepIntervals: daySleeps.map { WeeklyPatternSleepInterval(start: $0.start, end: $0.end) }
                )
            )
        }

        return WeeklyPatternsData(
            days: days,
            milkUnit: showsMilk ? unit : nil,
            insights: insights(
                days: days,
                currentSleeps: currentSleeps,
                priorFeeds: priorFeeds,
                priorSleeps: priorSleeps,
                calendar: calendar,
                now: now
            )
        )
    }

    /// 2–4 plain-language sentences about this week's pattern — a longest
    /// sleep stretch, the feed pace vs last week, the average sleep per
    /// day, and a bedtime-drift note, each only included when there's
    /// enough data to say something meaningful.
    private static func insights(
        days: [WeeklyPatternDay],
        currentSleeps: [JackSleepEvent],
        priorFeeds: [JackFeedEvent],
        priorSleeps: [JackSleepEvent],
        calendar: Calendar,
        now: Date
    ) -> [String] {
        var results: [String] = []

        if let longest = currentSleeps.max(by: { $0.durationSeconds < $1.durationSeconds }), longest.durationSeconds > 0 {
            let night = isNightStart(longest.start, calendar: calendar)
            let anchor = night ? nightAnchor(for: longest.start, calendar: calendar) : calendar.startOfDay(for: longest.start)
            let label = night ? "\(weekdayName(anchor, calendar: calendar)) night" : weekdayName(anchor, calendar: calendar)
            results.append("Longest sleep stretch this week: \(JackDashboardData.intervalText(longest.durationSeconds)), \(label).")
        }

        // Today is still in progress, so it's excluded from both averages
        // below — `days` is built oldest-first with today last.
        let completedDays = Array(days.dropLast())

        let feedLoggedDays = completedDays.filter { $0.feedCount > 0 }
        if !feedLoggedDays.isEmpty {
            let thisAverage = Double(feedLoggedDays.reduce(0) { $0 + $1.feedCount }) / Double(feedLoggedDays.count)
            if let priorAverage = averageFeedsPerLoggedDay(priorFeeds, calendar: calendar) {
                let delta = thisAverage - priorAverage
                if abs(delta) < 0.5 {
                    results.append("Feeds are averaging \(countText(thisAverage)) a day, steady vs last week.")
                } else {
                    let direction = delta > 0 ? "up" : "down"
                    results.append("Feeds are averaging \(countText(thisAverage)) a day, \(direction) from \(countText(priorAverage)) last week.")
                }
            } else {
                results.append("Feeds are averaging \(countText(thisAverage)) a day this week.")
            }
        }

        let sleepDays = completedDays.filter { $0.sleepHours > 0 }
        if !sleepDays.isEmpty {
            let averageHours = sleepDays.reduce(0.0) { $0 + $1.sleepHours } / Double(sleepDays.count)
            results.append("Sleep is averaging \(JackDashboardData.intervalText(averageHours * 3600)) a day this week.")
        }

        if let thisBedtime = typicalNightStartMinutes(currentSleeps, calendar: calendar),
           let priorBedtime = typicalNightStartMinutes(priorSleeps, calendar: calendar) {
            let drift = thisBedtime - priorBedtime
            if abs(drift) >= 10 {
                let direction = drift > 0 ? "later" : "earlier"
                results.append("Bedtime has drifted ~\(Int(abs(drift).rounded())) min \(direction) than last week.")
            } else {
                results.append("Bedtime has been steady, around \(clockText(minutesFromMidnight: thisBedtime, calendar: calendar, now: now)).")
            }
        }

        return Array(results.prefix(4))
    }

    /// Mean feeds/day across only the days that actually logged a counted
    /// feed — `priorFeeds` isn't pre-bucketed into `WeeklyPatternDay`s like
    /// the current week is, so this groups by calendar day itself.
    private static func averageFeedsPerLoggedDay(_ feeds: [JackFeedEvent], calendar: Calendar) -> Double? {
        let counted = feeds.filter(\.countsTowardFeedTally)
        guard !counted.isEmpty else { return nil }
        var perDay: [Date: Int] = [:]
        for feed in counted {
            let day = calendar.startOfDay(for: feed.start)
            perDay[day, default: 0] += 1
        }
        guard !perDay.isEmpty else { return nil }
        return Double(perDay.values.reduce(0, +)) / Double(perDay.count)
    }

    private static func countText(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(format: "%.1f", rounded)
    }

    /// A sleep session counts as night sleep when it starts in the evening
    /// (18:00–23:59) or overnight (00:00–05:59) — the same simple
    /// clock-time rule `JackSleepPatternData` uses, not a clinical definition.
    private static func isNightStart(_ date: Date, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 18 || hour < 6
    }

    /// The evening a night-sleep session belongs to, so a session just
    /// after midnight still reads as the night before's bedtime.
    private static func nightAnchor(for date: Date, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: date)
        let day = calendar.startOfDay(for: date)
        if hour < 6 {
            return calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return day
    }

    private static func weekdayName(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.setLocalizedDateFormatFromTemplate("EEEE")
        return formatter.string(from: date)
    }

    /// Median minute-of-day across night-sleep starts, with hours after
    /// midnight rolled forward by 24h first so a run of 11pm/1am bedtimes
    /// doesn't average out to local noon. `nil` with no night sleeps.
    private static func typicalNightStartMinutes(_ sleeps: [JackSleepEvent], calendar: Calendar) -> Double? {
        let nightStarts = sleeps.filter { isNightStart($0.start, calendar: calendar) }
        guard !nightStarts.isEmpty else { return nil }
        let minutes = nightStarts.map { sleep -> Int in
            let hour = calendar.component(.hour, from: sleep.start)
            let minute = calendar.component(.minute, from: sleep.start)
            var total = hour * 60 + minute
            if hour < 6 { total += 24 * 60 }
            return total
        }.sorted()
        let mid = minutes.count / 2
        if minutes.count % 2 == 0 {
            return Double(minutes[mid - 1] + minutes[mid]) / 2
        }
        return Double(minutes[mid])
    }

    private static func clockText(minutesFromMidnight: Double, calendar: Calendar, now: Date) -> String {
        let normalized = ((Int(minutesFromMidnight.rounded()) % (24 * 60)) + 24 * 60) % (24 * 60)
        guard let date = calendar.date(byAdding: .minute, value: normalized, to: calendar.startOfDay(for: now)) else {
            return ""
        }
        return JackSummary.timeLabel(date, calendar: calendar)
    }

    private static func finiteAmount(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func displayUnit(preferredUnits: String?, feeds: [JackFeedEvent], locale: Locale) -> VolumeUnit {
        if let parsed = VolumeUnit.parse(preferredUnits) {
            return parsed
        }
        if let latest = feeds.reversed().compactMap(\.bottleUnit).first {
            return latest
        }
        if locale.measurementSystem == .us {
            return .oz
        }
        return .ml
    }
}

/// One week's averaged feed/sleep pace, for the Premium "Compare with last
/// 4 weeks" trend.
struct WeeklyPatternTrendWeek: Identifiable, Equatable, Sendable {
    var weekStart: Date
    var averageFeedsPerDay: Double
    var averageSleepHoursPerDay: Double

    var id: Date { weekStart }

    /// The last 4 non-overlapping 7-day weeks ending today, oldest first —
    /// week 0 is the same 7 days `WeeklyPatternsData.make` builds.
    static func trend(feeds: [JackFeedEvent], sleeps: [JackSleepEvent], now: Date, calendar: Calendar) -> [WeeklyPatternTrendWeek] {
        let today = calendar.startOfDay(for: now)
        var weeks: [WeeklyPatternTrendWeek] = []
        for weekIndex in (0...3).reversed() {
            let daysBack = weekIndex * Entitlements.freeHistoryDays
            guard let start = calendar.date(byAdding: .day, value: -(Entitlements.freeHistoryDays - 1 + daysBack), to: today),
                  let end = calendar.date(byAdding: .day, value: -daysBack + 1, to: today) else { continue }
            let window = DateInterval(start: start, end: end)
            let weekFeeds = feeds.filter { window.contains($0.start) }
            let weekSleeps = sleeps.filter { window.contains($0.start) }
            let totalSleepHours = weekSleeps.reduce(0.0) { $0 + $1.durationSeconds / 3600 }
            weeks.append(
                WeeklyPatternTrendWeek(
                    weekStart: start,
                    averageFeedsPerDay: Double(weekFeeds.filter(\.countsTowardFeedTally).count) / Double(Entitlements.freeHistoryDays),
                    averageSleepHoursPerDay: totalSleepHours / Double(Entitlements.freeHistoryDays)
                )
            )
        }
        return weeks
    }
}
