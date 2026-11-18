import XCTest
@testable import ErdahlFamilyHub

/// Broad scenario-test round: reminders/groceries/todos note-tag parsing
/// (`AisleTag`, `AssigneeTag`, `ChoreTag`, `PantryTag`), chore rotation
/// scheduling, and the Schedule tab's pure merge/week-boundary logic
/// (`ScheduleEventMerger`, `ScheduleCalendarPolicy`, `WeekCalendar`).
final class ScenarioListsScheduleTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        return components.date!
    }

    // MARK: - 5. Reminders / groceries / todos pure logic

    /// New installs get generic list names, but an existing family's
    /// Reminders lists still use the pre-rename names — a lookup for the
    /// new default must also match the legacy list so it's reused instead
    /// of a duplicate being created.
    func testListDefaultsMatchNamesIncludesLegacyNameForHouseAndMilestonesOnly() {
        let houseTargets = Set(ListDefaults.matchNames(for: ListDefaults.house).map(ListDefaults.normalizeListName))
        XCTAssertTrue(houseTargets.contains(ListDefaults.normalizeListName(ListDefaults.legacyHouse)))
        XCTAssertTrue(houseTargets.contains(ListDefaults.normalizeListName(ListDefaults.house)))

        let milestonesTargets = Set(ListDefaults.matchNames(for: ListDefaults.milestones).map(ListDefaults.normalizeListName))
        XCTAssertTrue(milestonesTargets.contains(ListDefaults.normalizeListName(ListDefaults.legacyMilestones)))
        XCTAssertTrue(milestonesTargets.contains(ListDefaults.normalizeListName(ListDefaults.milestones)))

        XCTAssertEqual(ListDefaults.matchNames(for: ListDefaults.groceries), [ListDefaults.groceries, ListDefaults.legacyGroceries])
        XCTAssertEqual(ListDefaults.matchNames(for: "Groceries"), ["Groceries", ListDefaults.groceries])
        for name in [ListDefaults.tasks, ListDefaults.pantry] {
            XCTAssertEqual(ListDefaults.matchNames(for: name), [name], "name=\(name)")
        }

        // A list the user has already renamed to something custom only
        // matches itself — no legacy name leaks in.
        XCTAssertEqual(ListDefaults.matchNames(for: "Our Chores"), ["Our Chores"])
    }

    func testAisleTagRoundTripsEveryAisleWithAndWithoutExistingBody() {
        let bodies = ["", "For: soup", "Assigned: Alex\nFor: soup"]
        for aisle in GroceryAisle.allCases {
            for body in bodies {
                let notes = AisleTag.notes(applying: aisle, to: body)
                XCTAssertEqual(AisleTag.aisle(in: notes), aisle, "aisle=\(aisle) body=\(body)")
                XCTAssertEqual(AisleTag.body(in: notes), body, "aisle=\(aisle) body=\(body)")
            }
        }
    }

    func testAisleTagClearingRemovesOnlyTheAisleLineAcrossEveryAisle() {
        for aisle in GroceryAisle.allCases {
            let notes = AisleTag.notes(applying: aisle, to: "For: soup\nAssigned: Alex")
            let cleared = AisleTag.notes(applying: nil, to: notes)
            XCTAssertEqual(cleared, "For: soup\nAssigned: Alex", "aisle=\(aisle)")
            XCTAssertNil(AisleTag.aisle(in: cleared), "aisle=\(aisle)")
        }
    }

    func testAssigneeTagRoundTripsBenJordynAndUnassignedWithAndWithoutExistingBody() {
        let adults = FamilyProfile.testFamily.adults
        let people: [HouseholdPerson?] = [.seededBen, .seededJordyn, nil]
        let bodies = ["", "For: soup", "Aisle: Produce\nFor: soup"]
        for person in people {
            for body in bodies {
                let notes = AssigneeTag.notes(applying: person, to: body, adults: adults)
                XCTAssertEqual(AssigneeTag.person(in: notes, adults: adults), person, "person=\(String(describing: person)) body=\(body)")
                XCTAssertEqual(AssigneeTag.body(in: notes), body, "person=\(String(describing: person)) body=\(body)")
            }
        }
    }

    func testChoreTagRoundTripsIDAlternatesRotationAndAssigneeAcrossCombinations() {
        let adults = FamilyProfile.testFamily.adults
        let assignees: [HouseholdPerson?] = [nil, .seededBen, .seededJordyn]
        let rotatedFroms: [String?] = [nil, "prev-id"]
        for alternates in [true, false] {
            for rotatedFrom in rotatedFroms {
                for assignee in assignees {
                    let notes = ChoreTag.choreNotes(
                        id: "chore-1", alternates: alternates, rotatedFrom: rotatedFrom,
                        assignee: assignee, body: "Weekly chore", adults: adults
                    )
                    let scenario = "alternates=\(alternates) rotatedFrom=\(String(describing: rotatedFrom)) assignee=\(String(describing: assignee))"
                    XCTAssertEqual(ChoreTag.choreID(in: notes), "chore-1", scenario)
                    XCTAssertEqual(ChoreTag.alternates(in: notes), alternates, scenario)
                    XCTAssertEqual(ChoreTag.rotatedFrom(in: notes), rotatedFrom, scenario)
                    XCTAssertEqual(AssigneeTag.person(in: notes, adults: adults), assignee, scenario)
                    // ChoreTag.body only strips chore-id/rotate/rotated-from lines; every
                    // call site (ReminderNotes.displayBody, ReminderStore) strips the
                    // Assigned: line with AssigneeTag.body first, so match that order here.
                    XCTAssertEqual(ChoreTag.body(in: AssigneeTag.body(in: notes)), "Weekly chore", scenario)
                }
            }
        }
    }

    func testPantryTagRoundTripsQuantityUnitCategoryAndLowAcrossCombinations() {
        let quantities: [Double?] = [nil, 1, 2.5, 100]
        let units: [String?] = [nil, "cans", "lbs"]
        let categories: [GroceryAisle?] = [nil, .produce, .frozen, .baby]
        for quantity in quantities {
            for unit in units {
                for category in categories {
                    for low in [true, false] {
                        let notes = PantryTag.notes(quantity: quantity, unit: unit, category: category, low: low, body: "Staple")
                        let scenario = "quantity=\(String(describing: quantity)) unit=\(String(describing: unit)) category=\(String(describing: category)) low=\(low)"
                        if let quantity {
                            XCTAssertEqual(PantryTag.quantity(in: notes) ?? -1, quantity, accuracy: 0.001, scenario)
                        } else {
                            XCTAssertNil(PantryTag.quantity(in: notes), scenario)
                        }
                        XCTAssertEqual(PantryTag.unit(in: notes), unit, scenario)
                        XCTAssertEqual(PantryTag.category(in: notes), category, scenario)
                        XCTAssertEqual(PantryTag.isLow(in: notes), low, scenario)
                        XCTAssertEqual(PantryTag.body(in: notes), "Staple", scenario)
                    }
                }
            }
        }
    }

    /// `startDayOffset` walks the week starting 2026-10-25, which crosses the
    /// America/Chicago fall-back DST transition on 2026-11-01: that calendar
    /// day is 25 wall-clock hours long, so elapsed `TimeInterval` is the wrong
    /// yardstick for "at most N days later". Compare calendar day counts
    /// instead, matching how `ChoreSchedule.nextDate` itself does its date
    /// math (`calendar.date(byAdding: .day, ...)`, not a fixed-seconds add).
    func testChoreScheduleNextDateMatrixAcrossEveryStartingWeekdayAndTargetWeekdayAndFrequency() {
        for startDayOffset in 0..<7 {
            guard let dayStart = calendar.date(byAdding: .day, value: startDayOffset, to: chicago(2026, 10, 25, 12, 0)) else { continue }
            for targetWeekday in 1...7 {
                let next = ChoreSchedule.nextDate(after: dayStart, frequency: .weekly(weekday: targetWeekday), calendar: calendar)
                let scenario = "startDayOffset=\(startDayOffset) targetWeekday=\(targetWeekday)"
                XCTAssertGreaterThan(next, dayStart, scenario)
                XCTAssertEqual(calendar.component(.weekday, from: next), targetWeekday, scenario)
                let dayCount = calendar.dateComponents([.day], from: calendar.startOfDay(for: dayStart), to: calendar.startOfDay(for: next)).day ?? Int.max
                XCTAssertLessThanOrEqual(dayCount, 7, scenario)
            }
            let daily = ChoreSchedule.nextDate(after: dayStart, frequency: .daily, calendar: calendar)
            XCTAssertGreaterThan(daily, dayStart, "daily from startDayOffset=\(startDayOffset)")
            let dailyDayCount = calendar.dateComponents([.day], from: calendar.startOfDay(for: dayStart), to: calendar.startOfDay(for: daily)).day ?? Int.max
            XCTAssertEqual(dailyDayCount, 1, "daily from startDayOffset=\(startDayOffset)")
        }
    }

    // MARK: - 6. Schedule / week view

    private func record(
        title: String,
        start: Date,
        end: Date,
        calendarID: String,
        calendarTitle: String,
        allowsModifications: Bool = true,
        isAllDay: Bool = false
    ) -> ScheduleEventRecord {
        ScheduleEventRecord(
            occurrenceID: "\(calendarID)-row",
            calendarItemIdentifier: "\(calendarID)-item",
            title: title,
            location: "",
            notes: "",
            start: start,
            end: end,
            isAllDay: isAllDay,
            calendarID: calendarID,
            calendarTitle: calendarTitle,
            isRecurring: false,
            allowsModifications: allowsModifications
        )
    }

    func testScheduleEventMergeDedupesAllDayEventsAcrossCalendarsTheSameWayAsTimedEvents() {
        let day = chicago(2026, 7, 4, 0, 0)
        let end = calendar.date(byAdding: .day, value: 1, to: day)!
        let allDayA = record(title: "Family Reunion", start: day, end: end, calendarID: "alex", calendarTitle: "Alex", isAllDay: true)
        let allDayB = record(title: "Family Reunion", start: day, end: end, calendarID: "sam", calendarTitle: "Sam", isAllDay: true)
        let merged = ScheduleEventMerger.merge([allDayA, allDayB])
        XCTAssertEqual(merged.count, 1)
        XCTAssertTrue(merged[0].record.isAllDay)
        XCTAssertEqual(merged[0].calendars.map(\.id).sorted(), ["alex", "sam"])
    }

    func testScheduleEventMergeAcrossMidnightMatrixOfEndOffsets() {
        let lateNight = chicago(2026, 7, 4, 23, 0)
        let earlyMorning = chicago(2026, 7, 5, 1, 0)
        let offsets: [TimeInterval] = [0, 1, 60, 3600]
        for offset in offsets {
            let start = lateNight
            let end = earlyMorning.addingTimeInterval(offset)
            let a = record(title: "Overnight Flight", start: start, end: end, calendarID: "alex", calendarTitle: "Alex")
            let b = record(title: "Overnight Flight", start: start, end: end, calendarID: "sam", calendarTitle: "Sam")
            let merged = ScheduleEventMerger.merge([a, b])
            XCTAssertEqual(merged.count, 1, "offset=\(offset)")
            XCTAssertEqual(merged[0].record.start, start, "offset=\(offset)")
            XCTAssertEqual(merged[0].record.end, end, "offset=\(offset)")
            XCTAssertGreaterThan(merged[0].record.end, calendar.startOfDay(for: start).addingTimeInterval(86400), "offset=\(offset) expected the event to cross midnight")
        }
    }

    /// `isBirthday` is true when either the `isBirthdayCalendar` flag is set
    /// OR the title itself normalizes to exactly "birthdays"/"birthday" (see
    /// `ScheduleCalendarPolicy.isBirthday`'s doc comment) — a title of
    /// "Birthdays" is a birthday calendar by name even when the flag is
    /// false, so the expectation has to account for the title too, not just
    /// the flag.
    func testScheduleCalendarPolicyIncludeByDefaultIsConsistentWithItsOwnBirthdayAndHolidayChecksAcrossManyTitles() {
        let titles = ["Alex", "US Holidays", "Canada Holidays", "Birthdays", "Named Birthdays List", "Family Holidays"]
        for title in titles {
            let normalizedTitle = ScheduleCalendarPolicy.normalizedTitle(title)
            let titleSaysBirthday = normalizedTitle == "birthdays" || normalizedTitle == "birthday"
            for birthday in [true, false] {
                for writable in [true, false] {
                    let snapshot = ScheduleCalendarSnapshot(id: "x", title: title, isBirthdayCalendar: birthday, allowsModifications: writable)
                    let included = ScheduleCalendarPolicy.includeByDefault(snapshot)
                    let isHoliday = ScheduleCalendarPolicy.isReadOnlyHoliday(snapshot)
                    let isBirthdayCalendar = ScheduleCalendarPolicy.isBirthday(snapshot)
                    let expectedBirthday = birthday || titleSaysBirthday
                    let scenario = "title=\(title) birthday=\(birthday) writable=\(writable)"
                    XCTAssertEqual(isBirthdayCalendar, expectedBirthday, scenario)
                    XCTAssertEqual(included, !(expectedBirthday || isHoliday), scenario)
                }
            }
        }
    }

    func testWeekCalendarStartOfWeekAndIntervalAcrossThreeWeeksAndBothDSTDays() {
        var datesToCheck: [Date] = []
        for offset in 0..<21 {
            datesToCheck.append(calendar.date(byAdding: .day, value: offset, to: chicago(2026, 6, 1, 10, 0))!)
        }
        let timeZone = calendar.timeZone
        if let springForward = timeZone.nextDaylightSavingTimeTransition(after: chicago(2026, 1, 1, 0, 0)) {
            datesToCheck.append(springForward)
        }
        if let fallBack = timeZone.nextDaylightSavingTimeTransition(after: chicago(2026, 6, 1, 0, 0)) {
            datesToCheck.append(fallBack)
        }

        for date in datesToCheck {
            let start = WeekCalendar.startOfWeek(containing: date, calendar: calendar)
            let interval = WeekCalendar.interval(containing: date, calendar: calendar)
            let days = WeekCalendar.days(containing: date, calendar: calendar)
            let scenario = "date=\(date)"

            XCTAssertEqual(interval.start, start, scenario)
            XCTAssertEqual(days.count, 7, scenario)
            XCTAssertEqual(days.first, start, scenario)
            XCTAssertTrue(interval.contains(date), "\(scenario) should fall inside its own week interval")
            XCTAssertLessThanOrEqual(start, date, scenario)
            XCTAssertEqual(WeekCalendar.startOfWeek(containing: start, calendar: calendar), start, "\(scenario): a week's own start must map back to itself")
        }
    }
}
