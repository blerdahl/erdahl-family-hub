import XCTest
@testable import ErdahlFamilyHub

final class EventQuickEntryParserTests: XCTestCase {
    func testEmptyTextReturnsNil() {
        XCTAssertNil(EventQuickEntryParser.parse(""))
        XCTAssertNil(EventQuickEntryParser.parse("   "))
    }

    func testPullsTheTitleAndTimeFromAPhrase() {
        let now = Date()
        guard let entry = EventQuickEntryParser.parse("Dentist tomorrow at 3pm", now: now) else {
            return XCTFail("expected a parsed entry")
        }
        XCTAssertEqual(entry.title, "Dentist")
        XCTAssertTrue(entry.hasTime)
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        XCTAssertTrue(calendar.isDate(entry.start, inSameDayAs: tomorrow))
        XCTAssertEqual(calendar.component(.hour, from: entry.start), 15)
    }

    func testDayOnlyPhraseHasNoTime() {
        guard let entry = EventQuickEntryParser.parse("Jordyn's birthday on Thursday") else {
            return XCTFail("expected a parsed entry")
        }
        XCTAssertEqual(entry.title, "Jordyn's birthday")
        XCTAssertFalse(entry.hasTime)
    }

    func testNoDatePhraseFallsBackToTheWholeLineAsTitle() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let calendar = Calendar.current
        guard let entry = EventQuickEntryParser.parse("Family game night", now: now, calendar: calendar) else {
            return XCTFail("expected a parsed entry")
        }
        XCTAssertEqual(entry.title, "Family game night")
        XCTAssertFalse(entry.hasTime)
        let expectedStart = calendar.date(byAdding: .hour, value: 1, to: now) ?? now
        XCTAssertEqual(entry.start.timeIntervalSince1970, expectedStart.timeIntervalSince1970, accuracy: 1)
    }
}
