import XCTest
@testable import ErdahlFamilyHub

final class JackSleepPatternTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        now = chicago(2026, 10, 27, 15, 0)
    }

    func testNightsWithDataCountCountsDistinctNightsNotSessions() {
        let sleeps = [
            // One night with a waking in the middle (two sessions, one night).
            sleep(start: chicago(2026, 10, 25, 20, 0), end: chicago(2026, 10, 26, 1, 0)),
            sleep(start: chicago(2026, 10, 26, 2, 0), end: chicago(2026, 10, 26, 6, 0)),
            // A second, separate night with no wakings.
            sleep(start: chicago(2026, 10, 26, 20, 0), end: chicago(2026, 10, 27, 6, 0))
        ]
        let pattern = JackSleepPatternData.make(sleeps: sleeps, now: now, calendar: calendar)
        XCTAssertEqual(pattern.nightsWithDataCount, 2)
    }

    func testSingleNightOnlyCountsAsOneNight() {
        let sleeps = [sleep(start: chicago(2026, 10, 26, 20, 0), end: chicago(2026, 10, 27, 6, 0))]
        let pattern = JackSleepPatternData.make(sleeps: sleeps, now: now, calendar: calendar)
        XCTAssertEqual(pattern.nightsWithDataCount, 1)
        XCTAssertEqual(pattern.typicalNightWakings, 0)
    }

    func testNoNightSleepLeavesCountAtZero() {
        let pattern = JackSleepPatternData.make(sleeps: [], now: now, calendar: calendar)
        XCTAssertEqual(pattern.nightsWithDataCount, 0)
    }

    private func sleep(start: Date, end: Date) -> JackSleepEvent {
        JackSleepEvent(id: UUID().uuidString, start: start, end: end)
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var parts = DateComponents()
        parts.calendar = calendar
        parts.timeZone = calendar.timeZone
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return parts.date!
    }
}
