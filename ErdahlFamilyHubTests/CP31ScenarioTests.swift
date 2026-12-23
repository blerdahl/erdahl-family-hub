import XCTest
@testable import ErdahlFamilyHub

/// CP-31 broad scenario sweep (Dec 23, 2026).
final class CP31ScenarioTests: XCTestCase {
    private func cal(_ tz: String, locale: String = "en_US") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: tz)!
        calendar.locale = Locale(identifier: locale)
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func todo(_ id: String, _ title: String, due: Date?, hasTime: Bool = false, done: Bool = false, created: Date = Date(timeIntervalSince1970: 0), assignee: HouseholdPerson? = nil) -> ReminderItem {
        ReminderItem(
            id: id, title: title, notes: "", isCompleted: done, dueDate: due, dueHasTime: hasTime,
            completionDate: done ? created : nil, createdAt: created, listID: "house", listName: "House",
            bucket: .house, hasAlarm: false, choreFrequency: nil, assignee: assignee, kidID: nil, starValue: 1
        )
    }

    private func task(_ id: String, due: Date?, hasTime: Bool, done: Bool = false, assignee: HouseholdPerson? = nil, alarm: Bool = false, title: String = "Task", list: String = "House") -> NotifiableTask {
        NotifiableTask(id: id, title: title, listName: list, isCompleted: done, dueDate: due, dueHasTime: hasTime, assignee: assignee, hasAlarm: alarm)
    }

    private func event(_ title: String, start: Date, end: Date, allDay: Bool = false) -> CalendarEventItem {
        CalendarEventItem(
            id: title, calendarItemIdentifier: title, title: title, location: "", notes: "",
            start: start, end: end, isAllDay: allDay, calendarID: "c", calendarTitle: "Family",
            tint: .blue, isRecurring: false
        )
    }

    // MARK: - To-dos

    func testEmptyTodoListSortsToEmpty() {
        XCTAssertTrue([ReminderItem]().sortedForTodos().isEmpty)
        XCTAssertTrue([ReminderItem]().sortedForShopping().isEmpty)
    }

    func testHugeTodoListSortKeepsEveryItemAndPutsOpenFirst() {
        var items: [ReminderItem] = []
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<5000 {
            items.append(todo("t\(i)", "Item \(i)", due: i % 3 == 0 ? nil : base.addingTimeInterval(Double(i) * 3600), done: i % 7 == 0, created: base.addingTimeInterval(Double(i))))
        }
        let sorted = items.sortedForTodos()
        XCTAssertEqual(sorted.count, 5000)
        let firstDone = sorted.firstIndex(where: \.isCompleted) ?? sorted.count
        XCTAssertFalse(sorted[firstDone...].contains { !$0.isCompleted })
    }

    func testCompletedOverdueTodoIsNotOverdue() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 12)
        let item = todo("a", "Done", due: date(c, 2026, 12, 1), done: true)
        XCTAssertFalse(item.isOverdue(at: now, calendar: c))
    }

    func testDateOnlyTodoDueTodayIsNotOverdueLateInTheDay() {
        let c = cal("America/Chicago")
        let item = todo("a", "Today", due: date(c, 2026, 12, 23))
        XCTAssertFalse(item.isOverdue(at: date(c, 2026, 12, 23, 23, 59), calendar: c))
        XCTAssertTrue(item.isOverdue(at: date(c, 2026, 12, 24, 0, 1), calendar: c))
    }

    func testDateOnlyTodoOverdueAcrossYearBoundary() {
        let c = cal("America/Chicago")
        let item = todo("a", "Year end", due: date(c, 2026, 12, 31))
        XCTAssertFalse(item.isOverdue(at: date(c, 2026, 12, 31, 22), calendar: c))
        XCTAssertTrue(item.isOverdue(at: date(c, 2027, 1, 1, 0, 5), calendar: c))
    }

    func testTodoDueFarInTheFutureIsNotOverdue() {
        let c = cal("America/Chicago")
        let item = todo("a", "Future", due: date(c, 2099, 1, 1))
        XCTAssertFalse(item.isOverdue(at: date(c, 2026, 12, 23), calendar: c))
    }

    func testTodoSortPutsDatedBeforeUndatedAndKeepsDuplicates() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let items = [
            todo("n1", "No date", due: nil),
            todo("d1", "Milk", due: base.addingTimeInterval(7200)),
            todo("d2", "Milk", due: base.addingTimeInterval(7200)),
            todo("d0", "Early", due: base),
        ]
        let sorted = items.sortedForTodos()
        XCTAssertEqual(sorted.map(\.id).last, "n1")
        XCTAssertEqual(sorted.first?.id, "d0")
        XCTAssertEqual(sorted.filter { $0.title == "Milk" }.count, 2)
    }

    func testEmojiAndVeryLongTitlesSurviveDisplayTitle() {
        let long = String(repeating: "Laundry and dishes ", count: 200)
        XCTAssertEqual(todo("l", long, due: nil).displayTitle, long.trimmingCharacters(in: .whitespaces))
        XCTAssertEqual(todo("e", "🍼 Bottles 🧽", due: nil).displayTitle, "🍼 Bottles 🧽")
        XCTAssertEqual(todo("w", " \n\t ", due: nil).displayTitle, "Untitled")
    }

    func testGroceryEmojiDuplicateMatchIgnoresCaseAndSpacing() {
        XCTAssertTrue(PantryName.isAlreadyListed("  milk 🍼 ", openTitles: ["Milk 🍼"]))
        XCTAssertFalse(PantryName.isAlreadyListed("🍼", openTitles: ["Milk"]))
    }

    func testGroceryQuantityPrefixIsIgnoredButPluralFormsStayDistinct() {
        XCTAssertTrue(PantryName.isAlreadyListed("2 eggs", openTitles: ["Eggs"]))
        // Plural folding is not part of the match ("egg" vs "eggs" stay separate rows).
        XCTAssertFalse(PantryName.isAlreadyListed("Egg", openTitles: ["Eggs"]))
    }

    // MARK: - Notifications

    func testDueAlertForDateOnlyTodoFiresAt9AMOnDueDay() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 22, 12)
        let alerts = TaskNotificationPlan.make(tasks: [task("a", due: date(c, 2026, 12, 23), hasTime: false)], useByItems: [], identity: HouseholdPerson(adultID: "p1"), identityName: "Pat", dueAlertsEnabled: true, digestEnabled: false, digestHour: 8, digestMinute: 0, now: now, calendar: c)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.fireDate, date(c, 2026, 12, 23, 9))
    }

    func testNoDueAlertForPastDueCompletedNoDateAlarmOrOtherPersonsTask() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 12)
        let me = HouseholdPerson(adultID: "p1")
        let other = HouseholdPerson(adultID: "p2")
        let tasks = [
            task("past", due: date(c, 2026, 12, 20), hasTime: false),
            task("done", due: date(c, 2026, 12, 25), hasTime: false, done: true),
            task("none", due: nil, hasTime: false),
            task("alarm", due: date(c, 2026, 12, 25), hasTime: true, alarm: true),
            task("other", due: date(c, 2026, 12, 25), hasTime: true, assignee: other),
        ]
        let alerts = TaskNotificationPlan.make(tasks: tasks, useByItems: [], identity: me, identityName: nil, dueAlertsEnabled: true, digestEnabled: false, digestHour: 8, digestMinute: 0, now: now, calendar: c)
        XCTAssertTrue(alerts.isEmpty)
    }

    func testNoAlertsAtAllWithoutAHouseholdIdentity() {
        let c = cal("America/Chicago")
        let alerts = TaskNotificationPlan.make(tasks: [task("a", due: date(c, 2026, 12, 25), hasTime: true)], useByItems: [], identity: nil, identityName: nil, dueAlertsEnabled: true, digestEnabled: true, digestHour: 8, digestMinute: 0, now: date(c, 2026, 12, 23), calendar: c)
        XCTAssertTrue(alerts.isEmpty)
    }

    func testDueAlertsAreCappedAtFortySoonestFirst() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 12)
        let tasks = (0..<100).map { i in task("t\(i)", due: now.addingTimeInterval(Double(100 - i) * 3600), hasTime: true) }
        let alerts = TaskNotificationPlan.make(tasks: tasks, useByItems: [], identity: HouseholdPerson(adultID: "p1"), identityName: nil, dueAlertsEnabled: true, digestEnabled: false, digestHour: 8, digestMinute: 0, now: now, calendar: c)
        XCTAssertEqual(alerts.count, TaskNotificationPlan.maxDueAlerts)
        XCTAssertEqual(alerts.map(\.fireDate), alerts.map(\.fireDate).sorted())
        XCTAssertEqual(alerts.last?.fireDate, now.addingTimeInterval(40 * 3600))
    }

    func testDateOnlyAlertAcrossSpringForwardAndFallBackKeeps9AM() {
        let c = cal("America/Chicago")
        for (m, d) in [(3, 14), (11, 7)] {
            let due = date(c, 2027, m, d)
            let fire = TaskNotificationPlan.alertDate(dueDate: due, dueHasTime: false, calendar: c)
            XCTAssertEqual(c.component(.hour, from: fire!), 9, "\(m)/\(d)")
            XCTAssertEqual(c.component(.day, from: fire!), d)
        }
    }

    func testDigestNextDateAcrossYearBoundaryAndDSTKeepsClockTime() {
        let tz = TimeZone(identifier: "America/Chicago")!
        var c = cal("America/Chicago")
        c.timeZone = tz
        let nye = date(c, 2026, 12, 31, 20)
        let next = TaskNotificationPlan.nextDigestDate(after: nye, hour: 7, minute: 30, timeZone: tz)!
        XCTAssertEqual(c.dateComponents([.year, .month, .day, .hour, .minute], from: next), DateComponents(year: 2027, month: 1, day: 1, hour: 7, minute: 30))
        let beforeSpring = date(c, 2027, 3, 13, 20)
        let spring = TaskNotificationPlan.nextDigestDate(after: beforeSpring, hour: 7, minute: 30, timeZone: tz)!
        XCTAssertEqual(c.dateComponents([.day, .hour, .minute], from: spring), DateComponents(day: 14, hour: 7, minute: 30))
        let beforeFall = date(c, 2027, 11, 6, 20)
        let fall = TaskNotificationPlan.nextDigestDate(after: beforeFall, hour: 7, minute: 30, timeZone: tz)!
        XCTAssertEqual(c.dateComponents([.day, .hour, .minute], from: fall), DateComponents(day: 7, hour: 7, minute: 30))
    }

    func testWeeklyDateAcrossYearBoundary() {
        let tz = TimeZone(identifier: "America/Chicago")!
        let c = cal("America/Chicago")
        let thu = date(c, 2026, 12, 31, 12)
        let sunday = TaskNotificationPlan.nextWeeklyDate(after: thu, weekday: 1, hour: 18, minute: 0, timeZone: tz)!
        XCTAssertEqual(c.dateComponents([.year, .month, .day, .weekday, .hour], from: sunday), DateComponents(year: 2027, month: 1, day: 3, hour: 18, weekday: 1))
    }

    func testDigestBodyCapsLongListsWithMoreLine() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 6)
        let me = HouseholdPerson(adultID: "p1")
        let tasks = (0..<12).map { i in task("t\(i)", due: date(c, 2026, 12, 23), hasTime: false, assignee: me, title: "Task \(i)") }
        let alerts = TaskNotificationPlan.make(tasks: tasks, useByItems: [], identity: me, identityName: "Pat", dueAlertsEnabled: false, digestEnabled: true, digestHour: 8, digestMinute: 0, now: now, calendar: c)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts[0].body.contains("and 4 more"), alerts[0].body)
        XCTAssertTrue(alerts[0].repeatsDaily)
    }

    func testUseByAlertFiresDayBeforeAt9AndNotWhenAlreadyPast() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 30, 12)
        let items = [NotifiableUseBy(id: "u1", title: "Yogurt", useByDate: date(c, 2027, 1, 1)), NotifiableUseBy(id: "u2", title: "Old", useByDate: date(c, 2026, 12, 30))]
        let alerts = TaskNotificationPlan.make(tasks: [], useByItems: items, identity: HouseholdPerson(adultID: "p1"), identityName: nil, dueAlertsEnabled: true, digestEnabled: false, digestHour: 8, digestMinute: 0, now: now, calendar: c)
        XCTAssertEqual(alerts.map(\.id), ["hub-useby-u1"])
        XCTAssertEqual(alerts.first?.fireDate, date(c, 2026, 12, 31, 9))
    }

    func testBlankNotificationTitlesFallBackToUntitled() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 6)
        let alerts = TaskNotificationPlan.make(tasks: [task("a", due: date(c, 2026, 12, 24), hasTime: false, title: "   ")], useByItems: [], identity: HouseholdPerson(adultID: "p1"), identityName: nil, dueAlertsEnabled: true, digestEnabled: false, digestHour: 8, digestMinute: 0, now: now, calendar: c)
        XCTAssertEqual(alerts.first?.title, "House: Untitled")
    }

    // MARK: - Calendar

    func testEventCrossingMidnightOccursOnBothDays() {
        let c = cal("America/Chicago")
        let e = event("Party", start: date(c, 2026, 12, 31, 22), end: date(c, 2027, 1, 1, 1))
        XCTAssertTrue(e.occurs(on: date(c, 2026, 12, 31), calendar: c))
        XCTAssertTrue(e.occurs(on: date(c, 2027, 1, 1), calendar: c))
        XCTAssertFalse(e.occurs(on: date(c, 2027, 1, 2), calendar: c))
    }

    func testEventEndingExactlyAtMidnightDoesNotSpillIntoNextDay() {
        let c = cal("America/Chicago")
        let e = event("Late", start: date(c, 2026, 12, 30, 22), end: date(c, 2026, 12, 31, 0))
        XCTAssertTrue(e.occurs(on: date(c, 2026, 12, 30), calendar: c))
        XCTAssertFalse(e.occurs(on: date(c, 2026, 12, 31), calendar: c))
    }

    func testMultiDayAllDayEventOccursOnEachIncludedDayOnly() {
        let c = cal("America/Chicago")
        let e = event("Trip", start: date(c, 2026, 12, 30), end: date(c, 2027, 1, 2), allDay: true)
        for d in [(12, 30), (12, 31)] { XCTAssertTrue(e.occurs(on: date(c, 2026, d.0, d.1), calendar: c)) }
        XCTAssertTrue(e.occurs(on: date(c, 2027, 1, 1), calendar: c))
        XCTAssertTrue(e.occurs(on: date(c, 2027, 1, 2), calendar: c))
        XCTAssertFalse(e.occurs(on: date(c, 2027, 1, 3), calendar: c))
        XCTAssertFalse(e.occurs(on: date(c, 2026, 12, 29), calendar: c))
    }

    func testOverlappingEventsBothOccurOnTheDay() {
        let c = cal("America/Chicago")
        let a = event("A", start: date(c, 2026, 12, 23, 9), end: date(c, 2026, 12, 23, 11))
        let b = event("B", start: date(c, 2026, 12, 23, 10), end: date(c, 2026, 12, 23, 12))
        XCTAssertTrue(a.occurs(on: date(c, 2026, 12, 23), calendar: c))
        XCTAssertTrue(b.occurs(on: date(c, 2026, 12, 23), calendar: c))
    }

    func testDayLengthOnDSTDaysIs23And25HoursButDayMembershipHolds() {
        let c = cal("America/Chicago")
        let spring = date(c, 2027, 3, 14)
        let fall = date(c, 2027, 11, 7)
        XCTAssertEqual(c.date(byAdding: .day, value: 1, to: spring)!.timeIntervalSince(spring), 23 * 3600)
        XCTAssertEqual(c.date(byAdding: .day, value: 1, to: fall)!.timeIntervalSince(fall), 25 * 3600)
        let late = event("Late", start: date(c, 2027, 11, 7, 23, 30), end: date(c, 2027, 11, 7, 23, 50))
        XCTAssertTrue(late.occurs(on: fall, calendar: c))
        XCTAssertFalse(late.occurs(on: date(c, 2027, 11, 8), calendar: c))
    }

    func testWeekIntervalAcrossYearBoundaryAndDSTIsSevenLocalDays() {
        for tz in ["America/Chicago", "Europe/Berlin", "Asia/Tokyo", "Pacific/Auckland"] {
            let c = cal(tz)
            for day in [date(c, 2026, 12, 31, 12), date(c, 2027, 3, 14, 12), date(c, 2027, 11, 7, 12)] {
                let days = WeekCalendar.days(containing: day, calendar: c)
                XCTAssertEqual(days.count, 7, tz)
                let interval = WeekCalendar.interval(containing: day, calendar: c)
                XCTAssertEqual(c.dateComponents([.day], from: interval.start, to: interval.end).day, 7, tz)
                XCTAssertTrue(days.contains { c.isDate($0, inSameDayAs: day) }, tz)
            }
        }
    }

    func testNextUpTextForEmptyWeekDayAndAllDayOnly() {
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [], now: Date()), "Nothing today")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let past = ScheduleWeekSummary.UpcomingEvent(title: "Done", start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-3600), isAllDay: false)
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [past], now: now), "Nothing else today")
        let allDay = ScheduleWeekSummary.UpcomingEvent(title: "  ", start: now, end: now, isAllDay: true)
        XCTAssertEqual(ScheduleWeekSummary.nextUpText(eventsToday: [allDay], now: now), "Next up: Untitled, all day")
    }

    func testDuplicateEventsFromTwoCalendarsMergeIntoOneRow() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func rec(_ calID: String, editable: Bool, title: String = "Dentist") -> ScheduleEventRecord {
            ScheduleEventRecord(occurrenceID: calID, calendarItemIdentifier: calID, title: title, location: "", notes: "", start: start, end: start.addingTimeInterval(3600), isAllDay: false, calendarID: calID, calendarTitle: calID, isRecurring: false, allowsModifications: editable)
        }
        let merged = ScheduleEventMerger.merge([rec("ro", editable: false), rec("rw", editable: true, title: " dentist ")])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.record.calendarID, "rw")
        XCTAssertEqual(merged.first?.calendars.count, 2)
    }

    // MARK: - Chores

    func testDailyChoreNextDateCrossesYearBoundary() {
        let c = cal("America/Chicago")
        let next = ChoreSchedule.nextDate(after: date(c, 2026, 12, 31, 9), frequency: .daily, calendar: c)
        XCTAssertEqual(next, date(c, 2027, 1, 1, 9))
    }

    func testWeeklyChoreNextDateKeepsWeekdayAcrossDST() {
        let c = cal("America/Chicago")
        let sunday = 1
        let next = ChoreSchedule.nextDate(after: date(c, 2027, 3, 7, 10), frequency: .weekly(weekday: sunday), calendar: c)
        XCTAssertEqual(next, date(c, 2027, 3, 14, 10))
        let fall = ChoreSchedule.nextDate(after: date(c, 2027, 10, 31, 10), frequency: .weekly(weekday: sunday), calendar: c)
        XCTAssertEqual(fall, date(c, 2027, 11, 7, 10))
    }

    // MARK: - Overdue repeating chores

    func testCompletingDailyChoreOverdueBySeveralDaysSchedulesTomorrowNotAPastDay() {
        let c = cal("America/Chicago")
        let next = ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 19, 9), hasTime: true, frequency: .daily, now: date(c, 2026, 12, 23, 10), calendar: c)
        XCTAssertEqual(next, date(c, 2026, 12, 24, 9))
    }

    func testCompletingOverdueDailyTimedChoreBeforeItsTimeKeepsToday() {
        let c = cal("America/Chicago")
        let next = ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 20, 18), hasTime: true, frequency: .daily, now: date(c, 2026, 12, 23, 10), calendar: c)
        XCTAssertEqual(next, date(c, 2026, 12, 23, 18))
    }

    func testCompletingDailyChoreDueTodayOrLaterIsUnchanged() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 10)
        XCTAssertEqual(ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 23, 18), hasTime: true, frequency: .daily, now: now, calendar: c), date(c, 2026, 12, 24, 18))
        XCTAssertEqual(ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 23, 8), hasTime: true, frequency: .daily, now: now, calendar: c), date(c, 2026, 12, 24, 8))
        XCTAssertEqual(ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 30, 8), hasTime: true, frequency: .daily, now: now, calendar: c), date(c, 2026, 12, 31, 8))
    }

    func testCompletingDateOnlyDailyChoreOverdueLandsOnToday() {
        let c = cal("America/Chicago")
        let next = ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 15), hasTime: false, frequency: .daily, now: date(c, 2026, 12, 23, 21), calendar: c)
        XCTAssertEqual(c.startOfDay(for: next), date(c, 2026, 12, 23))
        let onTime = ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 23), hasTime: false, frequency: .daily, now: date(c, 2026, 12, 23, 21), calendar: c)
        XCTAssertEqual(c.startOfDay(for: onTime), date(c, 2026, 12, 24))
    }

    func testCompletingWeeklyChoreMissedForWeeksKeepsItsWeekdayAndIsNotPast() {
        let c = cal("America/Chicago")
        // Sunday chore, last due Dec 6 2026 (Sunday), completed Wed Dec 23.
        let next = ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 6, 9), hasTime: true, frequency: .weekly(weekday: 1), now: date(c, 2026, 12, 23, 10), calendar: c)
        XCTAssertEqual(next, date(c, 2026, 12, 27, 9))
    }

    func testOverdueChoreCatchUpAcrossYearBoundaryAndDSTKeepsClockTime() {
        let c = cal("America/Chicago")
        let yearEnd = ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2026, 12, 28, 7, 30), hasTime: true, frequency: .daily, now: date(c, 2027, 1, 1, 12), calendar: c)
        XCTAssertEqual(yearEnd, date(c, 2027, 1, 2, 7, 30))
        let dst = ChoreSchedule.nextDueAfterCompletion(dueDate: date(c, 2027, 3, 10, 7, 30), hasTime: true, frequency: .daily, now: date(c, 2027, 3, 14, 12), calendar: c)
        XCTAssertEqual(dst, date(c, 2027, 3, 15, 7, 30))
    }

    func testChoreWithNoDueDateCompletedNowGoesToNextTurn() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 10)
        XCTAssertEqual(ChoreSchedule.nextDueAfterCompletion(dueDate: now, hasTime: true, frequency: .daily, now: now, calendar: c), date(c, 2026, 12, 24, 10))
    }

    // MARK: - Kids

    func testFutureLogReadsAsJustNowNotNegative() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(3600), to: now), "Just now")
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(86400 * 3), to: now), "Just now")
    }

    func testVeryOldLogReadsInDays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(JackSummary.shortTimeSince(from: now.addingTimeInterval(-31 * 86400), to: now), "31d ago")
        XCTAssertEqual(JackSummary.timeSince(from: now.addingTimeInterval(-400 * 86400), to: now), "400 days ago")
    }

    func testAskAcrossChildrenNoKidsOneKidAndNamedKid() {
        XCTAssertEqual(AskKidResolver.actionTarget(named: nil, question: "log a feed", kids: []), .noKids)
        let a = AskKidRef(id: "a", name: "Nora")
        let b = AskKidRef(id: "b", name: "Theo")
        XCTAssertEqual(AskKidResolver.actionTarget(named: nil, question: "log a feed", kids: [a]), .kid(a))
        XCTAssertEqual(AskKidResolver.actionTarget(named: nil, question: "log a feed for Theo", kids: [a, b]), .kid(b))
        XCTAssertEqual(AskKidResolver.actionTarget(named: nil, question: "log a feed", kids: [a, b]), .askWhich(names: ["Nora", "Theo"]))
        XCTAssertEqual(AskKidResolver.readTargets(for: "how did they sleep", kids: [a, b]), [a, b])
        XCTAssertEqual(AskKidResolver.readTargets(for: "how did Nora sleep", kids: [a, b]), [a])
    }

    func testAskWithKidsSharingAFirstNameNeedsTheFullName() {
        let a = AskKidRef(id: "a", name: "Sam Lee")
        let b = AskKidRef(id: "b", name: "Sam Kim")
        XCTAssertEqual(AskKidResolver.mentioned(in: "log feed for Sam", kids: [a, b]).count, 0)
        XCTAssertEqual(AskKidResolver.mentioned(in: "log feed for Sam Kim", kids: [a, b]), [b])
    }

    func testAskKidNamesWithAccentsAndEmoji() {
        let a = AskKidRef(id: "a", name: "Zoë")
        let b = AskKidRef(id: "b", name: "Milo")
        XCTAssertEqual(AskKidResolver.mentioned(in: "did zoe eat?", kids: [a, b]), [a])
    }

    func testWhichKidMessageForThreeKids() {
        XCTAssertEqual(AskKidResolver.askWhichMessage(names: ["A", "B", "C"]), "Which kid is this for? A, B, or C.")
        XCTAssertEqual(AskKidResolver.askWhichMessage(names: []), "Which kid is this for?")
    }

    func testNapWindowIgnoresFutureSleepEndsAndVeryOldWakes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(NapWindowEstimate.nextWindow(lastWake: now.addingTimeInterval(-3 * 86400), typicalWakeWindowMinutes: 120, now: now))
        XCTAssertNil(NapWindowEstimate.nextWindow(lastWake: nil, typicalWakeWindowMinutes: 120, now: now))
    }

    // MARK: - Premium

    func testHouseholdPremiumExpiryBoundaryAndNil() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(Entitlements.householdPremiumActive(until: nil, now: now))
        XCTAssertFalse(Entitlements.householdPremiumActive(until: now, now: now))
        XCTAssertTrue(Entitlements.householdPremiumActive(until: now.addingTimeInterval(1), now: now))
        XCTAssertTrue(Entitlements.householdPremiumActive(until: .distantFuture, now: now))
    }

    func testLifetimeSharedPremiumStaysActiveYearsLater() {
        XCTAssertTrue(Entitlements.householdPremiumActive(until: .distantFuture, now: Date(timeIntervalSince1970: 4_000_000_000)))
    }

    func testFreeHistoryCutoffAcrossYearBoundaryAndLeapDay() {
        let c = cal("America/Chicago")
        XCTAssertEqual(Entitlements.freeHistoryCutoff(calendar: c, now: date(c, 2027, 1, 3, 10)), date(c, 2026, 12, 28))
        XCTAssertEqual(Entitlements.freeHistoryCutoff(calendar: c, now: date(c, 2028, 3, 2, 10)), date(c, 2028, 2, 25))
    }

    func testTrialOfferNotRepeatedAndNotForPremiumOrDemo() {
        XCTAssertTrue(TrialOfferPolicy.shouldOffer(hasShownTrialOffer: false, isPremiumActive: false, isDemoActive: false))
        XCTAssertFalse(TrialOfferPolicy.shouldOffer(hasShownTrialOffer: true, isPremiumActive: false, isDemoActive: false))
        XCTAssertFalse(TrialOfferPolicy.shouldOffer(hasShownTrialOffer: false, isPremiumActive: true, isDemoActive: false))
    }

    // MARK: - Localization

    func testTimeLabelHonors24HourLocales() {
        let de = cal("Europe/Berlin", locale: "de_DE")
        let us = cal("America/Chicago", locale: "en_US")
        let d = date(de, 2026, 12, 23, 18, 5)
        XCTAssertEqual(JackSummary.timeLabel(d, calendar: de), "18:05")
        XCTAssertEqual(JackSummary.timeLabel(date(de, 2026, 12, 23, 0, 5), calendar: de), "00:05")
        XCTAssertEqual(JackSummary.timeLabel(date(us, 2026, 12, 23, 18, 5), calendar: us), "6:05 PM")
        XCTAssertEqual(JackSummary.timeLabel(date(us, 2026, 12, 23, 0, 5), calendar: us), "12:05 AM")
        XCTAssertEqual(JackSummary.timeLabel(date(us, 2026, 12, 23, 12, 0), calendar: us), "12:00 PM")
    }

    func testUKLocaleUses24HourOr12HourConsistentlyWithItsHourCycle() {
        let gb = cal("Europe/London", locale: "en_GB")
        let label = JackSummary.timeLabel(date(gb, 2026, 12, 23, 18, 5), calendar: gb)
        XCTAssertTrue(label == "18:05" || label == "6:05 PM", label)
    }

    func testNonGregorianUserCalendarStillGetsGregorianDayMath() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        let d = date(buddhist, 2026, 12, 31, 12)
        let days = WeekCalendar.days(containing: d, calendar: buddhist)
        XCTAssertEqual(days.count, 7)
    }

    // MARK: - Pantry

    func testUseByAcrossYearBoundaryAndDST() {
        let c = cal("America/Chicago")
        XCTAssertEqual(UseByStatus.evaluate(date(c, 2026, 12, 31), now: date(c, 2027, 1, 1, 0, 1), calendar: c), .expired)
        XCTAssertEqual(UseByStatus.evaluate(date(c, 2027, 3, 15), now: date(c, 2027, 3, 13, 23), calendar: c), .soon)
        XCTAssertEqual(UseByStatus.evaluate(date(c, 2027, 11, 7), now: date(c, 2027, 11, 7, 23, 30), calendar: c), .soon)
    }

    // MARK: - Accessibility

    func testGreetingStacksWeatherAtAccessibilitySizes() {
        XCTAssertTrue(HomeGreetingLayout.stacksWeather(accessibilitySize: true))
        XCTAssertFalse(HomeGreetingLayout.stacksWeather(accessibilitySize: false, availableWidth: 390))
        XCTAssertTrue(HomeGreetingLayout.stacksWeather(accessibilitySize: false, availableWidth: 320))
    }

    func testGreetingWithVeryLongOrBlankName() {
        XCTAssertNil(HomeGreeting.firstName(from: "   "))
        XCTAssertNil(HomeGreeting.firstName(from: nil))
        XCTAssertEqual(HomeGreeting.firstName(from: "Mary Jane Watson"), "Mary")
    }

    // MARK: - Sunday reset

    func testSundayResetOnlyOfferedOnSundayAndNotTwice() {
        let c = cal("America/Chicago")
        let sunday = date(c, 2026, 12, 27, 10)
        XCTAssertTrue(SundayReset.shouldOfferOnHome(now: sunday, lastCompleted: nil, calendar: c))
        XCTAssertFalse(SundayReset.shouldOfferOnHome(now: sunday, lastCompleted: date(c, 2026, 12, 27, 8), calendar: c))
        XCTAssertTrue(SundayReset.shouldOfferOnHome(now: sunday, lastCompleted: date(c, 2026, 12, 20, 8), calendar: c))
        XCTAssertFalse(SundayReset.shouldOfferOnHome(now: date(c, 2026, 12, 28, 10), lastCompleted: nil, calendar: c))
    }

    // MARK: - Memories / monthly birthdays

    func testOnThisDayMonthEndRuleAndFutureEntries() {
        let c = cal("America/Chicago")
        XCTAssertEqual(OnThisDay.monthsAgo(from: date(c, 2026, 1, 31), to: date(c, 2026, 2, 28), calendar: c), 1)
        XCTAssertNil(OnThisDay.monthsAgo(from: date(c, 2026, 1, 31), to: date(c, 2026, 2, 27), calendar: c))
        XCTAssertEqual(OnThisDay.monthsAgo(from: date(c, 2025, 12, 23), to: date(c, 2026, 12, 23), calendar: c), 12)
        XCTAssertNil(OnThisDay.monthsAgo(from: date(c, 2027, 1, 23), to: date(c, 2026, 12, 23), calendar: c))
        XCTAssertNil(OnThisDay.monthsAgo(from: date(c, 2026, 12, 23), to: date(c, 2026, 12, 23), calendar: c))
        XCTAssertEqual(OnThisDay.label(monthsAgo: 12), "1 year ago today")
        XCTAssertEqual(OnThisDay.label(monthsAgo: 24), "2 years ago today")
    }

    func testLeapDayBirthdayMonthlyPromptLandsOnFeb28InNonLeapYears() {
        let c = cal("America/Chicago")
        XCTAssertEqual(MonthlyBirthday.monthsOldToday(birthDate: date(c, 2028, 2, 29), today: date(c, 2029, 2, 28), calendar: c), 12)
        XCTAssertEqual(MonthlyBirthday.monthsOldToday(birthDate: date(c, 2028, 2, 29), today: date(c, 2028, 3, 29), calendar: c), 1)
    }

    func testNextMonthlyBirthdayIsAlwaysInTheFutureAndAt9AM() {
        let c = cal("America/Chicago")
        let birth = date(c, 2026, 3, 31)
        for now in [date(c, 2026, 4, 30, 10), date(c, 2026, 12, 31, 23), date(c, 2028, 2, 29, 8), date(c, 2029, 6, 15)] {
            let next = MonthlyBirthday.next(birthDate: birth, after: now, calendar: c)
            XCTAssertNotNil(next)
            if let next {
                XCTAssertGreaterThan(next.date, now)
                XCTAssertEqual(c.component(.hour, from: next.date), 9)
                XCTAssertTrue(MonthlyBirthday.shouldPrompt(months: next.months))
            }
        }
    }

    func testMonthlyBirthdayPromptsStopAfterTwoYearsExceptWholeYears() {
        XCTAssertTrue(MonthlyBirthday.shouldPrompt(months: 24))
        XCTAssertFalse(MonthlyBirthday.shouldPrompt(months: 25))
        XCTAssertTrue(MonthlyBirthday.shouldPrompt(months: 36))
        XCTAssertFalse(MonthlyBirthday.shouldPrompt(months: 0))
    }

    // MARK: - Partner heads-up / sync

    func testPartnerHeadsUpIgnoresFirstLookOwnLogsAndStaleLogs() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let current = ["new": now.addingTimeInterval(-60), "mine": now, "old": now.addingTimeInterval(-3 * 3600), "seen": now]
        XCTAssertEqual(PartnerHeadsUp.newPartnerLogKeys(previousKeys: nil, current: current, localKeys: [], now: now), [])
        XCTAssertEqual(PartnerHeadsUp.newPartnerLogKeys(previousKeys: ["seen"], current: current, localKeys: ["mine"], now: now), ["new"])
        XCTAssertEqual(PartnerHeadsUp.newPartnerCompletions(previousCompleted: nil, currentCompleted: ["a"], localIDs: []), [])
        XCTAssertEqual(PartnerHeadsUp.newPartnerCompletions(previousCompleted: ["a"], currentCompleted: ["a", "b", "c"], localIDs: ["c"]), ["b"])
    }

    func testHeadsUpDuringQuietHoursWaitsUntilQuietEndsAcrossDSTAndYearEnd() {
        let c = cal("America/Chicago")
        let nye = date(c, 2026, 12, 31, 23, 30)
        let delivered = PartnerHeadsUp.deliveryDate(now: nye, lastFired: nil, startHour: 22, endHour: 7, calendar: c)
        XCTAssertEqual(delivered, date(c, 2027, 1, 1, 7))
        let springNight = date(c, 2027, 3, 14, 1, 30)
        let springDelivered = PartnerHeadsUp.deliveryDate(now: springNight, lastFired: nil, startHour: 22, endHour: 7, calendar: c)
        XCTAssertEqual(springDelivered, date(c, 2027, 3, 14, 7))
        let noon = date(c, 2026, 12, 23, 12)
        XCTAssertEqual(PartnerHeadsUp.deliveryDate(now: noon, lastFired: nil, startHour: 22, endHour: 7, calendar: c), noon)
    }

    func testHeadsUpTitleFallsBackWhenPartnerNameBlank() {
        XCTAssertEqual(PartnerHeadsUp.title(partnerName: "  "), "Your partner")
        XCTAssertEqual(PartnerHeadsUp.title(partnerName: nil), "Your partner")
        XCTAssertNil(PartnerHeadsUp.body([], calendar: .current))
    }

    func testCompletedSnapshotIsBoundedAndNewestFirst() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let items = (0..<1200).map { (id: "i\($0)", completedAt: Optional(base.addingTimeInterval(Double($0)))) }
        let snap = PartnerHeadsUp.completedSnapshot(items)
        XCTAssertEqual(snap.count, PartnerHeadsUp.completedSnapshotLimit)
        XCTAssertEqual(snap.first, "i1199")
    }

    // MARK: - CloudKit merge conflicts

    private func jsonText<T: Encodable>(_ v: T) -> String {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        return String(data: try! e.encode(v), encoding: .utf8)!
    }
    private func syncRecord(_ p: String, _ t: TimeInterval) -> FamilyExtraRecord { FamilyExtraRecord(key: "k", payload: p, updatedAt: Date(timeIntervalSince1970: t)) }
    private func decodeItem(_ p: String) throws -> HouseholdListRecord {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(HouseholdListRecord.self, from: Data(p.utf8))
    }

    func testMergeKeepsTitleFromOnePhoneAndDueDateFromTheOther() throws {
        let base = HouseholdListRecord(id: "t1", bucket: .house, title: "Dishes", dueDate: Date(timeIntervalSince1970: 1_800_000_000))
        var local = base; local.title = "Dishes and pans"
        var remote = base; remote.dueDate = Date(timeIntervalSince1970: 1_800_090_000)
        let merged = FamilyRecordMerge.resolve(local: syncRecord(jsonText(local), 20), remote: syncRecord(jsonText(remote), 10), basePayload: jsonText(base))
        let item = try decodeItem(merged.payload)
        XCTAssertEqual(item.title, "Dishes and pans")
        // Date-only due dates are read back as noon on their calendar day (see DateOnlyDue).
        XCTAssertEqual(item.dueDate.map { Calendar.current.startOfDay(for: $0) }, Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_090_000)))
    }

    func testMergeSameFieldChangedOnBothPhonesUsesNewerWrite() throws {
        let base = HouseholdListRecord(id: "t1", bucket: .house, title: "Dishes")
        var local = base; local.title = "Local"
        var remote = base; remote.title = "Remote"
        let newerRemote = FamilyRecordMerge.resolve(local: syncRecord(jsonText(local), 10), remote: syncRecord(jsonText(remote), 20), basePayload: jsonText(base))
        XCTAssertEqual(try decodeItem(newerRemote.payload).title, "Remote")
        let newerLocal = FamilyRecordMerge.resolve(local: syncRecord(jsonText(local), 30), remote: syncRecord(jsonText(remote), 20), basePayload: jsonText(base))
        XCTAssertEqual(try decodeItem(newerLocal.payload).title, "Local")
    }

    func testMergeWithoutBaseFallsBackToNewerWrite() throws {
        var a = HouseholdListRecord(id: "t1", bucket: .house, title: "A")
        a.notes = "x"
        let b = HouseholdListRecord(id: "t1", bucket: .house, title: "B")
        let merged = FamilyRecordMerge.resolve(local: syncRecord(jsonText(a), 5), remote: syncRecord(jsonText(b), 9), basePayload: nil)
        XCTAssertEqual(try decodeItem(merged.payload).title, "B")
    }

    func testMergeKeepsEmojiAndVeryLongTitles() throws {
        let long = String(repeating: "x", count: 5000)
        let base = HouseholdListRecord(id: "t1", bucket: .groceries, title: "Milk")
        var local = base; local.title = "🍼 " + long
        var remote = base; remote.isCompleted = true
        let merged = FamilyRecordMerge.resolve(local: syncRecord(jsonText(local), 20), remote: syncRecord(jsonText(remote), 10), basePayload: jsonText(base))
        let item = try decodeItem(merged.payload)
        XCTAssertEqual(item.title, "🍼 " + long)
        XCTAssertTrue(item.isCompleted)
    }

    func testMergeClearingADueDateOnOnePhoneSurvives() throws {
        let base = HouseholdListRecord(id: "t1", bucket: .house, title: "Dishes", dueDate: Date(timeIntervalSince1970: 1_800_000_000))
        var local = base; local.dueDate = nil
        var remote = base; remote.title = "Dishes tonight"
        let merged = FamilyRecordMerge.resolve(local: syncRecord(jsonText(local), 20), remote: syncRecord(jsonText(remote), 10), basePayload: jsonText(base))
        let item = try decodeItem(merged.payload)
        XCTAssertNil(item.dueDate)
        XCTAssertEqual(item.title, "Dishes tonight")
    }

    // MARK: - Pregnancy tracker

    func testPregnancyProgressClampsFarFutureAndPastDueDates() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 15)
        let far = PregnancyTracker.progress(dueDate: date(c, 2030, 1, 1), now: now, calendar: c)
        XCTAssertEqual(far.week, 0)
        let past = PregnancyTracker.progress(dueDate: date(c, 2026, 12, 1), now: now, calendar: c)
        XCTAssertEqual(past.week, 40)
        XCTAssertEqual(past.daysToGo, -22)
        let due = PregnancyTracker.progress(dueDate: date(c, 2026, 12, 23, 2), now: now, calendar: c)
        XCTAssertEqual(due.daysToGo, 0)
        XCTAssertEqual(due.week, 40)
    }

    func testPregnancyDaysToGoAcrossDSTIsWholeDays() {
        let c = cal("America/Chicago")
        let p = PregnancyTracker.progress(dueDate: date(c, 2027, 3, 20), now: date(c, 2027, 3, 10, 23), calendar: c)
        XCTAssertEqual(p.daysToGo, 10)
        let fall = PregnancyTracker.progress(dueDate: date(c, 2027, 11, 10), now: date(c, 2027, 11, 3, 1), calendar: c)
        XCTAssertEqual(fall.daysToGo, 7)
    }

    func testTrimesterBoundaries() {
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 13), 1)
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 14), 2)
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 27), 2)
        XCTAssertEqual(PregnancyTracker.trimester(forWeek: 28), 3)
    }

    // MARK: - Ask fallback parser (used when the on-device model is unavailable)

    func testAskParserHandlesEmptyWhitespaceEmojiAndVeryLongInput() {
        _ = AskCommandParser.parse("")
        _ = AskCommandParser.parse("   \n ")
        _ = AskCommandParser.parse("🍼🍼🍼")
        _ = AskCommandParser.parse(String(repeating: "add milk and eggs ", count: 500))
        _ = AskCommandParser.parse("¿Qué hay para cenar? 日本語")
    }

    func testAskParserGroceryAddSplitsMultipleItems() {
        let command = AskCommandParser.parse("add milk, eggs and bread to groceries")
        if case let .addGroceries(items) = command {
            XCTAssertEqual(items.map { $0.lowercased() }, ["milk", "eggs", "bread"])
        } else {
            XCTFail("unexpected \(command)")
        }
    }

    // MARK: - Ask daily brief / instant answers

    func testBriefDayLineEmptyDayIsNilAndFutureLastFeedDoesNotGoNegative() {
        let c = cal("America/Chicago")
        let now = date(c, 2026, 12, 23, 14)
        XCTAssertNil(AskDailyBrief.dayLine(AskDailyBriefInput(now: now, calendar: c)))
        let future = AskDailyBrief.dayLine(AskDailyBriefInput(now: now, calendar: c, kidName: "Nora", kidCount: 1, lastFeedDate: now.addingTimeInterval(1800)))
        XCTAssertEqual(future, "Fed just now")
    }

    func testBriefSuggestionsForMultipleKidsWithoutSelectedNameAndZeroLimit() {
        let c = cal("America/Chicago")
        let input = AskDailyBriefInput(now: date(c, 2026, 12, 23, 9), calendar: c, kidCount: 2, groceryCount: 3)
        XCTAssertTrue(AskDailyBrief.suggestions(input).contains("When did each kid last eat?"))
        XCTAssertTrue(AskDailyBrief.suggestions(input, limit: 0).isEmpty)
        XCTAssertLessThanOrEqual(AskDailyBrief.suggestions(input, limit: 2).count, 2)
    }

    func testBriefGreetingBoundariesAtNightAndEarlyMorning() {
        let c = cal("America/Chicago")
        let late = AskDailyBrief.greeting(for: date(c, 2026, 12, 31, 23, 30), calendar: c)
        let early = AskDailyBrief.greeting(for: date(c, 2027, 1, 1, 3), calendar: c)
        XCTAssertEqual(late, early)
        XCTAssertNotEqual(AskDailyBrief.greeting(for: date(c, 2027, 1, 1, 6), calendar: c), early)
    }

    func testBriefHeadlineWithBlankNameHasNoComma() {
        let c = cal("America/Chicago")
        let text = AskDailyBrief.headline(AskDailyBriefInput(now: date(c, 2026, 12, 23, 9), calendar: c, userFirstName: "  "))
        XCTAssertFalse(text.contains(","), text)
    }

    // MARK: - Voice

    func testVoiceSpokenTextTruncatesVeryLongRepliesAndStripsMarkdown() {
        let long = String(repeating: "This is a sentence. ", count: 300)
        XCTAssertLessThanOrEqual(VoiceSpeech.spoken(from: long).count, long.count)
        XCTAssertFalse(VoiceSpeech.spoken(from: "**Milk** and _eggs_").contains("*"))
        XCTAssertEqual(VoiceSpeech.spoken(from: ""), "")
    }
}
