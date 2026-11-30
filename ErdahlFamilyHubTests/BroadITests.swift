import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): typed numbers (feeds, growth,
/// temperature, formula) and the formatters that read them back.
final class BroadITests: XCTestCase {
    func testCommaDecimalFromAEuropeanKeypadIsAccepted() {
        XCTAssertEqual(DecimalInput.parse("4,5", max: 100), 4.5)
        XCTAssertEqual(DecimalInput.parse(" 120 ", max: 1000), 120)
        XCTAssertEqual(DecimalInput.parse("0.5", max: 1), 0.5)
    }

    func testJunkThatWouldTrapOrPoisonSyncIsRejected() {
        for junk in ["nan", "NaN", "inf", "1e400", "999999999999999999999", "-3", "4.5.1", "4,5,1", "abc", "", "  ", "0x10", "١٢"] {
            XCTAssertNil(DecimalInput.parse(junk, max: DecimalInput.maxOunces), junk)
        }
    }

    func testUpperBoundIsInclusive() {
        XCTAssertEqual(DecimalInput.parse("400", max: 400), 400)
        XCTAssertNil(DecimalInput.parse("400.1", max: 400))
    }

    func testWeightTextNeverTrapsOnStoredJunk() {
        XCTAssertEqual(GrowthUnits.weightText(ounces: .nan), "—")
        XCTAssertEqual(GrowthUnits.weightText(ounces: .infinity), "—")
        XCTAssertEqual(GrowthUnits.weightText(ounces: 1e30), "—")
        XCTAssertTrue(GrowthUnits.weightText(ounces: 128).hasPrefix("8 lb 0.0 oz"))
    }

    func testPercentileLabelNeverTrapsOnNaN() {
        XCTAssertEqual(WHOGrowthStandards.percentileLabel(.nan), "—")
        XCTAssertEqual(WHOGrowthStandards.percentileLabel(50), "50th percentile")
    }
}
