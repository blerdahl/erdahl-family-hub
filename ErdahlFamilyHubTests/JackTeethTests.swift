import XCTest
@testable import ErdahlFamilyHub

final class JackTeethTests: XCTestCase {
    func testChartHasTwentyPrimaryTeeth() {
        XCTAssertEqual(JackToothChart.all.count, 20)
    }

    func testChartHasTenTeethPerArch() {
        XCTAssertEqual(JackToothChart.upperRow.count, 10)
        XCTAssertEqual(JackToothChart.lowerRow.count, 10)
    }

    func testEachRowIsMirroredLeftToRight() {
        let upperTypes = JackToothChart.upperRow.map(\.type.rawValue)
        XCTAssertEqual(upperTypes, upperTypes.reversed())
    }

    func testAllToothIDsAreUnique() {
        let ids = Set(JackToothChart.all.map(\.id))
        XCTAssertEqual(ids.count, JackToothChart.all.count)
    }

    func testLowerCentralIncisorEruptsBeforeUpper() {
        let lower = JackToothChart.all.first { $0.arch == .lower && $0.type == .centralIncisor }
        let upper = JackToothChart.all.first { $0.arch == .upper && $0.type == .centralIncisor }
        XCTAssertLessThan(lower?.typicalRangeMonths.lowerBound ?? 0, upper?.typicalRangeMonths.lowerBound ?? 0)
    }
}
