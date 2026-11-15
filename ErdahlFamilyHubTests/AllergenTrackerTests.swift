import XCTest
@testable import ErdahlFamilyHub

final class AllergenTrackerTests: XCTestCase {
    func testTruePositivesAreDetected() {
        let foods: [SolidFoodEntry] = [
            food("Peanut butter"),
            food("Scrambled eggs"),
            food("Plain yogurt"),
            food("Salmon puree"),
            food("Shrimp"),
            food("Whole milk"),
            food("Almond butter"),
            food("Soy sauce")
        ]
        let statuses = AllergenTracker.statuses(foods: foods)

        XCTAssertTrue(isTried(.peanut, in: statuses))
        XCTAssertTrue(isTried(.egg, in: statuses))
        XCTAssertTrue(isTried(.dairy, in: statuses))
        XCTAssertTrue(isTried(.fish, in: statuses))
        XCTAssertTrue(isTried(.shellfish, in: statuses))
        XCTAssertTrue(isTried(.treeNuts, in: statuses))
        XCTAssertTrue(isTried(.soy, in: statuses))
    }

    func testMilkAlternativesDoNotMarkDairySoyOrTreeNuts() {
        let foods: [SolidFoodEntry] = [
            food("Breast milk"),
            food("Oat milk"),
            food("Almond milk"),
            food("Soy milk"),
            food("Coconut milk")
        ]
        let statuses = AllergenTracker.statuses(foods: foods)

        XCTAssertFalse(isTried(.dairy, in: statuses))
        XCTAssertFalse(isTried(.soy, in: statuses))
        XCTAssertFalse(isTried(.treeNuts, in: statuses))
    }

    func testEggplantDoesNotMarkEgg() {
        let statuses = AllergenTracker.statuses(foods: [food("Eggplant")])
        XCTAssertFalse(isTried(.egg, in: statuses))
    }

    func testCrabappleDoesNotMarkShellfish() {
        let statuses = AllergenTracker.statuses(foods: [food("Crabapple puree")])
        XCTAssertFalse(isTried(.shellfish, in: statuses))
    }

    func testGoldfishCrackersDoNotMarkFish() {
        let statuses = AllergenTracker.statuses(foods: [food("Goldfish crackers")])
        XCTAssertFalse(isTried(.fish, in: statuses))
    }

    func testExcludedMilkPhraseDoesNotBlockOtherAllergensInTheSameFood() {
        // A real-world note combining a milk alternative with an actual
        // allergen shouldn't have the allergen masked out too.
        let statuses = AllergenTracker.statuses(foods: [food("Oat milk pancakes with peanut butter")])
        XCTAssertFalse(isTried(.dairy, in: statuses))
        XCTAssertTrue(isTried(.peanut, in: statuses))
    }

    private func isTried(_ allergen: CommonAllergen, in statuses: [AllergenStatus]) -> Bool {
        statuses.first { $0.allergen == allergen }?.isTried ?? false
    }

    private func food(_ name: String) -> SolidFoodEntry {
        SolidFoodEntry(id: UUID().uuidString, kidID: "kid", name: name, firstTriedDate: Date(), reaction: .ok, note: "")
    }
}
