import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): app shell, onboarding, Home logic.
final class BroadATests: XCTestCase {
    private func chicago() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: - Trial offer (shared by tour Skip and coach-mark finish)

    func testTrialOfferShownOnlyWhenNotShownNotPremiumNotDemo() {
        XCTAssertTrue(TrialOfferPolicy.shouldOffer(hasShownTrialOffer: false, isPremiumActive: false, isDemoActive: false))
        XCTAssertFalse(TrialOfferPolicy.shouldOffer(hasShownTrialOffer: true, isPremiumActive: false, isDemoActive: false))
        XCTAssertFalse(TrialOfferPolicy.shouldOffer(hasShownTrialOffer: false, isPremiumActive: true, isDemoActive: false))
        XCTAssertFalse(TrialOfferPolicy.shouldOffer(hasShownTrialOffer: false, isPremiumActive: false, isDemoActive: true))
    }

    // MARK: - Night mode window

    func testNightModeWindowWrapsOvernightStartInclusiveEndExclusive() {
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 22, startHour: 22, endHour: 6))
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 0, startHour: 22, endHour: 6))
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 5, startHour: 22, endHour: 6))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 6, startHour: 22, endHour: 6))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 21, startHour: 22, endHour: 6))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 12, startHour: 9, endHour: 9))
        XCTAssertTrue(NightModeSchedule.isWithinWindow(hour: 9, startHour: 9, endHour: 17))
        XCTAssertFalse(NightModeSchedule.isWithinWindow(hour: 17, startHour: 9, endHour: 17))
    }

    func testNightModeAutoUsesTheGivenCalendarsTimeZone() {
        let calendar = chicago()
        let lateNight = date(calendar, 2026, 11, 30, 23, 30)
        let noon = date(calendar, 2026, 11, 30, 12)
        XCTAssertTrue(NightModeSchedule.isActive(setting: .auto, now: lateNight, startHour: 22, endHour: 6, calendar: calendar))
        XCTAssertFalse(NightModeSchedule.isActive(setting: .auto, now: noon, startHour: 22, endHour: 6, calendar: calendar))
        XCTAssertTrue(NightModeSchedule.isActive(setting: .on, now: noon, startHour: 22, endHour: 6, calendar: calendar))
        XCTAssertFalse(NightModeSchedule.isActive(setting: .off, now: lateNight, startHour: 22, endHour: 6, calendar: calendar))
    }

    // MARK: - Engagement streaks

    func testStreakStaysAliveWhenTodayHasNoActivityYet() {
        let calendar = chicago()
        let now = date(calendar, 2026, 11, 30, 8)
        let days = EngagementStreaks.activeDays(
            logDates: [date(calendar, 2026, 11, 28, 9), date(calendar, 2026, 11, 29, 23, 59)],
            completionDates: [], calendar: calendar)
        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: days, now: now, calendar: calendar), 2)
    }

    func testStreakIsZeroWhenNeitherTodayNorYesterdayActive() {
        let calendar = chicago()
        let now = date(calendar, 2026, 11, 30, 8)
        let days = EngagementStreaks.activeDays(logDates: [date(calendar, 2026, 11, 28)], completionDates: [], calendar: calendar)
        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: days, now: now, calendar: calendar), 0)
        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: [], now: now, calendar: calendar), 0)
    }

    func testStreakAndBestStreakSurviveSpringForward() {
        // March 8, 2026 is 23 hours long in Chicago.
        let calendar = chicago()
        let logs = [date(calendar, 2026, 3, 7, 22), date(calendar, 2026, 3, 8, 3, 30), date(calendar, 2026, 3, 9, 1)]
        let days = EngagementStreaks.activeDays(logDates: logs, completionDates: [], calendar: calendar)
        XCTAssertEqual(days.count, 3)
        XCTAssertEqual(EngagementStreaks.bestStreak(activeDays: days, calendar: calendar), 3)
        XCTAssertEqual(EngagementStreaks.currentStreak(activeDays: days, now: date(calendar, 2026, 3, 9, 20), calendar: calendar), 3)
    }

    func testStreakAndBestStreakSurviveFallBack() {
        // November 1, 2026 is 25 hours long in Chicago.
        let calendar = chicago()
        let logs = [date(calendar, 2026, 10, 31, 23), date(calendar, 2026, 11, 1, 1, 30), date(calendar, 2026, 11, 2, 0, 5)]
        let days = EngagementStreaks.activeDays(logDates: logs, completionDates: [], calendar: calendar)
        XCTAssertEqual(EngagementStreaks.bestStreak(activeDays: days, calendar: calendar), 3)
    }

    func testSeveralLogsOnOneDayCountOnceAndCompletionsCount() {
        let calendar = chicago()
        let days = EngagementStreaks.activeDays(
            logDates: [date(calendar, 2026, 11, 30, 1), date(calendar, 2026, 11, 30, 23, 59)],
            completionDates: [date(calendar, 2026, 11, 29, 0, 0)], calendar: calendar)
        XCTAssertEqual(days.count, 2)
    }

    func testCurrentWeekFollowsMondayStartLocale() {
        var calendar = chicago()
        calendar.firstWeekday = 2
        let sunday = date(calendar, 2026, 11, 29, 18)
        let week = EngagementStreaks.currentWeek(containing: sunday, calendar: calendar)
        XCTAssertEqual(week.start, date(calendar, 2026, 11, 23, 0))
        XCTAssertEqual(week.end, date(calendar, 2026, 11, 30, 0))
        XCTAssertTrue(week.contains(sunday))
    }

    func testCurrentWeekSundayStartAcrossYearBoundary() {
        var calendar = chicago()
        calendar.firstWeekday = 1
        let newYearsDay = date(calendar, 2027, 1, 1, 9)
        let week = EngagementStreaks.currentWeek(containing: newYearsDay, calendar: calendar)
        XCTAssertEqual(week.start, date(calendar, 2026, 12, 27, 0))
        XCTAssertEqual(week.end, date(calendar, 2027, 1, 3, 0))
    }
}
