import XCTest
@testable import ErdahlFamilyHub

/// Pre-launch QA pass: edge cases for pure logic (odd text, empty data,
/// extreme dates, other time zones). Each check only needs "doesn't crash"
/// or one simple value, so these stay quick to type-check.
final class QAEdgeCaseTests: XCTestCase {
    private let oddStrings: [String] = [
        "", " ", "\n\n", "0", "-1", "1/0", "0/0", "½", "1½", "¼ cup", "1/", "/2", "..", "1.2.3",
        "%%%", "100%", "&amp;&lt;&#;&#x;&#99999999;", "&", "<script>", "🍎🍎🍎", "x", "2 x 3",
        String(repeating: "a", count: 5_000), String(repeating: "1", count: 400), "1e308 lbs",
        "12 oz\n\nmilk", "[[qty:2]]", "#low", "aisle:", "Milk (2%)", "NaN", "inf", "-0"
    ]

    func testTextParsersDoNotCrashOnOddInput() {
        for text in oddStrings {
            _ = IngredientLineParser.parsePasted(text)
            _ = IngredientLineParser.cleanTitle(text)
            _ = IngredientLineParser.cleanIngredient(text)
            _ = IngredientLineParser.matchKey(text)
            _ = IngredientLineParser.startsWithQuantity(text)
            _ = HTMLText.decode(text)
            _ = RecipeJSONLD.extract(from: text)
            _ = PantryName.parse(text)
            _ = PantryName.matchKey(text)
            _ = PantryQuantityText.parse(text)
            _ = PantryTag.quantity(in: text)
            _ = PantryTag.quantityLabel(in: text)
            _ = PantryTag.body(in: text)
            _ = AisleClassifier.classify(text)
            _ = AisleTag.aisle(named: text)
            _ = MilestoneNote.parse(notes: text)
        }
    }

    func testPantryQuantityFormatHandlesExtremes() {
        let values: [Double] = [0, -1, 0.001, 0.5, 1.25, 99_999, 1e15]
        for value in values {
            XCTAssertFalse(PantryQuantityText.format(value).isEmpty)
        }
    }

    func testSupplyEstimateNeverReportsNegativeOrDividesByZero() {
        XCTAssertNil(SupplyEstimate.daysRemaining(onHand: 10, perDay: 0))
        XCTAssertNil(SupplyEstimate.daysRemaining(onHand: 10, perDay: -2))
        XCTAssertEqual(SupplyEstimate.onHand(baseline: 3, used: 10), 0)
        XCTAssertFalse(SupplyEstimate.isLow(daysRemaining: nil, thresholdDays: 3))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(SupplyEstimate.averageDailyUse(changeDates: [], perChange: 1, now: now, windowDays: 0), 0)
    }

    func testPregnancyProgressStaysInRangeForFarDueDates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let offsets: [Double] = [-400, -1, 0, 1, 140, 280, 281, 1_000]
        for days in offsets {
            let due = now.addingTimeInterval(days * 86_400)
            let progress = PregnancyTracker.progress(dueDate: due, now: now)
            XCTAssertTrue(progress.week >= 0 && progress.week <= 40)
            XCTAssertTrue(progress.trimester >= 1 && progress.trimester <= 3)
            XCTAssertFalse(progress.note.isEmpty)
        }
    }

    func testChoreWeekdayNameFallsBackForOutOfRangeValues() {
        XCTAssertEqual(ChoreSchedule.weekdayName(0), "Weekly")
        XCTAssertEqual(ChoreSchedule.weekdayName(8), "Weekly")
    }

    /// The daily to-do digest should fire at the chosen time where the phone
    /// is, not at that time in a fixed home time zone.
    func testDigestFiresAtTheChosenTimeInThePhonesTimeZone() {
        var calendar = Calendar(identifier: .gregorian)
        guard let losAngeles = TimeZone(identifier: "America/Los_Angeles") else { return XCTFail("no tz") }
        calendar.timeZone = losAngeles
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 10
        parts.day = 29
        parts.hour = 9
        guard let now = calendar.date(from: parts) else { return XCTFail("no date") }
        parts.hour = 17
        guard let due = calendar.date(from: parts) else { return XCTFail("no date") }
        let task = NotifiableTask(
            id: "call",
            title: "Call school",
            listName: "House To-Dos",
            isCompleted: false,
            dueDate: due,
            dueHasTime: true,
            assignee: .seededBen,
            hasAlarm: false
        )
        let alerts = TaskNotificationPlan.make(
            tasks: [task],
            useByItems: [],
            identity: .seededBen,
            identityName: "Alex",
            dueAlertsEnabled: false,
            digestEnabled: true,
            digestHour: 18,
            digestMinute: 0,
            now: now,
            calendar: calendar
        )
        let digest = alerts.first { $0.id == TaskNotificationPlan.digestID }
        XCTAssertEqual(digest?.timeZoneIdentifier, "America/Los_Angeles")
        parts.hour = 18
        XCTAssertEqual(digest?.fireDate, calendar.date(from: parts))
    }
}
