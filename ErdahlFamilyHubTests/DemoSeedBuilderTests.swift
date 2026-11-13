import XCTest
@testable import ErdahlFamilyHub

#if DEBUG
final class DemoSeedBuilderTests: XCTestCase {
    func testOneBabyHasOneKid() {
        let seed = DemoSeedBuilder.build(scenario: .oneBaby)
        XCTAssertEqual(seed.profile.kids.count, 1)
        XCTAssertEqual(seed.profile.kids.first?.name, "Maren")
        XCTAssertEqual(seed.selectedKidID, seed.profile.kids.first?.id)
        XCTAssertEqual(seed.profile.huckleberryKidID, seed.profile.kids.first?.id)
    }

    func testNewbornAndToddlerHasTwoDistinctKids() {
        let seed = DemoSeedBuilder.build(scenario: .newbornAndToddler)
        XCTAssertEqual(seed.profile.kids.count, 2)
        XCTAssertEqual(Set(seed.profile.kids.map(\.name)), Set(["Nora", "Theo"]))
    }

    func testTwinsShareABirthdayAndHaveDistinctNames() {
        let seed = DemoSeedBuilder.build(scenario: .twins)
        XCTAssertEqual(seed.profile.kids.count, 2)
        XCTAssertEqual(seed.profile.kids[0].birthday, seed.profile.kids[1].birthday)
        XCTAssertEqual(Set(seed.profile.kids.map(\.name)), Set(["Liam", "Leo"]))
    }

    func testFourKidsHasFourKidsWithExpectedNames() {
        let seed = DemoSeedBuilder.build(scenario: .fourKids)
        XCTAssertEqual(seed.profile.kids.count, 4)
        let names = Set(seed.profile.kids.map(\.name))
        XCTAssertTrue(names.contains("Maximiliana Alexandra"))
        XCTAssertTrue(names.contains("🌟 Nova"))
        XCTAssertTrue(names.contains("AJ"))
    }

    func testEmptyFamilyHasZeroKidsAndNoSelection() {
        let seed = DemoSeedBuilder.build(scenario: .emptyFamily)
        XCTAssertTrue(seed.profile.kids.isEmpty)
        XCTAssertNil(seed.selectedKidID)
        XCTAssertNil(seed.profile.huckleberryKidID)
        XCTAssertFalse(seed.profile.adults.isEmpty)
        XCTAssertFalse(seed.groceryItems.isEmpty)
        XCTAssertFalse(seed.houseItems.isEmpty)
    }
}
#endif
