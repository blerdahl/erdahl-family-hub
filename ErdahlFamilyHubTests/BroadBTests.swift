import XCTest
import EventKit
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): To-Dos, Chores, Reminders import.
final class BroadBTests: XCTestCase {
    private let adults = FamilyProfile.testFamily.adults
    private let kids = FamilyProfile.testFamily.kids

    private func chicago() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func record(_ id: String, choreID: String = "c1", rotatedFrom: String? = nil, completed: Bool, recurrence: HouseholdRecurrence?) -> HouseholdListRecord {
        HouseholdListRecord(
            id: id,
            bucket: .house,
            title: "Dishes",
            notes: ChoreTag.choreNotes(id: choreID, alternates: false, rotatedFrom: rotatedFrom, assignee: nil, body: "", adults: adults),
            isCompleted: completed,
            dueDate: Date(timeIntervalSince1970: 1_800_000_000),
            completionDate: completed ? Date(timeIntervalSince1970: 1_800_000_000) : nil,
            recurrence: recurrence
        )
    }

    private func choreItem(id: String, completedAt: Date?) -> ReminderItem {
        ReminderItem(
            id: id, title: "Wash bottles", notes: "Chore-ID: series\nAssigned: \(HouseholdPerson.seededBen.rawValue)",
            isCompleted: completedAt != nil, dueDate: nil, dueHasTime: false, completionDate: completedAt,
            createdAt: Date(timeIntervalSince1970: 0), listID: "house", listName: "House", bucket: .house,
            hasAlarm: false, choreFrequency: .daily, assignee: .seededBen, kidID: nil, starValue: 1
        )
    }

    // MARK: - Unchecking a finished chore never leaves a dead duplicate

    func testUncheckingOldHistoryWhileSeriesHasAnotherOpenCopyWouldDuplicate() {
        let old = record("occ-1", completed: true, recurrence: nil)
        let finishedNext = record("occ-2", rotatedFrom: "occ-1", completed: true, recurrence: nil)
        let current = record("occ-3", rotatedFrom: "occ-2", completed: false, recurrence: .daily)
        let all = [old, finishedNext, current]
        XCTAssertNil(ChoreReopen.plan(reopening: old, among: all))
        XCTAssertTrue(ChoreReopen.wouldDuplicate(reopening: old, among: all))
        // The newest finished one can still be undone normally.
        XCTAssertNotNil(ChoreReopen.plan(reopening: finishedNext, among: all))
        XCTAssertFalse(ChoreReopen.wouldDuplicate(reopening: finishedNext, among: all))
    }

    func testUncheckingWhenNoOpenCopyRemainsIsAllowed() {
        let only = record("occ-1", completed: true, recurrence: nil)
        XCTAssertFalse(ChoreReopen.wouldDuplicate(reopening: only, among: [only]))
    }

    func testOtherSeriesAndPlainToDosNeverBlockUnchecking() {
        let done = record("occ-1", completed: true, recurrence: nil)
        let otherSeries = record("x-1", choreID: "other", completed: false, recurrence: .daily)
        XCTAssertFalse(ChoreReopen.wouldDuplicate(reopening: done, among: [done, otherSeries]))
        let todo = HouseholdListRecord(id: "t", bucket: .house, title: "Call", isCompleted: true)
        XCTAssertFalse(ChoreReopen.wouldDuplicate(reopening: todo, among: [todo, otherSeries]))
        let open = record("occ-9", completed: false, recurrence: .daily)
        XCTAssertFalse(ChoreReopen.wouldDuplicate(reopening: open, among: [open, otherSeries]))
    }

    // MARK: - Reminders import keeps only repeats chores support

    func testImportedDailyAndSimpleWeeklyRulesStayRepeating() {
        let calendar = chicago()
        let due = date(calendar, 2026, 12, 2) // a Wednesday
        XCTAssertEqual(ChoreFrequency.from(rules: [EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)], due: due, calendar: calendar), .daily)
        XCTAssertEqual(ChoreFrequency.from(rules: [EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)], due: due, calendar: calendar), .weekly(weekday: 4))
        let monday = EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: [EKRecurrenceDayOfWeek(.monday)], daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
        XCTAssertEqual(ChoreFrequency.from(rules: [monday], due: due, calendar: calendar), .weekly(weekday: 2))
    }

    func testImportedMonthlyYearlyBiweeklyAndMultiDayRulesBecomeOneTime() {
        let calendar = chicago()
        let due = date(calendar, 2026, 12, 2)
        XCTAssertNil(ChoreFrequency.from(rules: [EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)], due: due, calendar: calendar))
        XCTAssertNil(ChoreFrequency.from(rules: [EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)], due: due, calendar: calendar))
        XCTAssertNil(ChoreFrequency.from(rules: [EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil)], due: due, calendar: calendar))
        XCTAssertNil(ChoreFrequency.from(rules: [EKRecurrenceRule(recurrenceWith: .daily, interval: 3, end: nil)], due: due, calendar: calendar))
        let twoDays = EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: [EKRecurrenceDayOfWeek(.monday), EKRecurrenceDayOfWeek(.thursday)], daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
        XCTAssertNil(ChoreFrequency.from(rules: [twoDays], due: due, calendar: calendar))
        XCTAssertNil(ChoreFrequency.from(rules: nil, due: due, calendar: calendar))
        XCTAssertNil(ChoreFrequency.from(rules: [], due: due, calendar: calendar))
    }

    // MARK: - Chore schedule across DST, month and year ends

    func testDailyChoreKeepsItsTimeAcrossSpringForwardAndFallBack() {
        let calendar = chicago()
        let beforeSpring = date(calendar, 2026, 3, 7, 7, 30)
        let next = ChoreSchedule.nextDate(after: beforeSpring, frequency: .daily, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day, .hour, .minute], from: next), DateComponents(month: 3, day: 8, hour: 7, minute: 30))
        let beforeFall = date(calendar, 2026, 10, 31, 19, 0)
        let after = ChoreSchedule.nextDate(after: beforeFall, frequency: .daily, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day, .hour, .minute], from: after), DateComponents(month: 11, day: 1, hour: 19, minute: 0))
    }

    func testChoreTimeInsideTheSkippedHourIsNotMovedToMidnight() {
        let calendar = chicago()
        let springDay = date(calendar, 2026, 3, 8, 0, 0)
        let result = ChoreSchedule.at(hour: 2, minute: 30, on: springDay, calendar: calendar)
        XCTAssertTrue(calendar.isDate(result, inSameDayAs: springDay))
        XCTAssertGreaterThanOrEqual(calendar.component(.hour, from: result), 2)
        XCTAssertGreaterThan(result, springDay)
    }

    func testWeeklyChoreLandsOnTheChosenWeekdayAcrossTheYearEnd() {
        let calendar = chicago()
        let thursday = date(calendar, 2026, 12, 31, 18)
        let next = ChoreSchedule.nextDate(after: thursday, frequency: .weekly(weekday: 2), calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour], from: next), DateComponents(year: 2027, month: 1, day: 4, hour: 18))
        let sameWeekday = ChoreSchedule.nextDate(after: date(calendar, 2027, 1, 4, 18), frequency: .weekly(weekday: 2), calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: sameWeekday), DateComponents(month: 1, day: 11))
    }

    func testDailyChoreRollsFromFeb28ToMar1AndLeapDay() {
        let calendar = chicago()
        let feb28 = date(calendar, 2027, 2, 28, 9)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: ChoreSchedule.nextDate(after: feb28, frequency: .daily, calendar: calendar)), DateComponents(month: 3, day: 1))
        let leapFeb28 = date(calendar, 2028, 2, 28, 9)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: ChoreSchedule.nextDate(after: leapFeb28, frequency: .daily, calendar: calendar)), DateComponents(month: 2, day: 29))
    }

    func testInitialWeeklyDateIncludesTodayWhenItMatches() {
        let calendar = chicago()
        let mondayMorning = date(calendar, 2026, 11, 30, 8)
        let first = ChoreSchedule.initialDate(start: mondayMorning, frequency: .weekly(weekday: 2), hasTime: false, calendar: calendar)
        XCTAssertEqual(first, calendar.startOfDay(for: mondayMorning))
        let timed = ChoreSchedule.initialDate(start: mondayMorning, frequency: .weekly(weekday: 3), hasTime: true, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day, .hour], from: timed), DateComponents(month: 12, day: 1, hour: 8))
    }

    // MARK: - Alternating chores handed to a kid or Anyone

    func testRemovingAlternatesDropsOnlyTheRotateLine() {
        let notes = "Chore-ID: c1\nRotate: alternate\nAssigned: \(HouseholdPerson.seededBen.rawValue)\nAisle: Kitchen"
        let cleared = ChoreTag.removingAlternates(from: notes)
        XCTAssertFalse(ChoreTag.alternates(in: cleared))
        XCTAssertEqual(ChoreTag.choreID(in: cleared), "c1")
        XCTAssertTrue(cleared.contains("Aisle: Kitchen"))
        XCTAssertEqual(ChoreTag.removingAlternates(from: "Chore-ID: c2"), "Chore-ID: c2")
    }

    // MARK: - Chores board lists only the last week of finished chores

    func testBoardListsOnlyTheLastSevenDaysOfCompletions() {
        let calendar = chicago()
        let now = date(calendar, 2026, 11, 30, 9)
        var items: [ReminderItem] = []
        for daysAgo in 0..<50 {
            let done = calendar.date(byAdding: .day, value: -daysAgo, to: date(calendar, 2026, 11, 30, 8))!
            items.append(choreItem(id: "done-\(daysAgo)", completedAt: done))
        }
        items.append(choreItem(id: "open", completedAt: nil))
        let groups = ChoreBoard.groups(items: items, adults: adults, kids: kids, now: now, calendar: calendar)
        let total = groups.reduce(0) { $0 + $1.completed.count }
        XCTAssertEqual(total, 7)
        XCTAssertEqual(groups.reduce(0) { $0 + $1.open.count }, 1)
        XCTAssertEqual(ChoreBoard.completedWindowStart(now: now, calendar: calendar), date(calendar, 2026, 11, 24, 0))
    }

    func testCompletionAtTheStartOfTheWindowIsListedAndOneSecondBeforeIsNot() {
        let calendar = chicago()
        let now = date(calendar, 2026, 11, 30, 23, 59)
        let start = ChoreBoard.completedWindowStart(now: now, calendar: calendar)
        let items = [choreItem(id: "edge", completedAt: start), choreItem(id: "old", completedAt: start.addingTimeInterval(-1))]
        let groups = ChoreBoard.groups(items: items, adults: adults, kids: kids, now: now, calendar: calendar)
        XCTAssertEqual(groups.flatMap(\.completed).map(\.id), ["edge"])
    }

    func testOverdueCountUsesTheBoardsClockNotTheWallClock() {
        let calendar = chicago()
        var item = choreItem(id: "due", completedAt: nil)
        item.dueDate = date(calendar, 2030, 1, 1, 9)
        item.dueHasTime = true
        let before = ChoreBoard.groups(items: [item], adults: adults, kids: kids, now: date(calendar, 2029, 12, 31, 9), calendar: calendar)
        let after = ChoreBoard.groups(items: [item], adults: adults, kids: kids, now: date(calendar, 2030, 1, 1, 10), calendar: calendar)
        XCTAssertEqual(before.reduce(0) { $0 + $1.overdueCount }, 0)
        XCTAssertEqual(after.reduce(0) { $0 + $1.overdueCount }, 1)
    }
}
