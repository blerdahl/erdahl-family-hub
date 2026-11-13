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

    /// AJ (the newborn), not Maximiliana, so the first Home screenshot
    /// shows a full care log — and Maximiliana and Sam both need at least
    /// one feed and one sleep entry of their own so their own Kids pages
    /// (and Home, if selected) don't read "No feed logged yet"/"No sleep
    /// logged yet" (TestFlight screenshot run 6af66827bcee0892d66ca335).
    func testFourKidsSelectsAJAndGivesEveryKidAFeedAndSleep() {
        let seed = DemoSeedBuilder.build(scenario: .fourKids)
        guard let aj = seed.profile.kids.first(where: { $0.name == "AJ" }),
              let maximiliana = seed.profile.kids.first(where: { $0.name == "Maximiliana Alexandra" }),
              let sam = seed.profile.kids.first(where: { $0.name == "Sam" }) else {
            return XCTFail("Expected AJ, Maximiliana, and Sam among the seeded kids")
        }
        XCTAssertEqual(seed.selectedKidID, aj.id)

        for kid in [maximiliana, sam] {
            let entries = seed.nativeLogEntries.filter { $0.kidID == kid.id }
            XCTAssertTrue(entries.contains { $0.kind == .feed }, "\(kid.name) should have a feed entry")
            XCTAssertTrue(entries.contains { $0.kind == .sleep }, "\(kid.name) should have a sleep entry")
        }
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
