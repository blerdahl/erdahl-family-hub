import Foundation

/// A feed/diaper/sleep/pump log for an arbitrary date window — used for the
/// monthly recap's and Sunday digest's averages. Always built from
/// BrightDoor's own native log (see `JackStore.nativeLog(for:)`).
struct JackPeriodLog: Equatable, Sendable {
    var feeds: [JackFeedEvent]
    var diapers: [JackDiaperEvent]
    var pumps: [JackPumpEvent]
    var sleeps: [JackSleepEvent]
    var skippedRecords: Int
}

struct JackMonthlyRecapMilestone: Identifiable, Equatable {
    var id: String
    var title: String
    var dateLabel: String
    var value: String
    var note: String
    var hasPhoto: Bool
}

struct JackMonthlyRecapMemory: Identifiable, Equatable {
    var id: String
    var title: String
    var dateLabel: String
    var note: String
    var hasPhoto: Bool

    /// Where `MilestonePhotoStore` keeps this memory's photo, if any.
    var photoKey: String { JackMemoryPhotoKey.make(for: id) }
}

/// One photo shown in a monthly recap's combined grid, regardless of
/// whether it came from a milestone or a "firsts & memories" entry.
struct JackMonthlyRecapPhoto: Identifiable, Equatable {
    var id: String
    var key: String
    var title: String
}

struct JackMonthlyRecapAverages: Equatable {
    var feedsPerDayText: String?
    var milkPerDayText: String?
    var sleepPerDayText: String?
    var diapersPerDayText: String?

    var isEmpty: Bool {
        feedsPerDayText == nil && milkPerDayText == nil && sleepPerDayText == nil && diapersPerDayText == nil
    }
}

/// "{Name} at N months" recap for the Kids tab: milestones and milestone
/// photos logged within that month of life, plus feeding/sleep averages
/// from the native log for that same date range.
struct JackMonthlyRecap: Identifiable, Equatable {
    var monthNumber: Int
    var interval: DateInterval
    var dateRangeText: String
    var milestones: [JackMonthlyRecapMilestone]
    var memories: [JackMonthlyRecapMemory]
    var averages: JackMonthlyRecapAverages

    var id: Int { monthNumber }

    func title(childName: String) -> String {
        let trimmed = childName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Child" : trimmed
        return "\(name) at \(monthNumber) month\(monthNumber == 1 ? "" : "s")"
    }
    var photoMilestones: [JackMonthlyRecapMilestone] { milestones.filter(\.hasPhoto) }
    var photoMemories: [JackMonthlyRecapMemory] { memories.filter(\.hasPhoto) }

    /// Milestone and memory photos merged into one list for the recap's
    /// combined photo grid.
    var photoItems: [JackMonthlyRecapPhoto] {
        photoMilestones.map { JackMonthlyRecapPhoto(id: $0.id, key: $0.id, title: $0.title) }
            + photoMemories.map { JackMonthlyRecapPhoto(id: $0.id, key: $0.photoKey, title: $0.title) }
    }

    /// `log` is nil when the native log hasn't loaded for this window yet,
    /// in which case the averages are left blank rather than guessed at.
    static func make(
        monthNumber: Int,
        interval: DateInterval,
        milestoneEntries: [MilestoneEntry],
        memoryEntries: [MemoryEntry],
        hasPhoto: (String) -> Bool,
        log: JackPeriodLog?,
        calendar: Calendar,
        preferredUnits: String?,
        locale: Locale
    ) -> JackMonthlyRecap {
        let milestones = milestoneEntries
            .filter { interval.contains($0.date) }
            .sorted { $0.date < $1.date }
            .map { entry in
                JackMonthlyRecapMilestone(
                    id: entry.id,
                    title: entry.kind.title,
                    dateLabel: entry.dateLabel,
                    value: entry.value.isEmpty ? entry.kind.title : entry.value,
                    note: entry.note,
                    hasPhoto: hasPhoto(entry.id)
                )
            }
        let memories = memoryEntries
            .filter { interval.contains($0.date) }
            .sorted { $0.date < $1.date }
            .map { entry in
                JackMonthlyRecapMemory(
                    id: entry.id,
                    title: entry.title,
                    dateLabel: entry.dateLabel,
                    note: entry.note,
                    hasPhoto: hasPhoto(JackMemoryPhotoKey.make(for: entry.id))
                )
            }
        return JackMonthlyRecap(
            monthNumber: monthNumber,
            interval: interval,
            dateRangeText: dateRangeText(interval, calendar: calendar),
            milestones: milestones,
            memories: memories,
            averages: averages(
                log: log,
                interval: interval,
                calendar: calendar,
                preferredUnits: preferredUnits,
                locale: locale
            )
        )
    }

    private static func averages(
        log: JackPeriodLog?,
        interval: DateInterval,
        calendar: Calendar,
        preferredUnits: String?,
        locale: Locale
    ) -> JackMonthlyRecapAverages {
        guard let log else {
            return JackMonthlyRecapAverages(feedsPerDayText: nil, milkPerDayText: nil, sleepPerDayText: nil, diapersPerDayText: nil)
        }
        let days = max(1, calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 30)
        let dayCount = Double(days)

        let unit = displayUnit(preferredUnits: preferredUnits, feeds: log.feeds, locale: locale)
        var milkTotal = 0.0
        var sawMilk = false
        for feed in log.feeds where feed.kind == .bottle {
            guard let amount = feed.bottleAmount, amount.isFinite, amount >= 0, let source = feed.bottleUnit else { continue }
            milkTotal += unit.amount(amount, convertedFrom: source)
            sawMilk = true
        }
        let sleepMinutesTotal = log.sleeps.reduce(0.0) { $0 + $1.durationSeconds / 60 }

        let countedFeeds = log.feeds.filter(\.countsTowardFeedTally)
        // Matches the dashboard's `diaperCount` — wet + dirty + both, not
        // counting dry checks as a diaper change.
        let countedDiapers = log.diapers.filter { $0.kind != .dry }
        return JackMonthlyRecapAverages(
            feedsPerDayText: countedFeeds.isEmpty ? nil : "\(oneDecimal(Double(countedFeeds.count) / dayCount))/day",
            milkPerDayText: sawMilk ? "\(VolumeText.string(milkTotal / dayCount, unit: unit, maximumFractionDigits: 1))/day" : nil,
            sleepPerDayText: log.sleeps.isEmpty ? nil : "\(durationLabel(sleepMinutesTotal / dayCount))/day",
            diapersPerDayText: countedDiapers.isEmpty ? nil : "\(oneDecimal(Double(countedDiapers.count) / dayCount))/day"
        )
    }

    private static func displayUnit(preferredUnits: String?, feeds: [JackFeedEvent], locale: Locale) -> VolumeUnit {
        if let parsed = VolumeUnit.parse(preferredUnits) { return parsed }
        if let latest = feeds.reversed().compactMap(\.bottleUnit).first { return latest }
        return locale.measurementSystem == .us ? .oz : .ml
    }

    private static func oneDecimal(_ value: Double) -> String {
        String(format: "%.1f", value)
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

/// Month-of-life boundaries measured from the birthdate: month 1 runs from
/// the birthdate to one calendar month later, month 2 from there to two
/// calendar months later, and so on.
enum JackMonthlyRecapCalendar {
    static func boundary(birthdate: Date, monthsAfterBirth: Int, calendar: Calendar) -> Date? {
        calendar.date(byAdding: .month, value: monthsAfterBirth, to: birthdate)
    }

    /// The highest month number whose boundary has already passed, so the
    /// recap only appears once that month is fully in the past. `0` means
    /// the child hasn't crossed a first month birthday yet.
    static func latestCompletedMonth(birthdate: Date, now: Date, calendar: Calendar) -> Int {
        var month = 0
        while let next = boundary(birthdate: birthdate, monthsAfterBirth: month + 1, calendar: calendar), next <= now {
            month += 1
        }
        return month
    }

    static func interval(forMonth monthNumber: Int, birthdate: Date, calendar: Calendar) -> DateInterval? {
        guard monthNumber >= 1,
              let start = boundary(birthdate: birthdate, monthsAfterBirth: monthNumber - 1, calendar: calendar),
              let end = boundary(birthdate: birthdate, monthsAfterBirth: monthNumber, calendar: calendar),
              end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}
