import XCTest
@testable import ErdahlFamilyHub

final class JackGrowthTests: XCTestCase {
    private var birthdate: Date!

    override func setUp() {
        super.setUp()
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 1
        components.hour = 12
        birthdate = Calendar(identifier: .gregorian).date(from: components)
    }

    func testAgeInMonthsIsZeroAtBirth() {
        XCTAssertEqual(WHOGrowthStandards.ageInMonths(birthdate: birthdate, date: birthdate), 0)
    }

    func testAgeInMonthsNeverGoesNegative() {
        let beforeBirth = birthdate.addingTimeInterval(-86400)
        XCTAssertEqual(WHOGrowthStandards.ageInMonths(birthdate: birthdate, date: beforeBirth), 0)
    }

    func testWeightConversionRoundTrips() {
        // 8 lb 6 oz = 134 oz ≈ 3.8 kg
        XCTAssertEqual(GrowthUnits.kilograms(fromOunces: 134), 3.7988, accuracy: 0.001)
    }

    func testLengthConversion() {
        XCTAssertEqual(GrowthUnits.centimeters(fromInches: 21), 53.34, accuracy: 0.001)
    }

    func testWeightTextRoundsBeforeSplittingIntoPoundsAndOunces() {
        // 127.96oz is 7lb 15.96oz, which rounds to "7 lb 16.0 oz" if the
        // remainder is rounded for display after splitting — it should
        // read as "8 lb 0.0 oz" instead.
        XCTAssertEqual(GrowthUnits.weightText(ounces: 127.96), "8 lb 0.0 oz · 3.63 kg")
    }

    func testWeightTextOrdinaryValueStaysExact() {
        XCTAssertEqual(GrowthUnits.weightText(ounces: 134), "8 lb 6.0 oz · 3.80 kg")
    }

    func testChartPointConvertsUnitsAndComputesAge() {
        let entryDate = Calendar(identifier: .gregorian).date(byAdding: .month, value: 2, to: birthdate)!
        var entry = GrowthEntry.create(kidID: nil, date: entryDate)
        entry.weightOunces = 192 // 12 lb
        let point = entry.chartPoint(metric: .weight, birthdate: birthdate)
        XCTAssertNotNil(point)
        // `WHOGrowthStandards.ageInMonths` matches WHO's own age-for-growth-
        // chart methodology: days since birth / 30.4368 (the average
        // Gregorian month), not a calendar-month difference. Jan 1 -> Mar 1
        // is only 59 days (a 28-day February), so it comes out to ~1.94
        // months, not exactly 2 — 0.05 is tighter than any real two-calendar
        // -month span (up to ~3 days short/long) can land within.
        XCTAssertEqual(point?.ageMonths ?? 0, 2, accuracy: 0.1)
        XCTAssertEqual(point?.value ?? 0, GrowthUnits.kilograms(fromOunces: 192), accuracy: 0.0001)
    }

    func testChartPointIsNilWhenMetricHasNoValue() {
        let entry = GrowthEntry.create(kidID: nil, date: birthdate)
        XCTAssertNil(entry.chartPoint(metric: .length, birthdate: birthdate))
    }

    func testChartPointIsNilBeyondTwoYears() {
        let entryDate = Calendar(identifier: .gregorian).date(byAdding: .month, value: 25, to: birthdate)!
        var entry = GrowthEntry.create(kidID: nil, date: entryDate)
        entry.lengthInches = 33
        XCTAssertNil(entry.chartPoint(metric: .length, birthdate: birthdate))
    }
}
