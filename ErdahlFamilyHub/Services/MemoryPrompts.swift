import Foundation

/// One past moment that lands on today's date, for the Kids tab's
/// "On this day" row.
struct OnThisDayMatch: Equatable, Identifiable {
    var id: String
    var date: Date
    /// Whole months between `date` and today (12 = one year).
    var monthsAgo: Int

    var label: String { OnThisDay.label(monthsAgo: monthsAgo) }
}

/// "On this day" matching for memories and milestones. Pure, so the
/// month-end rules are unit-testable: an entry on the 31st matches the last
/// day of a shorter month (Jan 31 -> Feb 28/29, Apr 30, ...).
enum OnThisDay {
    static func label(monthsAgo: Int) -> String {
        if monthsAgo > 0, monthsAgo % 12 == 0 {
            let years = monthsAgo / 12
            return years == 1 ? "1 year ago today" : "\(years) years ago today"
        }
        return monthsAgo == 1 ? "1 month ago today" : "\(monthsAgo) months ago today"
    }

    /// Whether `date` falls on the same day of the month as `today`, using
    /// the month-end rule above. Same calendar month never counts.
    static func monthsAgo(from date: Date, to today: Date, calendar: Calendar) -> Int? {
        let start = calendar.startOfDay(for: date)
        let end = calendar.startOfDay(for: today)
        guard start < end else { return nil }
        let dayOfDate = calendar.component(.day, from: start)
        let dayOfToday = calendar.component(.day, from: end)
        let lastDayThisMonth = calendar.range(of: .day, in: .month, for: end)?.count ?? dayOfToday
        let sameDay = dayOfDate == dayOfToday
            || (dayOfToday == lastDayThisMonth && dayOfDate > lastDayThisMonth)
        guard sameDay else { return nil }
        let startMonth = calendar.component(.year, from: start) * 12 + calendar.component(.month, from: start)
        let endMonth = calendar.component(.year, from: end) * 12 + calendar.component(.month, from: end)
        let months = endMonth - startMonth
        return months >= 1 ? months : nil
    }

    static func matches(_ items: [(id: String, date: Date)], today: Date, calendar: Calendar) -> [OnThisDayMatch] {
        items
            .compactMap { item -> OnThisDayMatch? in
                guard let months = monthsAgo(from: item.date, to: today, calendar: calendar) else { return nil }
                return OnThisDayMatch(id: item.id, date: item.date, monthsAgo: months)
            }
            .sorted { $0.monthsAgo < $1.monthsAgo }
    }
}

/// Monthly-birthday photo prompts ("Add a photo for 4 months?") and the
/// one notification for the next monthly birthday.
enum MonthlyBirthday {
    static let notificationID = "memory-monthly-birthday"
    static let notificationHour = 9
    /// Up to this many months, every monthly birthday gets a prompt; after
    /// that only whole years do.
    static let monthlyPromptLimit = 24

    /// Months old today when today is a monthly birthday (same month-end
    /// rule as `OnThisDay`), else nil.
    static func monthsOldToday(birthDate: Date, today: Date, calendar: Calendar) -> Int? {
        OnThisDay.monthsAgo(from: birthDate, to: today, calendar: calendar)
    }

    static func shouldPrompt(months: Int) -> Bool {
        guard months >= 1 else { return false }
        return months <= monthlyPromptLimit || months % 12 == 0
    }

    static func ageLabel(months: Int) -> String {
        if months % 12 == 0 {
            let years = months / 12
            return years == 1 ? "1 year" : "\(years) years"
        }
        return months == 1 ? "1 month" : "\(months) months"
    }

    /// The next monthly birthday strictly after `now`'s day that gets a
    /// prompt, at `notificationHour`, with its age in months.
    static func next(birthDate: Date, after now: Date, calendar: Calendar) -> (date: Date, months: Int)? {
        let birthDay = calendar.startOfDay(for: birthDate)
        let today = calendar.startOfDay(for: now)
        let startMonth = calendar.component(.year, from: birthDay) * 12 + calendar.component(.month, from: birthDay)
        let todayMonth = calendar.component(.year, from: today) * 12 + calendar.component(.month, from: today)
        var months = max(1, todayMonth - startMonth)
        // Look at most a few years ahead for the next prompted age.
        for _ in 0..<60 {
            if shouldPrompt(months: months),
               let day = calendar.date(byAdding: .month, value: months, to: birthDay),
               let fire = calendar.date(bySettingHour: notificationHour, minute: 0, second: 0, of: day),
               fire > now {
                return (fire, months)
            }
            months += 1
        }
        return nil
    }

    /// Stable memory id for a monthly-birthday photo, so tapping the prompt
    /// twice never creates two memories.
    static func memoryID(kidID: String, months: Int) -> String {
        "age-\(kidID)-\(months)"
    }
}
