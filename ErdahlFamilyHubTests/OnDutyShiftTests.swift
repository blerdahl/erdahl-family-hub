import XCTest
@testable import ErdahlFamilyHub

final class OnDutyShiftTests: XCTestCase {
    func testIsActiveWithinWindow() {
        let start = Date(timeIntervalSince1970: 1_000)
        let end = Date(timeIntervalSince1970: 2_000)
        let shift = OnDutyShift(personID: "ben", start: start, end: end)

        XCTAssertFalse(shift.isActive(at: Date(timeIntervalSince1970: 999)))
        XCTAssertTrue(shift.isActive(at: start))
        XCTAssertTrue(shift.isActive(at: Date(timeIntervalSince1970: 1_500)))
        XCTAssertFalse(shift.isActive(at: end))
        XCTAssertFalse(shift.isActive(at: Date(timeIntervalSince1970: 2_500)))
    }

    func testTonightPresetSpansIntoTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 10, hour: 8))!

        let shift = OnDutyShift.tonightPreset(personID: "jordyn", now: now, calendar: calendar)

        let startComponents = calendar.dateComponents([.year, .month, .day, .hour], from: shift.start)
        XCTAssertEqual(startComponents.day, 10)
        XCTAssertEqual(startComponents.hour, 21)

        let endComponents = calendar.dateComponents([.year, .month, .day, .hour], from: shift.end)
        XCTAssertEqual(endComponents.day, 11)
        XCTAssertEqual(endComponents.hour, 6)
    }

    func testNextHoursPresetAddsDuration() {
        let now = Date(timeIntervalSince1970: 10_000)
        let shift = OnDutyShift.nextHoursPreset(personID: "ben", hours: 4, now: now)
        XCTAssertEqual(shift.start, now)
        XCTAssertEqual(shift.end.timeIntervalSince(now), 4 * 3600)
    }
}
