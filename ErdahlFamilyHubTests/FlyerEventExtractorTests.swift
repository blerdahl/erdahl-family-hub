import XCTest
@testable import ErdahlFamilyHub

final class FlyerEventExtractorTests: XCTestCase {
    func testNoTextReturnsNoCandidates() {
        XCTAssertTrue(FlyerEventExtractor.candidates(from: []).isEmpty)
        XCTAssertTrue(FlyerEventExtractor.candidates(from: ["", "   "]).isEmpty)
    }

    func testNoDatePhraseReturnsNoCandidates() {
        let candidates = FlyerEventExtractor.candidates(from: ["Spring Carnival", "Lincoln Elementary"])
        XCTAssertTrue(candidates.isEmpty)
    }

    func testDateAndTimeSplitAcrossLinesWithALocationLine() {
        let lines = ["Spring Carnival", "Saturday, May 9", "10am - 2pm", "Lincoln Elementary"]
        let candidates = FlyerEventExtractor.candidates(from: lines)
        guard let first = candidates.first else {
            return XCTFail("expected at least one candidate")
        }
        XCTAssertEqual(first.title, "Spring Carnival")
        XCTAssertEqual(first.location, "Lincoln Elementary")
        XCTAssertTrue(first.hasTime)
        let calendar = Calendar.current
        XCTAssertEqual(calendar.component(.month, from: first.start), 5)
        XCTAssertEqual(calendar.component(.day, from: first.start), 9)
        XCTAssertEqual(calendar.component(.hour, from: first.start), 10)
    }

    func testDateAndTimeOnOneLineWithARoomLocation() {
        let lines = ["Parent-Teacher Conferences", "Thursday, November 20, 6:00 PM", "Room 204"]
        let candidates = FlyerEventExtractor.candidates(from: lines)
        guard let first = candidates.first else {
            return XCTFail("expected at least one candidate")
        }
        XCTAssertEqual(first.title, "Parent-Teacher Conferences")
        XCTAssertEqual(first.location, "Room 204")
        XCTAssertTrue(first.hasTime)
        let calendar = Calendar.current
        XCTAssertEqual(calendar.component(.month, from: first.start), 11)
        XCTAssertEqual(calendar.component(.day, from: first.start), 20)
        XCTAssertEqual(calendar.component(.hour, from: first.start), 18)
    }
}
