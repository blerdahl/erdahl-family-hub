import XCTest
@testable import ErdahlFamilyHub

final class WHOGrowthStandardsTests: XCTestCase {
    func testMedianValueIsFiftiethPercentileForEveryMetricAndSex() {
        for sex in ChildSex.allCases {
            for metric: WHOGrowthStandards.Metric in [.weight, .length, .headCircumference] {
                for month in stride(from: 0, through: 24, by: 3) {
                    guard let lms = WHOGrowthStandards.lms(sex: sex, metric: metric, ageMonths: Double(month)) else {
                        XCTFail("Expected LMS row at month \(month)")
                        continue
                    }
                    let percentile = WHOGrowthStandards.percentile(sex: sex, metric: metric, ageMonths: Double(month), value: lms.m)
                    XCTAssertEqual(percentile ?? -1, 50, accuracy: 0.001, "month \(month), \(sex), \(metric)")
                }
            }
        }
    }

    /// z = 1 (one SD above the median) is a textbook constant: Φ(1) ≈ 84.13.
    /// Picking `value = m * (1 + s)` for a length/head metric (`L` fixed at
    /// 1) makes the z-score exactly 1 by construction, independent of any
    /// externally-computed expected value.
    func testKnownOneStandardDeviationValueIsAboutThe84thPercentile() {
        guard let lms = WHOGrowthStandards.lms(sex: .male, metric: .length, ageMonths: 12) else {
            XCTFail("Expected LMS row")
            return
        }
        let value = lms.m * (1 + lms.s)
        let percentile = WHOGrowthStandards.percentile(sex: .male, metric: .length, ageMonths: 12, value: value)
        XCTAssertEqual(percentile ?? -1, 84.13, accuracy: 0.05)
    }

    func testPercentileIsMonotonicWithValue() {
        let lower = WHOGrowthStandards.percentile(sex: .female, metric: .weight, ageMonths: 6, value: 5.0)
        let higher = WHOGrowthStandards.percentile(sex: .female, metric: .weight, ageMonths: 6, value: 9.0)
        XCTAssertNotNil(lower)
        XCTAssertNotNil(higher)
        XCTAssertLessThan(lower ?? 0, higher ?? 0)
    }

    func testPercentileIsNilOutsideTheZeroToTwentyFourMonthRange() {
        XCTAssertNil(WHOGrowthStandards.percentile(sex: .male, metric: .weight, ageMonths: -1, value: 5))
        XCTAssertNil(WHOGrowthStandards.percentile(sex: .male, metric: .weight, ageMonths: 25, value: 5))
    }

    func testLMSInterpolatesLinearlyBetweenWholeMonths() {
        guard let month0 = WHOGrowthStandards.lms(sex: .male, metric: .weight, ageMonths: 0),
              let month1 = WHOGrowthStandards.lms(sex: .male, metric: .weight, ageMonths: 1),
              let halfMonth = WHOGrowthStandards.lms(sex: .male, metric: .weight, ageMonths: 0.5) else {
            XCTFail("Expected LMS rows")
            return
        }
        XCTAssertEqual(halfMonth.m, (month0.m + month1.m) / 2, accuracy: 0.0001)
    }

    func testChartValueAtTheFiftiethPercentileEqualsTheMedian() {
        guard let lms = WHOGrowthStandards.lms(sex: .female, metric: .headCircumference, ageMonths: 9) else {
            XCTFail("Expected LMS row")
            return
        }
        let value = WHOGrowthStandards.chartValue(sex: .female, metric: .headCircumference, ageMonths: 9, percentile: 50)
        XCTAssertEqual(value ?? -1, lms.m, accuracy: 0.0001)
    }

    func testChartValueIsNilForAnUnsupportedPercentile() {
        XCTAssertNil(WHOGrowthStandards.chartValue(sex: .male, metric: .weight, ageMonths: 12, percentile: 10))
    }

    func testAgeInMonthsIsZeroAtBirthAndNeverNegative() {
        let birthdate = Date()
        XCTAssertEqual(WHOGrowthStandards.ageInMonths(birthdate: birthdate, date: birthdate), 0)
        let beforeBirth = birthdate.addingTimeInterval(-86400)
        XCTAssertEqual(WHOGrowthStandards.ageInMonths(birthdate: birthdate, date: beforeBirth), 0)
    }

    func testPercentileLabelClampsAndFormats() {
        XCTAssertEqual(WHOGrowthStandards.percentileLabel(0.4), "<1st percentile")
        XCTAssertEqual(WHOGrowthStandards.percentileLabel(99.6), ">99th percentile")
        XCTAssertEqual(WHOGrowthStandards.percentileLabel(62.4), "62nd percentile")
    }

    /// Published WHO table check: boys weight-for-age at birth, 5th percentile
    /// is 2.603994 kg and 95th is 4.214527 kg.
    func testPublishedBoysBirthWeightPercentiles() {
        let p5 = WHOGrowthStandards.percentile(sex: .male, metric: .weight, ageMonths: 0, value: 2.603994)
        let p95 = WHOGrowthStandards.percentile(sex: .male, metric: .weight, ageMonths: 0, value: 4.214527)
        XCTAssertEqual(p5 ?? -1, 5, accuracy: 0.05)
        XCTAssertEqual(p95 ?? -1, 95, accuracy: 0.05)
    }
}
