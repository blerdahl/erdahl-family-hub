import XCTest
@testable import ErdahlFamilyHub

final class FormulaSupplyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func sample(daysAgo: Double, oz: Double, isFormula: Bool? = nil) -> FormulaBottleSample {
        FormulaBottleSample(start: now.addingTimeInterval(-daysAgo * 86_400), oz: oz, isFormula: isFormula)
    }

    func testIsFormulaSpecificRequiresAtLeastOneTaggedSample() {
        XCTAssertFalse(FormulaSupply.isFormulaSpecific(samples: [sample(daysAgo: 1, oz: 4)]))
        XCTAssertTrue(FormulaSupply.isFormulaSpecific(samples: [sample(daysAgo: 1, oz: 4, isFormula: true)]))
        XCTAssertTrue(FormulaSupply.isFormulaSpecific(samples: [
            sample(daysAgo: 1, oz: 4),
            sample(daysAgo: 2, oz: 4, isFormula: false)
        ]))
    }

    func testAverageDailyOzCountsAllBottlesWhenNotFormulaSpecific() {
        let samples = [
            sample(daysAgo: 1, oz: 4),
            sample(daysAgo: 2, oz: 4),
            sample(daysAgo: 10, oz: 100) // outside the 7-day window
        ]
        let average = FormulaSupply.averageDailyOz(samples: samples, formulaOnly: false, now: now)
        XCTAssertEqual(average, 8.0 / 7.0, accuracy: 0.0001)
    }

    func testAverageDailyOzFiltersToFormulaOnlyWhenTagged() {
        let samples = [
            sample(daysAgo: 1, oz: 4, isFormula: true),
            sample(daysAgo: 1, oz: 3, isFormula: false)
        ]
        let average = FormulaSupply.averageDailyOz(samples: samples, formulaOnly: true, now: now)
        XCTAssertEqual(average, 4.0 / 7.0, accuracy: 0.0001)
    }

    func testCurrentOnHandOzNeverGoesNegative() {
        XCTAssertEqual(FormulaSupply.currentOnHandOz(baselineOz: 10, consumedSinceOz: 4), 6)
        XCTAssertEqual(FormulaSupply.currentOnHandOz(baselineOz: 10, consumedSinceOz: 40), 0)
    }

    func testDaysRemainingNilWithoutAFeedingRate() {
        XCTAssertNil(FormulaSupply.daysRemaining(onHandOz: 20, ozPerDay: 0))
    }

    func testDaysRemainingDividesOnHandByRate() {
        XCTAssertEqual(FormulaSupply.daysRemaining(onHandOz: 20, ozPerDay: 4), 5)
    }

    func testIsLowFalseWithoutAnEstimate() {
        XCTAssertFalse(FormulaSupply.isLow(daysRemaining: nil, thresholdDays: 3))
    }

    func testIsLowComparesAgainstThreshold() {
        XCTAssertTrue(FormulaSupply.isLow(daysRemaining: 2, thresholdDays: 3))
        XCTAssertFalse(FormulaSupply.isLow(daysRemaining: 3, thresholdDays: 3))
        XCTAssertFalse(FormulaSupply.isLow(daysRemaining: 4, thresholdDays: 3))
    }

    func testShouldCheckGroceryReminderOnlyOncePerDip() {
        XCTAssertTrue(FormulaSupply.shouldCheckGroceryReminder(isLow: true, lowStockReminderAdded: false))
        XCTAssertFalse(FormulaSupply.shouldCheckGroceryReminder(isLow: true, lowStockReminderAdded: true))
        XCTAssertFalse(FormulaSupply.shouldCheckGroceryReminder(isLow: false, lowStockReminderAdded: false))
    }

    func testResetLowStockFlagOnlyWhenReplenished() {
        let flagged = FormulaSupplyState(onHandOz: 2, containerYieldOz: nil, updatedAt: now, lowStockReminderAdded: true)

        let stillLow = FormulaSupply.resetLowStockFlagIfReplenished(flagged, isLow: true)
        XCTAssertTrue(stillLow.lowStockReminderAdded)

        let replenished = FormulaSupply.resetLowStockFlagIfReplenished(flagged, isLow: false)
        XCTAssertFalse(replenished.lowStockReminderAdded)

        let alreadyClear = FormulaSupplyState(onHandOz: 2, containerYieldOz: nil, updatedAt: now, lowStockReminderAdded: false)
        XCTAssertEqual(FormulaSupply.resetLowStockFlagIfReplenished(alreadyClear, isLow: false), alreadyClear)
    }


    func testGroceryReminderTitleIncludesKidNameWhenThereAreSeveralKids() {
        XCTAssertEqual(FormulaSupply.groceryReminderTitle(brand: nil, kidName: "Sammy", includeKidName: false), "Formula")
        XCTAssertEqual(FormulaSupply.groceryReminderTitle(brand: "Acme", kidName: "Sammy", includeKidName: false), "Acme Formula")
        XCTAssertEqual(FormulaSupply.groceryReminderTitle(brand: "Acme", kidName: "Sammy", includeKidName: true), "Acme Formula for Sammy")
        XCTAssertEqual(FormulaSupply.groceryReminderTitle(brand: nil, kidName: "Sammy", includeKidName: true), "Formula for Sammy")
        XCTAssertEqual(FormulaSupply.groceryReminderTitle(brand: "Acme", kidName: "  ", includeKidName: true), "Acme Formula")
    }

    func testExistingFormulaReminderIsPerKidWhenNamesAreIncluded() {
        let open = ["Acme Formula for Sammy"]
        XCTAssertTrue(FormulaSupply.hasExistingGroceryReminder(openTitles: open, kidName: "Sammy", includeKidName: true))
        XCTAssertFalse(FormulaSupply.hasExistingGroceryReminder(openTitles: open, kidName: "Zoe", includeKidName: true))
        XCTAssertTrue(FormulaSupply.hasExistingGroceryReminder(openTitles: ["Formula"], kidName: nil, includeKidName: false))
        XCTAssertFalse(FormulaSupply.hasExistingGroceryReminder(openTitles: ["Milk"], kidName: nil, includeKidName: false))
    }
}
