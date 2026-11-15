import XCTest
@testable import ErdahlFamilyHub

final class AskHealthDisclaimerTests: XCTestCase {
    func testFeedTopicAlwaysShowsDisclaimer() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "How much did he eat today?", topic: .feed))
    }

    func testSleepTopicAlwaysShowsDisclaimer() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "How much did she sleep?", topic: .sleep))
    }

    func testPlainDiaperLogDoesNotShowDisclaimer() {
        XCTAssertFalse(AskHealthDisclaimer.applies(question: "Log a diaper", topic: .diaper))
    }

    func testHealthRelatedDiaperShowsDisclaimer() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "There's a rash with this diaper", topic: .diaper))
    }

    func testMedicineQuestionShowsDisclaimerWithNoTopic() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "How much Tylenol can I give him?", topic: nil))
    }

    func testFeverQuestionShowsDisclaimer() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "He has a fever, is that normal?", topic: nil))
    }

    func testVaccineQuestionShowsDisclaimer() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "When is his next vaccine due?", topic: nil))
    }

    func testAllergenQuestionShowsDisclaimer() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "Can I try peanut butter yet?", topic: nil))
    }

    func testGrowthQuestionShowsDisclaimer() {
        XCTAssertTrue(AskHealthDisclaimer.applies(question: "What percentile is he in?", topic: nil))
    }

    func testGroceryQuestionNeverShowsDisclaimer() {
        XCTAssertFalse(AskHealthDisclaimer.applies(question: "What's on the grocery list?", topic: .groceries))
    }

    func testScheduleQuestionNeverShowsDisclaimer() {
        XCTAssertFalse(AskHealthDisclaimer.applies(question: "What's on today?", topic: .schedule))
    }

    func testPlainQuestionWithNoHealthWordsAndNoTopicDoesNotShow() {
        XCTAssertFalse(AskHealthDisclaimer.applies(question: "What's the weather like?", topic: nil))
    }
}
