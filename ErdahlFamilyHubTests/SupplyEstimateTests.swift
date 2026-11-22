import XCTest
@testable import ErdahlFamilyHub

final class SupplyEstimateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func date(daysAgo: Double) -> Date {
        now.addingTimeInterval(-daysAgo * 86_400)
    }

    func testUsedSinceCountsOnlyChangesAfterBaseline() {
        let baseline = date(daysAgo: 2)
        let changes = [date(daysAgo: 3), date(daysAgo: 2), date(daysAgo: 1), date(daysAgo: 0.5)]
        // The daysAgo: 3 and daysAgo: 2 changes are at/before baseline and don't count.
        let used = SupplyEstimate.usedSince(baseline: baseline, changeDates: changes, perChange: 1, now: now)
        XCTAssertEqual(used, 2)
    }

    func testUsedSinceAppliesWipesPerChangeMultiplier() {
        let baseline = date(daysAgo: 1)
        let changes = [date(daysAgo: 0.5), date(daysAgo: 0.25)]
        let used = SupplyEstimate.usedSince(baseline: baseline, changeDates: changes, perChange: 3, now: now)
        XCTAssertEqual(used, 6)
    }

    func testAverageDailyUseCountsWithinWindowOnly() {
        let changes = [date(daysAgo: 1), date(daysAgo: 2), date(daysAgo: 10)] // last one outside the 7-day window
        let average = SupplyEstimate.averageDailyUse(changeDates: changes, perChange: 1, now: now)
        XCTAssertEqual(average, 2.0 / 7.0, accuracy: 0.0001)
    }

    func testAverageDailyUseAppliesPerChangeMultiplier() {
        let changes = [date(daysAgo: 1), date(daysAgo: 2), date(daysAgo: 3)]
        let average = SupplyEstimate.averageDailyUse(changeDates: changes, perChange: 3, now: now)
        XCTAssertEqual(average, 9.0 / 7.0, accuracy: 0.0001)
    }

    func testAverageDailyUseIsZeroWithNoEvents() {
        XCTAssertEqual(SupplyEstimate.averageDailyUse(changeDates: [], perChange: 1, now: now), 0)
    }

    func testOnHandNeverGoesNegative() {
        XCTAssertEqual(SupplyEstimate.onHand(baseline: 10, used: 4), 6)
        XCTAssertEqual(SupplyEstimate.onHand(baseline: 10, used: 40), 0)
    }

    func testOnHandWithZeroBaseline() {
        XCTAssertEqual(SupplyEstimate.onHand(baseline: 0, used: 5), 0)
    }

    func testDaysRemainingNilWithoutAUsageRate() {
        XCTAssertNil(SupplyEstimate.daysRemaining(onHand: 20, perDay: 0))
    }

    func testDaysRemainingNilWithNoEventsAtAll() {
        // No logged changes at all -> averageDailyUse is 0 -> no rate to divide by.
        let perDay = SupplyEstimate.averageDailyUse(changeDates: [], perChange: 1, now: now)
        XCTAssertNil(SupplyEstimate.daysRemaining(onHand: 20, perDay: perDay))
    }

    func testDaysRemainingDividesOnHandByRate() {
        XCTAssertEqual(SupplyEstimate.daysRemaining(onHand: 20, perDay: 4), 5.0)
    }

    func testDaysRemainingWithZeroOnHandIsZeroNotNil() {
        XCTAssertEqual(SupplyEstimate.daysRemaining(onHand: 0, perDay: 4), 0.0)
    }

    func testIsLowFalseWithoutAnEstimate() {
        XCTAssertFalse(SupplyEstimate.isLow(daysRemaining: nil, thresholdDays: 3))
    }

    func testIsLowThresholdBoundaryExactlyEqualIsNotLow() {
        XCTAssertFalse(SupplyEstimate.isLow(daysRemaining: 3, thresholdDays: 3))
    }

    func testIsLowJustBelowThresholdIsLow() {
        XCTAssertTrue(SupplyEstimate.isLow(daysRemaining: 2.99, thresholdDays: 3))
    }

    func testIsLowAboveThresholdIsNotLow() {
        XCTAssertFalse(SupplyEstimate.isLow(daysRemaining: 4, thresholdDays: 3))
    }

    func testShouldCheckGroceryReminderOnlyOncePerDip() {
        XCTAssertTrue(SupplyEstimate.shouldCheckGroceryReminder(isLow: true, lowStockReminderAdded: false))
        XCTAssertFalse(SupplyEstimate.shouldCheckGroceryReminder(isLow: true, lowStockReminderAdded: true))
        XCTAssertFalse(SupplyEstimate.shouldCheckGroceryReminder(isLow: false, lowStockReminderAdded: false))
    }

    func testResetLowStockReminderOnlyWhenReplenished() {
        XCTAssertTrue(SupplyEstimate.resetLowStockReminder(isLow: true, lowStockReminderAdded: true))
        XCTAssertFalse(SupplyEstimate.resetLowStockReminder(isLow: false, lowStockReminderAdded: true))
        XCTAssertFalse(SupplyEstimate.resetLowStockReminder(isLow: false, lowStockReminderAdded: false))
    }

    func testFormulaHookMatchesFormulaSupplyDirectly() {
        let viaHook = SupplyEstimate.formulaDaysRemaining(onHandOz: 20, ozPerDay: 4)
        let direct = FormulaSupply.daysRemaining(onHandOz: 20, ozPerDay: 4)
        XCTAssertEqual(viaHook, direct)
    }
}
