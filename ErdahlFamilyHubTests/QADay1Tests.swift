import XCTest
@testable import ErdahlFamilyHub

/// Day-1 pre-launch QA: multi-kid weekly wins, partner heads-ups held over
/// the 3 AM mode window (including both 2026–27 US DST changes), the capped
/// completed-id snapshot, and the Today widget naming the child.
final class QADay1Tests: XCTestCase {
    private func chicago() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: - Weekly wins across kids

    func testOtherKidIDsSkipsFirstKidAndDuplicates() {
        XCTAssertEqual(EngagementStreaks.otherKidIDs(allKidIDs: ["a", "b", "c", "b"], firstKidID: "a"), ["b", "c"])
        XCTAssertEqual(EngagementStreaks.otherKidIDs(allKidIDs: ["a"], firstKidID: "a"), [])
        XCTAssertEqual(EngagementStreaks.otherKidIDs(allKidIDs: [], firstKidID: nil), [])
    }

    func testSecondKidsLogsCountTowardStreak() {
        let calendar = chicago()
        let now = date(calendar, 2026, 11, 18, 20)
        // First kid logged Mon + Wed, second kid logged Tue: a 3-day streak
        // only when both kids' logs are combined.
        let firstKid = [date(calendar, 2026, 11, 16, 9), date(calendar, 2026, 11, 18, 9)]
        let secondKid = [date(calendar, 2026, 11, 17, 9)]
        let onlyFirst = EngagementStreaks.make(feedDates: firstKid, diaperDates: [], sleepDates: [], completedTodoDates: [], now: now, calendar: calendar)
        let both = EngagementStreaks.make(feedDates: firstKid + secondKid, diaperDates: [], sleepDates: [], completedTodoDates: [], now: now, calendar: calendar)
        XCTAssertEqual(onlyFirst.currentStreak, 1)
        XCTAssertEqual(both.currentStreak, 3)
        XCTAssertEqual(both.logsThisWeek, 3)
    }

    func testStreakSurvivesFallBackAndSpringForwardDays() {
        let calendar = chicago()
        // Oct 31 – Nov 2 2026 spans the 25-hour Nov 1.
        let fall = [date(calendar, 2026, 10, 31, 23, 30), date(calendar, 2026, 11, 1, 1, 30), date(calendar, 2026, 11, 2, 0, 10)]
        let fallStats = EngagementStreaks.make(feedDates: fall, diaperDates: [], sleepDates: [], completedTodoDates: [], now: date(calendar, 2026, 11, 2, 8), calendar: calendar)
        XCTAssertEqual(fallStats.currentStreak, 3)
        XCTAssertEqual(fallStats.bestStreak, 3)
        // Mar 7 – 9 2027 spans the 23-hour Mar 8.
        let spring = [date(calendar, 2027, 3, 7, 23), date(calendar, 2027, 3, 8, 3, 15), date(calendar, 2027, 3, 9, 6)]
        let springStats = EngagementStreaks.make(feedDates: spring, diaperDates: [], sleepDates: [], completedTodoDates: [], now: date(calendar, 2027, 3, 9, 7), calendar: calendar)
        XCTAssertEqual(springStats.currentStreak, 3)
        XCTAssertEqual(springStats.bestStreak, 3)
    }

    // MARK: - Partner heads-ups in 3 AM mode

    func testHeadsUpDuringQuietHoursWaitsUntilWindowEnds() {
        let calendar = chicago()
        let late = date(calendar, 2026, 11, 22, 23, 15)
        let fire = PartnerHeadsUp.deliveryDate(now: late, lastFired: nil, startHour: 22, endHour: 6, calendar: calendar)
        XCTAssertEqual(fire, date(calendar, 2026, 11, 23, 6))
        let earlyMorning = date(calendar, 2026, 11, 23, 3)
        XCTAssertEqual(
            PartnerHeadsUp.deliveryDate(now: earlyMorning, lastFired: nil, startHour: 22, endHour: 6, calendar: calendar),
            date(calendar, 2026, 11, 23, 6)
        )
    }

    func testHeadsUpOutsideQuietHoursStillGoesNowOrAfterThrottle() {
        let calendar = chicago()
        let afternoon = date(calendar, 2026, 11, 22, 14)
        XCTAssertEqual(PartnerHeadsUp.deliveryDate(now: afternoon, lastFired: nil, startHour: 22, endHour: 6, calendar: calendar), afternoon)
        let lastFired = afternoon.addingTimeInterval(-5 * 60)
        XCTAssertEqual(
            PartnerHeadsUp.deliveryDate(now: afternoon, lastFired: lastFired, startHour: 22, endHour: 6, calendar: calendar),
            lastFired.addingTimeInterval(PartnerHeadsUp.minimumInterval)
        )
    }

    func testThrottleThatLandsInQuietHoursIsHeldToMorning() {
        let calendar = chicago()
        let now = date(calendar, 2026, 11, 22, 21, 55)
        let lastFired = date(calendar, 2026, 11, 22, 21, 50)
        // The 20-minute throttle would fire at 10:10 PM, inside the window.
        XCTAssertEqual(
            PartnerHeadsUp.deliveryDate(now: now, lastFired: lastFired, startHour: 22, endHour: 6, calendar: calendar),
            date(calendar, 2026, 11, 23, 6)
        )
    }

    func testQuietEndKeepsWallClockAcrossDST() {
        let calendar = chicago()
        // Night of Oct 31 → Nov 1 2026 (fall back): still 6:00 AM local.
        let fallNight = date(calendar, 2026, 10, 31, 23)
        let fallEnd = PartnerHeadsUp.quietEnd(after: fallNight, startHour: 22, endHour: 6, calendar: calendar)
        XCTAssertEqual(fallEnd.map { calendar.component(.hour, from: $0) }, 6)
        XCTAssertEqual(fallEnd.map { calendar.component(.day, from: $0) }, 1)
        // Night of Mar 7 → Mar 8 2027 (spring forward): still 6:00 AM local.
        let springNight = date(calendar, 2027, 3, 7, 23)
        let springEnd = PartnerHeadsUp.quietEnd(after: springNight, startHour: 22, endHour: 6, calendar: calendar)
        XCTAssertEqual(springEnd.map { calendar.component(.hour, from: $0) }, 6)
        XCTAssertEqual(springEnd.map { calendar.component(.day, from: $0) }, 8)
        // A window ending at 2 AM on spring-forward night (2 AM doesn't exist)
        // still resolves to a real time that morning instead of nil.
        let missingHourEnd = PartnerHeadsUp.quietEnd(after: springNight, startHour: 22, endHour: 2, calendar: calendar)
        XCTAssertNotNil(missingHourEnd)
        if let missingHourEnd {
            XCTAssertGreaterThan(missingHourEnd, springNight)
            XCTAssertLessThan(missingHourEnd.timeIntervalSince(springNight), 6 * 60 * 60)
        }
    }

    func testNoQuietWindowNeverHolds() {
        let calendar = chicago()
        let night = date(calendar, 2026, 11, 22, 3)
        XCTAssertNil(PartnerHeadsUp.quietEnd(after: night, startHour: 0, endHour: 0, calendar: calendar))
        XCTAssertEqual(PartnerHeadsUp.deliveryDate(now: night, lastFired: nil, startHour: 0, endHour: 0, calendar: calendar), night)
    }

    func testHeldActivitiesSurviveAnEncodeDecodeRoundTrip() throws {
        let items: [PartnerActivity] = [
            .logged(what: "a feed", at: Date(timeIntervalSince1970: 1_800_000_000)),
            .checkedOff(title: "Milk")
        ]
        let data = try JSONEncoder().encode(items)
        XCTAssertEqual(try JSONDecoder().decode([PartnerActivity].self, from: data), items)
    }

    func testOvernightBatchBodyCountsEverything() {
        let calendar = chicago()
        let items: [PartnerActivity] = [
            .logged(what: "a feed", at: date(calendar, 2026, 11, 23, 2)),
            .logged(what: "a diaper change", at: date(calendar, 2026, 11, 23, 2, 10)),
            .checkedOff(title: "Wipes")
        ]
        XCTAssertEqual(PartnerHeadsUp.body(items, calendar: calendar), "Logged 2 things and checked off 1 item.")
    }

    // MARK: - Completed-id snapshot cap

    func testCompletedSnapshotKeepsNewestAndCaps() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let items: [(id: String, completedAt: Date?)] = (0..<600).map { (id: "id\($0)", completedAt: base.addingTimeInterval(Double($0))) }
            + [(id: "undated", completedAt: nil)]
        let snapshot = PartnerHeadsUp.completedSnapshot(items)
        XCTAssertEqual(snapshot.count, PartnerHeadsUp.completedSnapshotLimit)
        XCTAssertEqual(snapshot.first, "id599")
        XCTAssertFalse(snapshot.contains("undated"))
        XCTAssertFalse(snapshot.contains("id0"))
        XCTAssertEqual(PartnerHeadsUp.completedSnapshot([], limit: 5), [])
    }

    // MARK: - Today widget names the child

    func testTodayWidgetFeedLeadNamesChildOnlyWithSeveralKids() {
        XCTAssertEqual(BrightDoorTodaySummary.feedLead(childName: "Avery Lee", kidCount: 1), "Fed")
        XCTAssertEqual(BrightDoorTodaySummary.feedLead(childName: "Avery Lee", kidCount: 2), "Avery fed")
        XCTAssertEqual(BrightDoorTodaySummary.feedLead(childName: "  ", kidCount: 3), "Fed")
        XCTAssertEqual(BrightDoorTodaySummary.feedLead(childName: nil, kidCount: 2), "Fed")
        XCTAssertEqual(BrightDoorTodaySummary.feedLead(childName: "Avery", kidCount: 0), "Fed")
    }

    // MARK: - Notification budget (iOS keeps 64 pending)

    func testDueAndUseByAlertsShareOneBudgetSoonestFirst() {
        let calendar = chicago()
        let now = date(calendar, 2026, 11, 22, 8)
        let tasks = (1...50).map { index in
            NotifiableTask(
                id: "t\(index)",
                title: "Task \(index)",
                listName: "To-Dos",
                isCompleted: false,
                dueDate: now.addingTimeInterval(Double(index) * 3600),
                dueHasTime: true,
                assignee: nil,
                hasAlarm: false
            )
        }
        let useBy = (1...50).map { index in
            NotifiableUseBy(id: "u\(index)", title: "Item \(index)", useByDate: calendar.date(byAdding: .day, value: index + 1, to: now) ?? now)
        }
        let alerts = TaskNotificationPlan.make(
            tasks: tasks,
            useByItems: useBy,
            identity: .seededBen,
            identityName: "Alex",
            dueAlertsEnabled: true,
            digestEnabled: true,
            digestHour: 18,
            digestMinute: 0,
            now: now,
            calendar: calendar
        )
        let dueAndUseBy = alerts.filter { $0.id.hasPrefix(TaskNotificationPlan.duePrefix) || $0.id.hasPrefix(TaskNotificationPlan.useByPrefix) }
        XCTAssertEqual(dueAndUseBy.count, TaskNotificationPlan.maxDueAlerts)
        XCTAssertLessThanOrEqual(alerts.count, 41)
        // Soonest first: the earliest due to-do is in, the latest use-by is out.
        XCTAssertTrue(dueAndUseBy.contains { $0.id == TaskNotificationPlan.duePrefix + "t1" })
        XCTAssertFalse(dueAndUseBy.contains { $0.id == TaskNotificationPlan.useByPrefix + "u50" })
        let fireDates = dueAndUseBy.map(\.fireDate)
        XCTAssertEqual(fireDates, fireDates.sorted())
    }

    // MARK: - Today widget midnight entry

    func testTodayTimelineAddsExactMidnight() {
        let calendar = chicago()
        let start = date(calendar, 2026, 11, 22, 22, 50)
        let dates = (0...16).map { start.addingTimeInterval(Double($0) * 15 * 60) }
        let withMidnight = BrightDoorTodaySummary.timelineDates(dates, calendar: calendar)
        XCTAssertEqual(withMidnight.count, dates.count + 1)
        XCTAssertTrue(withMidnight.contains(date(calendar, 2026, 11, 23, 0)))
        XCTAssertEqual(withMidnight, withMidnight.sorted())
        // A span that doesn't cross midnight is left alone.
        let morning = (0...16).map { date(calendar, 2026, 11, 22, 8).addingTimeInterval(Double($0) * 15 * 60) }
        XCTAssertEqual(BrightDoorTodaySummary.timelineDates(morning, calendar: calendar), morning)
    }

    func testTodayTimelineMidnightOnDSTNights() {
        let calendar = chicago()
        for (year, month, day) in [(2026, 10, 31), (2027, 3, 7)] {
            let start = date(calendar, year, month, day, 22, 5)
            let dates = (0...16).map { start.addingTimeInterval(Double($0) * 15 * 60) }
            let result = BrightDoorTodaySummary.timelineDates(dates, calendar: calendar)
            let midnight = result.first { !dates.contains($0) }
            XCTAssertNotNil(midnight)
            if let midnight {
                XCTAssertEqual(calendar.component(.hour, from: midnight), 0)
                XCTAssertEqual(calendar.component(.minute, from: midnight), 0)
            }
        }
    }

    // MARK: - Monthly birthdays on the 29th–31st

    func testMonthlyBirthdayForA31stBabyLandsOnMonthEnd() {
        let calendar = chicago()
        let birth = date(calendar, 2026, 1, 31, 4)
        let next = MonthlyBirthday.next(birthDate: birth, after: date(calendar, 2026, 2, 1, 12), calendar: calendar)
        XCTAssertEqual(next?.months, 1)
        XCTAssertEqual(next.map { calendar.component(.month, from: $0.date) }, 2)
        XCTAssertEqual(next.map { calendar.component(.day, from: $0.date) }, 28)
        // And the in-app flag agrees that Feb 28 is the 1-month birthday.
        XCTAssertEqual(MonthlyBirthday.monthsOldToday(birthDate: birth, today: date(calendar, 2026, 2, 28, 9), calendar: calendar), 1)
    }

    func testMonthlyBirthdayFiresAtNineAcrossDST() {
        let calendar = chicago()
        let birth = date(calendar, 2026, 10, 8, 13)
        let next = MonthlyBirthday.next(birthDate: birth, after: date(calendar, 2026, 11, 2, 12), calendar: calendar)
        XCTAssertEqual(next.map { calendar.component(.hour, from: $0.date) }, MonthlyBirthday.notificationHour)
        XCTAssertEqual(next.map { calendar.component(.day, from: $0.date) }, 8)
    }
}
