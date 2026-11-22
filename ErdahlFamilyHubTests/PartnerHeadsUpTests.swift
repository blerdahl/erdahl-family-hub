import XCTest
@testable import ErdahlFamilyHub

final class PartnerHeadsUpTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    func testFirstLookOnlySeeds() {
        let current: [String: Date] = ["nativelog:a": now]
        XCTAssertEqual(PartnerHeadsUp.newPartnerLogKeys(previousKeys: nil, current: current, localKeys: [], now: now), [])
        XCTAssertEqual(PartnerHeadsUp.newPartnerCompletions(previousCompleted: nil, currentCompleted: ["x"], localIDs: []), Set<String>())
    }

    func testNewLogKeysSkipSeenLocalAndOld() {
        let current: [String: Date] = [
            "nativelog:seen": now,
            "nativelog:mine": now,
            "nativelog:old": now.addingTimeInterval(-3 * 60 * 60),
            "nativelog:new": now.addingTimeInterval(-60)
        ]
        let keys = PartnerHeadsUp.newPartnerLogKeys(
            previousKeys: ["nativelog:seen"],
            current: current,
            localKeys: ["nativelog:mine"],
            now: now
        )
        XCTAssertEqual(keys, ["nativelog:new"])
    }

    func testNewCompletionsSkipOwnTaps() {
        let result = PartnerHeadsUp.newPartnerCompletions(
            previousCompleted: ["a"],
            currentCompleted: ["a", "b", "c"],
            localIDs: ["c"]
        )
        XCTAssertEqual(result, Set<String>(["b"]))
    }

    func testThrottleFiresNowThenWaitsTwentyMinutes() {
        XCTAssertEqual(PartnerHeadsUp.fireDate(now: now, lastFired: nil), now)
        XCTAssertEqual(PartnerHeadsUp.fireDate(now: now, lastFired: now.addingTimeInterval(-30 * 60)), now)
        let lastFired = now.addingTimeInterval(-5 * 60)
        XCTAssertEqual(PartnerHeadsUp.fireDate(now: now, lastFired: lastFired), lastFired.addingTimeInterval(20 * 60))
    }

    func testQuietHoursWrapPastMidnight() {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 11
        parts.day = 22
        parts.hour = 23
        let late = calendar.date(from: parts) ?? now
        parts.hour = 14
        let afternoon = calendar.date(from: parts) ?? now
        XCTAssertTrue(PartnerHeadsUp.isQuiet(now: late, startHour: 22, endHour: 6, calendar: calendar))
        XCTAssertFalse(PartnerHeadsUp.isQuiet(now: afternoon, startHour: 22, endHour: 6, calendar: calendar))
    }

    func testSingleItemWording() {
        XCTAssertEqual(PartnerHeadsUp.body([.checkedOff(title: "Milk")], calendar: calendar), "Checked off Milk.")
        let body = PartnerHeadsUp.body([.logged(what: "a feed", at: now)], calendar: calendar) ?? ""
        XCTAssertTrue(body.hasPrefix("Logged a feed at "), body)
    }

    func testBatchedWording() {
        let items: [PartnerActivity] = [
            .logged(what: "a feed", at: now),
            .logged(what: "a diaper change", at: now),
            .checkedOff(title: "Milk")
        ]
        XCTAssertEqual(PartnerHeadsUp.body(items, calendar: calendar), "Logged 2 things and checked off 1 item.")
        XCTAssertNil(PartnerHeadsUp.body([], calendar: calendar))
    }

    func testTitleFallsBackToNeutral() {
        XCTAssertEqual(PartnerHeadsUp.title(partnerName: nil), "Your partner")
        XCTAssertEqual(PartnerHeadsUp.title(partnerName: "  "), "Your partner")
        XCTAssertEqual(PartnerHeadsUp.title(partnerName: "Sam"), "Sam")
    }
}
