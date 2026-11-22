import Foundation

/// Pure stats behind Settings > Notifications > Engagement's "Streaks &
/// weekly wins" toggle. Non-guilt by design: a day with no activity is
/// never called out as "missed" or "broken" — it just doesn't add to the
/// count. "Activity" is any day with at least one baby log (feed, diaper,
/// or sleep) from `JackNativeLogStore`, or a completed to-do.
struct EngagementStreaksData: Equatable {
    var currentStreak: Int
    var bestStreak: Int
    var daysActiveThisWeek: Int
    var todosDoneThisWeek: Int
    var logsThisWeek: Int

    var hasAnyWins: Bool {
        currentStreak > 0 || daysActiveThisWeek > 0 || todosDoneThisWeek > 0 || logsThisWeek > 0
    }

    /// Only worth a chip once it's an actual streak, not just "today."
    var streakChipText: String? {
        guard currentStreak >= 2 else { return nil }
        return "\(currentStreak)-day logging streak"
    }

    var daysActiveLine: String? {
        guard daysActiveThisWeek > 0 else { return nil }
        return "\(daysActiveThisWeek) day\(daysActiveThisWeek == 1 ? "" : "s") logged this week"
    }

    var todosDoneLine: String? {
        guard todosDoneThisWeek > 0 else { return nil }
        return "\(todosDoneThisWeek) to-do\(todosDoneThisWeek == 1 ? "" : "s") done"
    }

    var logsLine: String? {
        guard logsThisWeek > 0 else { return nil }
        return "\(logsThisWeek) log\(logsThisWeek == 1 ? "" : "s") this week"
    }
}

enum EngagementStreaks {
    /// The half-open week (`[start, end)`) containing `now`, starting on
    /// `calendar.firstWeekday` — matches whatever day the locale treats as
    /// the start of the week, rather than a trailing 7 days like
    /// `WeeklySummaryPeriod.pastWeek`.
    static func currentWeek(containing now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today)
        let daysSinceWeekStart = (weekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -daysSinceWeekStart, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        return DateInterval(start: start, end: end)
    }

    /// Distinct calendar days touched by any log or completed to-do — a day
    /// with several logs still counts once.
    static func activeDays(logDates: [Date], completionDates: [Date], calendar: Calendar) -> Set<Date> {
        var days = Set<Date>()
        for date in logDates {
            days.insert(calendar.startOfDay(for: date))
        }
        for date in completionDates {
            days.insert(calendar.startOfDay(for: date))
        }
        return days
    }

    /// Consecutive active days ending today, or — if today has no activity
    /// yet — ending yesterday, so the streak reads as still "alive" rather
    /// than broken just because today isn't over. Zero only once yesterday
    /// wasn't active either.
    static func currentStreak(activeDays: Set<Date>, now: Date, calendar: Calendar) -> Int {
        let today = calendar.startOfDay(for: now)
        var day = today
        if !activeDays.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }
            day = yesterday
        }
        guard activeDays.contains(day) else { return 0 }
        var count = 0
        while activeDays.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    /// Longest run of consecutive active days across all known history.
    static func bestStreak(activeDays: Set<Date>, calendar: Calendar) -> Int {
        guard !activeDays.isEmpty else { return 0 }
        var best = 0
        var current = 0
        var previousDay: Date?
        for day in activeDays.sorted() {
            if let previousDay, calendar.date(byAdding: .day, value: 1, to: previousDay) == day {
                current += 1
            } else {
                current = 1
            }
            best = max(best, current)
            previousDay = day
        }
        return best
    }

    static func make(
        feedDates: [Date],
        diaperDates: [Date],
        sleepDates: [Date],
        completedTodoDates: [Date],
        now: Date,
        calendar: Calendar
    ) -> EngagementStreaksData {
        let logDates = feedDates + diaperDates + sleepDates
        let days = activeDays(logDates: logDates, completionDates: completedTodoDates, calendar: calendar)
        let week = currentWeek(containing: now, calendar: calendar)
        return EngagementStreaksData(
            currentStreak: currentStreak(activeDays: days, now: now, calendar: calendar),
            bestStreak: bestStreak(activeDays: days, calendar: calendar),
            daysActiveThisWeek: days.filter { week.containsHalfOpen($0) }.count,
            todosDoneThisWeek: completedTodoDates.filter { week.containsHalfOpen($0) }.count,
            logsThisWeek: logDates.filter { week.containsHalfOpen($0) }.count
        )
    }

    /// Reads every kid's native log and completed to-dos, then builds the
    /// stats the same way regardless of call site (Home card, Week in
    /// Review, Sunday reset). The first kid's events come from `JackStore`
    /// (see `FamilyProfileStore.isFirstKid`); every other kid's come from
    /// `JackNativeLogStore`, so a two-kid family's wins count both kids.
    @MainActor
    static func load(
        reminders: ReminderStore,
        jack: JackStore,
        nativeLog: JackNativeLogStore,
        familyProfile: FamilyProfileStore,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> EngagementStreaksData {
        var feedDates = jack.feedEvents.map(\.start)
        var diaperDates = jack.diaperEvents.map(\.start)
        var sleepDates = jack.sleepEvents.map(\.start)
        for kidID in otherKidIDs(allKidIDs: familyProfile.profile?.kids.map(\.id) ?? [], firstKidID: familyProfile.firstKidID) {
            feedDates += nativeLog.feedEvents(forKidID: kidID).map(\.start)
            diaperDates += nativeLog.diaperEvents(forKidID: kidID).map(\.start)
            sleepDates += nativeLog.sleepEvents(forKidID: kidID).map(\.start)
        }
        return make(
            feedDates: feedDates,
            diaperDates: diaperDates,
            sleepDates: sleepDates,
            completedTodoDates: reminders.todos.filter(\.isCompleted).compactMap(\.completionDate),
            now: now,
            calendar: calendar
        )
    }

    /// Every kid except the first one (whose logs `JackStore` already
    /// carries), de-duplicated and in profile order.
    static func otherKidIDs(allKidIDs: [String], firstKidID: String?) -> [String] {
        var seen = Set<String>()
        return allKidIDs.filter { id in
            guard id != firstKidID, !seen.contains(id) else { return false }
            seen.insert(id)
            return true
        }
    }
}
