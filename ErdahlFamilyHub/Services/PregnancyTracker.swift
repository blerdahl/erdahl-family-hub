import Foundation

/// One point-in-time read of an expected baby's progress, derived purely
/// from the due date and "now" — nothing here is stored.
struct PregnancyProgress: Equatable {
    /// 0 at the very start of the 40-week range, 40 at (or past) the due date.
    var week: Int
    /// 1, 2, or 3.
    var trimester: Int
    /// Positive while still expected, 0 on the due date, negative when overdue.
    var daysToGo: Int
    /// A short, neutral, non-medical size/development note for `week`.
    var note: String
}

/// Week-by-week math for an expected baby, counting the standard 280-day
/// (40-week) range from due date backward — see `FamilyPregnancy`. Pure and
/// clamped so a due date far in the future or well in the past never
/// produces a week outside 0...40.
enum PregnancyTracker {
    static let totalDays = 280
    static let totalWeeks = 40

    static func progress(dueDate: Date, now: Date = Date(), calendar: Calendar = .current) -> PregnancyProgress {
        let today = calendar.startOfDay(for: now)
        let due = calendar.startOfDay(for: dueDate)
        let daysToGo = calendar.dateComponents([.day], from: today, to: due).day ?? 0
        let daysElapsed = totalDays - daysToGo
        let clampedDaysElapsed = min(max(daysElapsed, 0), totalDays)
        let week = min(max(clampedDaysElapsed / 7, 0), totalWeeks)
        return PregnancyProgress(
            week: week,
            trimester: trimester(forWeek: week),
            daysToGo: daysToGo,
            note: weeklyNote(forWeek: week)
        )
    }

    /// Weeks 1–13 are the first trimester, 14–27 the second, 28–40 the third.
    static func trimester(forWeek week: Int) -> Int {
        if week < 14 { return 1 }
        if week < 28 { return 2 }
        return 3
    }

    static func weeklyNote(forWeek week: Int) -> String {
        let clamped = min(max(week, 0), totalWeeks)
        return weeklyNotes[clamped]
    }

    /// Short, neutral, non-medical size comparisons — not a developmental
    /// or medical claim, just a familiar mental image for each week.
    private static let weeklyNotes: [String] = [
        "Just the beginning.",
        "About the size of a poppy seed.",
        "About the size of a sesame seed.",
        "About the size of a lentil.",
        "About the size of a sweet pea.",
        "About the size of a blueberry.",
        "About the size of a raspberry.",
        "About the size of a grape.",
        "About the size of a kumquat.",
        "About the size of a fig.",
        "About the size of a lime.",
        "About the size of a plum.",
        "About the size of a peach.",
        "About the size of a lemon.",
        "About the size of a navel orange.",
        "About the size of an avocado.",
        "About the size of a turnip.",
        "About the size of a bell pepper.",
        "About the size of a heirloom tomato.",
        "About the size of a mango.",
        "About the size of a banana.",
        "About the size of a carrot.",
        "About the size of a spaghetti squash.",
        "About the size of a large grapefruit.",
        "About the size of a cauliflower.",
        "About the size of a lettuce head.",
        "About the size of a scallion bunch, head to toe.",
        "About the size of a rutabaga.",
        "About the size of an eggplant.",
        "About the size of a butternut squash.",
        "About the size of a cabbage.",
        "About the size of a coconut.",
        "About the size of a jicama.",
        "About the size of a pineapple.",
        "About the size of a cantaloupe.",
        "About the size of a honeydew melon.",
        "About the size of a head of romaine.",
        "About the size of a bunch of Swiss chard.",
        "About the size of a leek, head to toe.",
        "About the size of a small pumpkin.",
        "About full-term size."
    ]
}
