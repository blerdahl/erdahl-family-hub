import Foundation

/// Stats for the "Week in review" sheet and its Sunday notification. All
/// fields are display-ready strings/counts so the same values can be baked
/// into the notification body and shown in the sheet.
struct AdultCompletionCount: Equatable, Identifiable {
    var id: String
    var name: String
    var count: Int
}

/// One event in the digest's "Next week" list, mapped from `CalendarEventItem`
/// so the pure summary struct stays free of SwiftUI/EventKit types and easy
/// to unit test.
struct DigestUpcomingEvent: Equatable, Identifiable {
    var id: String
    var title: String
    var dayLabel: String
}

struct WeeklySummaryData: Equatable {
    var weekRangeText: String
    var completedByAdult: [AdultCompletionCount]
    var feedingAverageText: String?
    var feedingTrendText: String?
    var feedingTrendDirection: JackTrendDirection?
    var feedCountText: String? = nil
    var sleepTotalText: String?
    var sleepTrendText: String?
    var sleepTrendDirection: JackTrendDirection?
    var sleepAverageText: String? = nil
    var diaperCountText: String? = nil
    var groceriesCompletedCount: Int = 0
    var upcomingEvents: [DigestUpcomingEvent] = []
    var dueNextWeekCount: Int

    var hasJackData: Bool { feedingAverageText != nil || sleepTotalText != nil }
    /// Every to-do completed this week, including ones with no assignee.
    /// `completedByAdult` is only the per-person breakdown and would miss
    /// those, so the Sunday review's "To-dos done" count used to read 0
    /// for a household that doesn't assign work, or when no adults are set.
    var todosCompletedTotal: Int = 0
}

/// `DateInterval.contains(_:)` is closed at both ends, so a date exactly at
/// `end` matches both this interval and whatever adjacent interval starts
/// there (`pastWeek.end == nextWeek.start`). Weeks are meant to be half-open
/// (`[start, end)`) so a boundary instant belongs to exactly one week.
extension DateInterval {
    func containsHalfOpen(_ date: Date) -> Bool {
        date >= start && date < end
    }
}

/// The trailing week ending today, and the week after today. The notification
/// always fires Sunday evening, so "this week" reads as the 7 days just lived
/// rather than a calendar week that depends on the locale's first weekday.
enum WeeklySummaryPeriod {
    static func pastWeek(endingAt now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        return DateInterval(start: start, end: tomorrow)
    }

    static func priorWeek(before week: DateInterval, calendar: Calendar) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: -7, to: week.start) ?? week.start
        return DateInterval(start: start, end: week.start)
    }

    static func nextWeek(after now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 8, to: today) ?? today
        return DateInterval(start: start, end: end)
    }
}

enum WeeklySummary {
    static func make(
        todos: [ReminderItem],
        groceryItems: [ReminderItem] = [],
        pastWeek: DateInterval,
        nextWeek: DateInterval,
        nextWeekEventCount: Int,
        upcomingEvents: [DigestUpcomingEvent] = [],
        currentLog: JackPeriodLog,
        priorLog: JackPeriodLog,
        calendar: Calendar,
        adults: [FamilyAdultProfile],
        milkUnit: VolumeUnit? = nil,
        locale: Locale = .current
    ) -> WeeklySummaryData {
        let completed = todos.filter { item in
            guard item.isCompleted, let date = item.completionDate else { return false }
            return pastWeek.containsHalfOpen(date)
        }
        let completedByAdult = adults.map { adult in
            AdultCompletionCount(
                id: adult.id,
                name: adult.name,
                count: completed.filter { $0.assignee?.rawValue == adult.id }.count
            )
        }

        let dueNextWeekTodos = todos.filter { item in
            guard !item.isCompleted, let due = item.dueDate else { return false }
            return nextWeek.containsHalfOpen(due)
        }.count

        let groceriesCompletedCount = groceryItems.filter { item in
            guard item.isCompleted, let date = item.completionDate else { return false }
            return pastWeek.containsHalfOpen(date)
        }.count

        let unit = milkUnit ?? displayUnit(feeds: currentLog.feeds, locale: locale)
        let feeding = feedingSummary(current: currentLog, prior: priorLog, pastWeek: pastWeek, calendar: calendar, unit: unit)
        let sleep = sleepSummary(current: currentLog, prior: priorLog, pastWeek: pastWeek, calendar: calendar)

        return WeeklySummaryData(
            weekRangeText: dateRangeText(pastWeek, calendar: calendar),
            completedByAdult: completedByAdult,
            feedingAverageText: feeding?.averageText,
            feedingTrendText: feeding?.trendText,
            feedingTrendDirection: feeding?.direction,
            feedCountText: feedCountLabel(currentLog.feeds.filter(\.countsTowardFeedTally).count),
            sleepTotalText: sleep?.totalText,
            sleepTrendText: sleep?.trendText,
            sleepTrendDirection: sleep?.direction,
            sleepAverageText: sleepAverageText(current: currentLog, pastWeek: pastWeek, calendar: calendar),
            diaperCountText: diaperCountLabel(currentLog.diapers.filter { $0.kind != .dry }.count),
            groceriesCompletedCount: groceriesCompletedCount,
            upcomingEvents: upcomingEvents,
            dueNextWeekCount: dueNextWeekTodos + nextWeekEventCount,
            todosCompletedTotal: completed.count
        )
    }

    /// Fetches this week's and last week's native feed/sleep/diaper logs and
    /// the next week's events, then builds the summary. Used both when the
    /// notification is scheduled and when the review sheet opens, so the two
    /// always agree on how the numbers are computed.
    @MainActor
    static func load(
        reminders: ReminderStore,
        schedule: CalendarStore,
        jack: JackStore,
        adults: [FamilyAdultProfile],
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> WeeklySummaryData {
        let pastWeek = WeeklySummaryPeriod.pastWeek(endingAt: now, calendar: calendar)
        let priorWeek = WeeklySummaryPeriod.priorWeek(before: pastWeek, calendar: calendar)
        let nextWeek = WeeklySummaryPeriod.nextWeek(after: now, calendar: calendar)

        let currentLog = jack.nativeLog(for: pastWeek)
        let priorLog = jack.nativeLog(for: priorWeek)

        let nextWeekEvents = schedule.access == .granted ? schedule.eventsForAsk(in: nextWeek) : []
        let upcomingEvents = nextWeekEvents.prefix(5).map { event in
            DigestUpcomingEvent(
                id: event.id,
                title: event.displayTitle,
                dayLabel: upcomingDayLabel(event, calendar: calendar)
            )
        }

        return make(
            todos: reminders.todos,
            groceryItems: reminders.groceryItems,
            pastWeek: pastWeek,
            nextWeek: nextWeek,
            nextWeekEventCount: nextWeekEvents.count,
            upcomingEvents: Array(upcomingEvents),
            currentLog: currentLog,
            priorLog: priorLog,
            calendar: calendar,
            adults: adults,
            milkUnit: jack.dashboard?.milkUnit,
            locale: calendar.locale ?? .current
        )
    }

    private static func feedCountLabel(_ count: Int) -> String {
        "\(count) feed\(count == 1 ? "" : "s") this week"
    }

    private static func diaperCountLabel(_ count: Int) -> String {
        "\(count) diaper\(count == 1 ? "" : "s") this week"
    }

    /// Mean minutes across only the completed days (not today) that actually
    /// logged sleep — not a flat `/ 7`, so a sparse or just-started week
    /// doesn't read as a near-zero average.
    private static func sleepAverageText(current: JackPeriodLog, pastWeek: DateInterval, calendar: Calendar) -> String? {
        let completed = completedSleeps(current, pastWeek: pastWeek, calendar: calendar)
        guard !completed.isEmpty else { return nil }
        let totalMinutes = completed.reduce(0.0) { $0 + $1.durationSeconds / 60 }
        let loggedDays = Set(completed.map { calendar.startOfDay(for: $0.start) }).count
        guard loggedDays > 0 else { return nil }
        return "\(durationLabel(totalMinutes / Double(loggedDays))) per day"
    }

    /// The start of "today" within `pastWeek` — the trailing day of the
    /// half-open window is always still in progress, so it's excluded from
    /// completed-day averages and week-over-week comparisons.
    private static func todayStart(in pastWeek: DateInterval, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -1, to: pastWeek.end) ?? pastWeek.end
    }

    private static func completedSleeps(_ log: JackPeriodLog, pastWeek: DateInterval, calendar: Calendar) -> [JackSleepEvent] {
        let today = todayStart(in: pastWeek, calendar: calendar)
        return log.sleeps.filter { $0.start < today }
    }

    private static func upcomingDayLabel(_ event: CalendarEventItem, calendar: Calendar) -> String {
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.setLocalizedDateFormatFromTemplate("EEE")
        let day = dayFormatter.string(from: event.start)
        guard !event.isAllDay else { return "\(day) · All day" }
        let timeFormatter = DateFormatter()
        timeFormatter.calendar = calendar
        timeFormatter.timeZone = calendar.timeZone
        // Follows the phone's 12/24-hour setting like every other time label.
        timeFormatter.setLocalizedDateFormatFromTemplate("jmm")
        return "\(day) \(timeFormatter.string(from: event.start))"
    }

    /// Mean bottle total/day, in `unit`, across only the completed days
    /// (not today) that actually logged a bottle amount. The prior week is
    /// already fully in the past, so every day there counts the same way.
    private static func feedingSummary(
        current: JackPeriodLog,
        prior: JackPeriodLog,
        pastWeek: DateInterval,
        calendar: Calendar,
        unit: VolumeUnit
    ) -> (averageText: String, trendText: String?, direction: JackTrendDirection)? {
        let today = todayStart(in: pastWeek, calendar: calendar)
        let completedFeeds = current.feeds.filter { $0.start < today }
        let dailyTotals = bottleTotalsByDay(completedFeeds, unit: unit, calendar: calendar)
        guard !dailyTotals.isEmpty else { return nil }
        let currentAverage = dailyTotals.values.reduce(0, +) / Double(dailyTotals.count)
        let averageText = "\(VolumeText.string(currentAverage, unit: unit, maximumFractionDigits: 1))/day"

        let priorDailyTotals = bottleTotalsByDay(prior.feeds, unit: unit, calendar: calendar)
        guard !priorDailyTotals.isEmpty else {
            return (averageText, nil, trendDirection(recent: currentAverage, earlier: 0))
        }
        let priorAverage = priorDailyTotals.values.reduce(0, +) / Double(priorDailyTotals.count)
        return (
            averageText,
            "vs \(VolumeText.string(priorAverage, unit: unit, maximumFractionDigits: 1))/day last week",
            trendDirection(recent: currentAverage, earlier: priorAverage)
        )
    }

    /// The latest bottle's unit this week, else the locale's default — the
    /// same fallback order `JackDashboardData`/`JackMonthlyRecap` use.
    private static func displayUnit(feeds: [JackFeedEvent], locale: Locale) -> VolumeUnit {
        if let latest = feeds.sorted(by: { $0.start < $1.start }).reversed().compactMap(\.bottleUnit).first {
            return latest
        }
        return locale.measurementSystem == .us ? .oz : .ml
    }

    /// Totals only the completed days (not today) so a partial current week
    /// isn't compared against the prior week's full 7 days.
    private static func sleepSummary(
        current: JackPeriodLog,
        prior: JackPeriodLog,
        pastWeek: DateInterval,
        calendar: Calendar
    ) -> (totalText: String, trendText: String?, direction: JackTrendDirection)? {
        let completed = completedSleeps(current, pastWeek: pastWeek, calendar: calendar)
        guard !completed.isEmpty else { return nil }
        let currentMinutes = completed.reduce(0.0) { $0 + $1.durationSeconds / 60 }
        let totalText = "\(durationLabel(currentMinutes)) this week"
        let priorMinutes = prior.sleeps.reduce(0.0) { $0 + $1.durationSeconds / 60 }
        return (
            totalText,
            "vs \(durationLabel(priorMinutes)) last week",
            trendDirection(recent: currentMinutes, earlier: priorMinutes)
        )
    }

    private static func bottleTotalsByDay(_ feeds: [JackFeedEvent], unit: VolumeUnit, calendar: Calendar) -> [Date: Double] {
        var totals: [Date: Double] = [:]
        for feed in feeds where feed.kind == .bottle {
            guard let amount = feed.bottleAmount, amount.isFinite, amount >= 0, let source = feed.bottleUnit else { continue }
            let day = calendar.startOfDay(for: feed.start)
            totals[day, default: 0] += unit.amount(amount, convertedFrom: source)
        }
        return totals
    }

    /// A flat 15% band keeps ordinary noise from flipping the arrow, matching `JackInsightsData`.
    private static func trendDirection(recent: Double, earlier: Double) -> JackTrendDirection {
        guard earlier > 0.01 else {
            return recent > 0.01 ? .up : .flat
        }
        let change = (recent - earlier) / earlier
        if change >= 0.15 { return .up }
        if change <= -0.15 { return .down }
        return .flat
    }

    private static func durationLabel(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let hours = total / 60
        let remain = total % 60
        if hours == 0 { return "\(remain)m" }
        if remain == 0 { return "\(hours)h" }
        return "\(hours)h \(remain)m"
    }

    private static func dateRangeText(_ interval: DateInterval, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        return "\(formatter.string(from: interval.start)) – \(formatter.string(from: lastDay))"
    }
}

/// Builds the `PlannedAlert` for the Sunday evening notification from an
/// already-computed summary. Defaults to 6 PM; `SettingsNotificationsView`
/// lets the time be customized, stored in `HubSettings`.
enum WeeklySummaryPlan {
    static let weekday = 1 // Sunday
    static let hour = 18
    static let minute = 0

    static func make(
        summary: WeeklySummaryData,
        now: Date,
        hour: Int = WeeklySummaryPlan.hour,
        minute: Int = WeeklySummaryPlan.minute,
        timeZone: TimeZone = .current
    ) -> PlannedAlert? {
        guard let fireDate = TaskNotificationPlan.nextWeeklyDate(
            after: now,
            weekday: weekday,
            hour: hour,
            minute: minute,
            timeZone: timeZone
        ) else {
            return nil
        }
        return PlannedAlert(
            id: TaskNotificationPlan.weeklySummaryID,
            title: "Sunday digest",
            body: body(summary),
            fireDate: fireDate,
            repeatsDaily: true,
            hour: hour,
            minute: minute,
            weekday: weekday,
            timeZoneIdentifier: timeZone.identifier,
            threadIdentifier: TaskNotificationPlan.weeklySummaryID
        )
    }

    private static func body(_ summary: WeeklySummaryData) -> String {
        var lines: [String] = []
        if !summary.completedByAdult.isEmpty {
            lines.append(summary.completedByAdult.map { "\($0.name): \($0.count) done" }.joined(separator: " · "))
        }
        if summary.groceriesCompletedCount > 0 {
            lines.append(summary.groceriesCompletedCount == 1 ? "1 grocery item done" : "\(summary.groceriesCompletedCount) grocery items done")
        }
        if let feeding = summary.feedingAverageText {
            lines.append(summary.feedingTrendText.map { "Feeding: \(feeding) (\($0))" } ?? "Feeding: \(feeding)")
        }
        if let sleep = summary.sleepTotalText {
            lines.append(summary.sleepTrendText.map { "Sleep: \(sleep) (\($0))" } ?? "Sleep: \(sleep)")
        }
        lines.append(summary.dueNextWeekCount == 1 ? "1 due next week" : "\(summary.dueNextWeekCount) due next week")
        return lines.joined(separator: "\n")
    }
}

/// Plain-text version of the digest for `ShareLink` — more complete than the
/// notification body since there's no length pressure once someone actually
/// opens Messages or Mail with it.
enum WeeklySummaryShareText {
    static func make(_ summary: WeeklySummaryData, childName: String) -> String {
        var lines: [String] = ["Sunday digest · \(summary.weekRangeText)", ""]

        if !summary.completedByAdult.isEmpty {
            lines.append("To-dos completed:")
            for row in summary.completedByAdult {
                lines.append("  \(row.name): \(row.count)")
            }
            lines.append("")
        }
        if summary.groceriesCompletedCount > 0 {
            lines.append(summary.groceriesCompletedCount == 1 ? "Groceries: 1 item checked off" : "Groceries: \(summary.groceriesCompletedCount) items checked off")
            lines.append("")
        }
        if summary.hasJackData {
            lines.append("\(childName) this week:")
            if let feedCountText = summary.feedCountText {
                lines.append("  \(feedCountText)")
            }
            if let feeding = summary.feedingAverageText {
                lines.append("  Feeding: \(feeding)")
            }
            if let sleep = summary.sleepTotalText {
                lines.append("  Sleep: \(sleep)")
            }
            if let sleepAverage = summary.sleepAverageText {
                lines.append("  Sleep average: \(sleepAverage)")
            }
            if let diaperCountText = summary.diaperCountText {
                lines.append("  \(diaperCountText)")
            }
            lines.append("")
        }
        if !summary.upcomingEvents.isEmpty {
            lines.append("Next week:")
            for event in summary.upcomingEvents {
                lines.append("  \(event.dayLabel) · \(event.title)")
            }
        } else {
            lines.append(summary.dueNextWeekCount == 1 ? "1 due next week" : "\(summary.dueNextWeekCount) due next week")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
