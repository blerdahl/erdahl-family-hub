import XCTest
@testable import ErdahlFamilyHub

final class JackGrowthTests: XCTestCase {
    private var birthdate: Date!

    override func setUp() {
        super.setUp()
        var components = DateComponents()
        components.year = 2026
        components.month = 10
        components.day = 23
        components.hour = 12
        birthdate = Calendar(identifier: .gregorian).date(from: components)
    }

    func testAgeInMonthsIsZeroAtBirth() {
        XCTAssertEqual(WHOGrowthCurve.ageInMonths(birthdate: birthdate, date: birthdate), 0)
    }

    func testAgeInMonthsNeverGoesNegative() {
        let beforeBirth = birthdate.addingTimeInterval(-86400)
        XCTAssertEqual(WHOGrowthCurve.ageInMonths(birthdate: birthdate, date: beforeBirth), 0)
    }

    func testRowInterpolatesBetweenWholeMonths() throws {
        let halfMonth = try XCTUnwrap(WHOGrowthCurve.row(WHOBoysGrowthTable.weightKg, ageMonths: 0.5))
        let birth = WHOBoysGrowthTable.weightKg[0]
        let oneMonth = WHOBoysGrowthTable.weightKg[1]
        XCTAssertEqual(halfMonth[2], (birth[2] + oneMonth[2]) / 2, accuracy: 0.0001)
    }

    func testRowIsNilOutsideTheChartRange() {
        XCTAssertNil(WHOGrowthCurve.row(WHOBoysGrowthTable.weightKg, ageMonths: -1))
        XCTAssertNil(WHOGrowthCurve.row(WHOBoysGrowthTable.weightKg, ageMonths: 25))
    }

    func testPercentileRankAtTheMedianIsFifty() throws {
        let median = WHOBoysGrowthTable.weightKg[12][2]
        let rank = try XCTUnwrap(WHOGrowthCurve.percentileRank(WHOBoysGrowthTable.weightKg, ageMonths: 12, value: median))
        XCTAssertEqual(rank, 50, accuracy: 0.0001)
    }

    func testPercentileRankClampsBelowTheThirdCurve() {
        let rank = WHOGrowthCurve.percentileRank(WHOBoysGrowthTable.weightKg, ageMonths: 12, value: 0.1)
        XCTAssertEqual(rank, 3)
    }

    func testPercentileRankClampsAboveTheNinetySeventhCurve() {
        let rank = WHOGrowthCurve.percentileRank(WHOBoysGrowthTable.weightKg, ageMonths: 12, value: 99)
        XCTAssertEqual(rank, 97)
    }

    func testWeightConversionRoundTrips() {
        // 8 lb 6 oz = 134 oz ≈ 3.8 kg
        XCTAssertEqual(GrowthUnits.kilograms(fromOunces: 134), 3.7988, accuracy: 0.001)
    }

    func testLengthConversion() {
        XCTAssertEqual(GrowthUnits.centimeters(fromInches: 21), 53.34, accuracy: 0.001)
    }

    func testChartPointConvertsUnitsAndComputesAge() {
        let entryDate = Calendar(identifier: .gregorian).date(byAdding: .month, value: 2, to: birthdate)!
        var entry = GrowthEntry.create(kidID: nil, date: entryDate)
        entry.weightOunces = 192 // 12 lb
        let point = entry.chartPoint(metric: .weight, birthdate: birthdate)
        XCTAssertNotNil(point)
        XCTAssertEqual(point?.ageMonths ?? 0, 2, accuracy: 0.05)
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
