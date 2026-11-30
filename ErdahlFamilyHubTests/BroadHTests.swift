import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): date / time localization.
final class BroadHTests: XCTestCase {
    private func calendar(_ locale: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        cal.locale = Locale(identifier: locale)
        return cal
    }

    private func at(_ hour: Int, _ minute: Int, _ cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: hour, minute: minute))!
    }

    func testNextDoseTimeFollowsA24HourClock() {
        let cal = calendar("de_DE")
        XCTAssertEqual(JackMedicineSchedule.timeLabel(at(15, 5, cal), calendar: cal), "15:05")
    }

    func testNextDoseTimeOnA12HourClock() {
        let cal = calendar("en_US")
        XCTAssertEqual(JackMedicineSchedule.timeLabel(at(15, 5, cal), calendar: cal), "3:05 PM")
        XCTAssertEqual(JackMedicineSchedule.timeLabel(at(0, 30, cal), calendar: cal), "12:30 AM")
    }

    func testNextDoseTimeMatchesTheFeedTimesBesideIt() {
        for id in ["en_US", "en_GB", "fr_FR", "ja_JP"] {
            let cal = calendar(id)
            let date = at(9, 15, cal)
            XCTAssertEqual(JackMedicineSchedule.timeLabel(date, calendar: cal), JackSummary.timeLabel(date, calendar: cal), id)
        }
    }

    func testNextDoseOKAddsTheIntervalAcrossTheDSTFallBack() {
        // Nov 1, 2026: clocks fall back at 2:00 in Chicago. 6 hours of real
        // time after 11 PM is 4 AM local, not 5 AM.
        let cal = calendar("en_US")
        let last = cal.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 23))!
        let next = JackMedicineSchedule.nextDoseOK(lastDoseTime: last, intervalHours: 6)
        XCTAssertEqual(next.timeIntervalSince(last), 6 * 3600)
        XCTAssertEqual(cal.component(.hour, from: next), 4)
    }
}
