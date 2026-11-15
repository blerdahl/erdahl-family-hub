import XCTest
@testable import ErdahlFamilyHub

final class JackMonthlyRecapTests: XCTestCase {
    private var calendar: Calendar!
    private var birthdate: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        birthdate = chicago(2026, 10, 2, 12, 0)
    }

    func testLatestCompletedMonthIsZeroBeforeTheFirstBoundary() {
        let now = chicago(2026, 10, 30, 9, 0)
        XCTAssertEqual(
            JackMonthlyRecapCalendar.latestCompletedMonth(birthdate: birthdate, now: now, calendar: calendar),
            0
        )
    }

    func testLatestCompletedMonthAdvancesOnTheMonthBirthday() {
        let onBoundary = chicago(2026, 11, 2, 12, 0)
        XCTAssertEqual(
            JackMonthlyRecapCalendar.latestCompletedMonth(birthdate: birthdate, now: onBoundary, calendar: calendar),
            1
        )

        let twoMonthsLater = chicago(2026, 12, 11, 0, 0)
        XCTAssertEqual(
            JackMonthlyRecapCalendar.latestCompletedMonth(birthdate: birthdate, now: twoMonthsLater, calendar: calendar),
            2
        )
    }

    func testIntervalForMonthCoversOneCalendarMonth() {
        let interval = JackMonthlyRecapCalendar.interval(forMonth: 1, birthdate: birthdate, calendar: calendar)
        XCTAssertEqual(interval?.start, birthdate)
        XCTAssertEqual(interval?.end, chicago(2026, 11, 2, 12, 0))
    }

    func testIntervalForMonthZeroIsNil() {
        XCTAssertNil(JackMonthlyRecapCalendar.interval(forMonth: 0, birthdate: birthdate, calendar: calendar))
    }

    func testMakeFiltersMilestonesToTheMonthAndMarksPhotos() {
        let interval = DateInterval(start: birthdate, end: chicago(2026, 11, 2, 12, 0))
        let inMonth = milestone("in-month", date: chicago(2026, 10, 9, 10, 0), value: "8 lb 1 oz")
        let outOfMonth = milestone("out-of-month", date: chicago(2026, 11, 10, 10, 0), value: "9 lb")

        let recap = JackMonthlyRecap.make(
            monthNumber: 1,
            interval: interval,
            milestoneEntries: [inMonth, outOfMonth],
            memoryEntries: [],
            hasPhoto: { $0 == "in-month" },
            log: nil,
            calendar: calendar,
            preferredUnits: nil,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(recap.milestones.map(\.id), ["in-month"])
        XCTAssertEqual(recap.milestones.first?.hasPhoto, true)
        XCTAssertEqual(recap.photoMilestones.map(\.id), ["in-month"])
        XCTAssertTrue(recap.averages.isEmpty)
        XCTAssertEqual(recap.title(childName: "Jack"), "Jack at 1 month")
    }

    func testMakeComputesPerDayAverages() {
        let start = chicago(2026, 10, 2, 12, 0)
        let end = chicago(2026, 11, 2, 12, 0)
        let interval = DateInterval(start: start, end: end)
        let days = Double(calendar.dateComponents([.day], from: start, to: end).day ?? 31)

        let log = JackPeriodLog(
            feeds: [
                feed("1", at: chicago(2026, 10, 3, 8, 0), amount: 4, units: "oz"),
                feed("2", at: chicago(2026, 10, 3, 12, 0), amount: 4, units: "oz")
            ],
            diapers: [
                JackDiaperEvent(id: "d1", start: chicago(2026, 10, 3, 9, 0), kind: .pee)
            ],
            pumps: [],
            sleeps: [
                JackSleepEvent(
                    id: "s1",
                    start: chicago(2026, 10, 3, 20, 0),
                    end: chicago(2026, 10, 3, 21, 0)
                )
            ],
            skippedRecords: 0
        )

        let recap = JackMonthlyRecap.make(
            monthNumber: 1,
            interval: interval,
            milestoneEntries: [],
            memoryEntries: [],
            hasPhoto: { _ in false },
            log: log,
            calendar: calendar,
            preferredUnits: "oz",
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(recap.averages.feedsPerDayText, "\(oneDecimal(2.0 / days))/day")
        XCTAssertEqual(recap.averages.diapersPerDayText, "\(oneDecimal(1.0 / days))/day")
        XCTAssertEqual(recap.averages.sleepPerDayText, "\(durationLabel(60.0 / days))/day")
        XCTAssertNotNil(recap.averages.milkPerDayText)
        XCTAssertTrue(recap.averages.milkPerDayText?.contains("oz") ?? false)
    }

    func testDiapersPerDayExcludesDryChecks() {
        let start = chicago(2026, 10, 2, 12, 0)
        let end = chicago(2026, 11, 2, 12, 0)
        let interval = DateInterval(start: start, end: end)
        let days = Double(calendar.dateComponents([.day], from: start, to: end).day ?? 31)

        let log = JackPeriodLog(
            feeds: [],
            diapers: [
                JackDiaperEvent(id: "d1", start: chicago(2026, 10, 3, 9, 0), kind: .pee),
                JackDiaperEvent(id: "d2", start: chicago(2026, 10, 3, 12, 0), kind: .dry)
            ],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let recap = JackMonthlyRecap.make(
            monthNumber: 1,
            interval: interval,
            milestoneEntries: [],
            memoryEntries: [],
            hasPhoto: { _ in false },
            log: log,
            calendar: calendar,
            preferredUnits: "oz",
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(recap.averages.diapersPerDayText, "\(oneDecimal(1.0 / days))/day")
    }

    func testFeedsPerDayExcludesSolidsAndShortNursingSessions() {
        let start = chicago(2026, 10, 2, 12, 0)
        let end = chicago(2026, 11, 2, 12, 0)
        let interval = DateInterval(start: start, end: end)
        let days = Double(calendar.dateComponents([.day], from: start, to: end).day ?? 31)

        let log = JackPeriodLog(
            feeds: [
                feed("1", at: chicago(2026, 10, 3, 8, 0), amount: 4, units: "oz"),
                JackFeedEvent(id: "solids", start: chicago(2026, 10, 3, 12, 0), kind: .solids, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: nil, rightSeconds: nil),
                JackFeedEvent(id: "short", start: chicago(2026, 10, 3, 13, 0), kind: .breast, bottleAmount: nil, bottleUnit: nil, bottleType: nil, leftSeconds: 20, rightSeconds: 15)
            ],
            diapers: [],
            pumps: [],
            sleeps: [],
            skippedRecords: 0
        )

        let recap = JackMonthlyRecap.make(
            monthNumber: 1,
            interval: interval,
            milestoneEntries: [],
            memoryEntries: [],
            hasPhoto: { _ in false },
            log: log,
            calendar: calendar,
            preferredUnits: "oz",
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(recap.averages.feedsPerDayText, "\(oneDecimal(1.0 / days))/day")
    }

    private func oneDecimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    private func durationLabel(_ minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let hours = total / 60
        let remain = total % 60
        if hours == 0 { return "\(remain)m" }
        if remain == 0 { return "\(hours)h" }
        return "\(hours)h \(remain)m"
    }

    private func milestone(_ id: String, date: Date, value: String) -> MilestoneEntry {
        MilestoneEntry(
            id: id,
            kind: .weight,
            date: date,
            includesTime: false,
            value: value,
            note: "",
            eventID: nil,
            weightPounds: nil
        )
    }

    private func feed(_ id: String, at date: Date, amount: Double, units: String) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: date,
            kind: .bottle,
            bottleAmount: amount,
            bottleUnit: VolumeUnit.parse(units),
            bottleType: nil,
            leftSeconds: nil,
            rightSeconds: nil
        )
    }

    private func chicago(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.timeZone = TimeZone(identifier: "America/Chicago")
        return calendar.date(from: components)!
    }
}
