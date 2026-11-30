import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): pediatrician / baby book PDFs.
final class BroadFTests: XCTestCase {
    private let end = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        return cal
    }

    // MARK: - File names

    func testPlainNameKeepsItsShapeWithSpacesAsDashes() {
        XCTAssertEqual(ExportFileName.pdf(kidName: "Mia Rose", suffix: "Summary"), "BrightDoor-Mia-Rose-Summary.pdf")
    }

    func testSlashOrColonInANicknameCannotBecomeAFolder() {
        let name = ExportFileName.pdf(kidName: "A/B: twins", suffix: "BabyBook")
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.contains(":"))
        XCTAssertEqual(name, "BrightDoor-A-B--twins-BabyBook.pdf")
    }

    func testEmptyOrDotOnlyNameStillGetsAUsableFileName() {
        XCTAssertEqual(ExportFileName.pdf(kidName: "", suffix: "Summary"), "BrightDoor-Kid-Summary.pdf")
        XCTAssertEqual(ExportFileName.pdf(kidName: "..", suffix: "Summary"), "BrightDoor-Kid-Summary.pdf")
    }

    func testNonLatinNamesAreKept() {
        XCTAssertEqual(ExportFileName.pdf(kidName: "Zoë", suffix: "Summary"), "BrightDoor-Zoë-Summary.pdf")
    }

    // MARK: - Report window

    func testSevenDayWindowIncludesItsStartAndEndAndNothingOlder() {
        let (start, windowEnd) = PediatricianReportPeriod.last7Days.interval(endingAt: end, calendar: calendar)
        let edge = start!
        let diapers = [
            JackDiaperEvent(id: "old", start: edge.addingTimeInterval(-1), kind: .pee),
            JackDiaperEvent(id: "first", start: edge, kind: .poo),
            JackDiaperEvent(id: "last", start: windowEnd, kind: .both),
            JackDiaperEvent(id: "future", start: windowEnd.addingTimeInterval(60), kind: .pee),
        ]
        let summary = PediatricianSummaryBuilder.diaperSummary(diapers: diapers, start: start, end: windowEnd)
        XCTAssertEqual(summary.total, 2)
        XCTAssertEqual(summary.dirtyOnly, 1)
        XCTAssertEqual(summary.both, 1)
        XCTAssertEqual(summary.wetOnly, 0)
    }

    func testAllTimeHasNoStartAndCountsEverything() {
        let (start, _) = PediatricianReportPeriod.allTime.interval(endingAt: end, calendar: calendar)
        XCTAssertNil(start)
        let feeds = [JackFeedEvent(id: "f", start: Date(timeIntervalSince1970: 0), kind: .bottle, bottleAmount: 4, bottleUnit: .oz)]
        XCTAssertEqual(PediatricianSummaryBuilder.feedingSummary(feeds: feeds, start: nil, end: end, unit: .oz).totalFeeds, 1)
    }

    func testBottlesWithoutAmountAndBadAmountsNeverInflateTheTotal() {
        let feeds = [
            JackFeedEvent(id: "a", start: end, kind: .bottle, bottleAmount: 4, bottleUnit: .oz),
            JackFeedEvent(id: "b", start: end, kind: .bottle, bottleAmount: nil, bottleUnit: nil),
            JackFeedEvent(id: "c", start: end, kind: .bottle, bottleAmount: .nan, bottleUnit: .oz),
            JackFeedEvent(id: "d", start: end, kind: .bottle, bottleAmount: -3, bottleUnit: .oz),
        ]
        let summary = PediatricianSummaryBuilder.feedingSummary(feeds: feeds, start: nil, end: end, unit: .oz)
        XCTAssertEqual(summary.bottleFeeds, 4)
        XCTAssertEqual(summary.bottleFeedsWithAmount, 1)
        XCTAssertEqual(summary.bottleFeedsMissingAmount, 3)
        XCTAssertNotNil(summary.bottleTotalText)
    }

    func testDryChecksAreShownButNotCountedAsChanges() {
        let diapers = [JackDiaperEvent(id: "d", start: end, kind: .dry), JackDiaperEvent(id: "w", start: end, kind: .pee)]
        let summary = PediatricianSummaryBuilder.diaperSummary(diapers: diapers, start: nil, end: end)
        XCTAssertEqual(summary.total, 1)
        XCTAssertEqual(summary.dry, 1)
    }

    func testEmptyWindowGivesEmptySummaries() {
        XCTAssertTrue(PediatricianSummaryBuilder.feedingSummary(feeds: [], start: nil, end: end, unit: .oz).isEmpty)
        XCTAssertEqual(PediatricianSummaryBuilder.diaperSummary(diapers: [], start: nil, end: end), .empty)
    }
}
