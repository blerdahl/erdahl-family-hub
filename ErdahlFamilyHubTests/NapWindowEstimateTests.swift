import XCTest
@testable import ErdahlFamilyHub

final class NapWindowEstimateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let calendar = Calendar(identifier: .gregorian)

    private func sleep(startDaysAgo: Double, durationMinutes: Double) -> JackSleepEvent {
        let start = now.addingTimeInterval(-startDaysAgo * 86_400)
        return JackSleepEvent(id: UUID().uuidString, start: start, end: start.addingTimeInterval(durationMinutes * 60))
    }

    func testWakeWindowsMinutesEmptyWithFewerThanTwoSleeps() {
        XCTAssertEqual(NapWindowEstimate.wakeWindowsMinutes(sleeps: [], now: now, calendar: calendar), [])
        XCTAssertEqual(NapWindowEstimate.wakeWindowsMinutes(sleeps: [sleep(startDaysAgo: 1, durationMinutes: 60)], now: now, calendar: calendar), [])
    }

    func testWakeWindowsMinutesExcludesTooShortGaps() {
        // A 5-minute gap between sleeps is a brief waking, not a real wake window.
        let first = sleep(startDaysAgo: 1, durationMinutes: 60)
        let secondStart = first.end.addingTimeInterval(5 * 60)
        let second = JackSleepEvent(id: "2", start: secondStart, end: secondStart.addingTimeInterval(60 * 60))
        XCTAssertEqual(NapWindowEstimate.wakeWindowsMinutes(sleeps: [first, second], now: now, calendar: calendar), [])
    }

    func testWakeWindowsMinutesExcludesTooLongGaps() {
        // A 7-hour gap is longer than a plausible same-day wake window.
        let first = sleep(startDaysAgo: 1, durationMinutes: 60)
        let secondStart = first.end.addingTimeInterval(7 * 60 * 60)
        let second = JackSleepEvent(id: "2", start: secondStart, end: secondStart.addingTimeInterval(60 * 60))
        XCTAssertEqual(NapWindowEstimate.wakeWindowsMinutes(sleeps: [first, second], now: now, calendar: calendar), [])
    }

    func testWakeWindowsMinutesIncludesPlausibleGaps() {
        let first = sleep(startDaysAgo: 1, durationMinutes: 60)
        let secondStart = first.end.addingTimeInterval(90 * 60)
        let second = JackSleepEvent(id: "2", start: secondStart, end: secondStart.addingTimeInterval(60 * 60))
        let windows = NapWindowEstimate.wakeWindowsMinutes(sleeps: [first, second], now: now, calendar: calendar)
        XCTAssertEqual(windows, [90.0])
    }

    func testMedianOddCount() {
        XCTAssertEqual(NapWindowEstimate.median([30, 10, 20]), 20.0)
    }

    func testMedianEvenCount() {
        XCTAssertEqual(NapWindowEstimate.median([10, 30, 20, 40]), 25.0)
    }

    func testMedianNilWhenEmpty() {
        XCTAssertNil(NapWindowEstimate.median([]))
    }

    func testLastWakePicksMostRecentCompletedSleepEnd() {
        let earlier = sleep(startDaysAgo: 2, durationMinutes: 60)
        let later = sleep(startDaysAgo: 1, durationMinutes: 30)
        XCTAssertEqual(NapWindowEstimate.lastWake(sleeps: [earlier, later], now: now), later.end)
    }

    func testLastWakeIgnoresSleepsEndingAfterNow() {
        let future = JackSleepEvent(id: "future", start: now.addingTimeInterval(60), end: now.addingTimeInterval(120))
        XCTAssertNil(NapWindowEstimate.lastWake(sleeps: [future], now: now))
    }

    func testNextWindowNilWithoutLastWake() {
        XCTAssertNil(NapWindowEstimate.nextWindow(lastWake: nil, typicalWakeWindowMinutes: 90, now: now))
    }

    func testNextWindowNilWithoutTypicalWindow() {
        XCTAssertNil(NapWindowEstimate.nextWindow(lastWake: now, typicalWakeWindowMinutes: nil, now: now))
    }

    func testNextWindowAddsTypicalWindowToLastWake() {
        let lastWake = now.addingTimeInterval(-30 * 60)
        let next = NapWindowEstimate.nextWindow(lastWake: lastWake, typicalWakeWindowMinutes: 90, now: now)
        XCTAssertEqual(next, lastWake.addingTimeInterval(90 * 60))
    }

    func testNextWindowNilWhenEstimateIsFarInThePast() {
        // Last wake was a full day ago, with only a 60-minute typical
        // window — the predicted window is many hours stale by `now`.
        let lastWake = now.addingTimeInterval(-24 * 60 * 60)
        XCTAssertNil(NapWindowEstimate.nextWindow(lastWake: lastWake, typicalWakeWindowMinutes: 60, now: now))
    }
}
