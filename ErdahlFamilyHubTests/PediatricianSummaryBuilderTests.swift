import XCTest
@testable import ErdahlFamilyHub

final class PediatricianSummaryBuilderTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func feed(
        _ id: String,
        at offset: TimeInterval,
        kind: JackFeedKind,
        bottleAmount: Double? = nil,
        bottleUnit: VolumeUnit? = nil,
        leftSeconds: Double? = nil,
        rightSeconds: Double? = nil
    ) -> JackFeedEvent {
        JackFeedEvent(
            id: id,
            start: base.addingTimeInterval(offset),
            kind: kind,
            bottleAmount: bottleAmount,
            bottleUnit: bottleUnit,
            leftSeconds: leftSeconds,
            rightSeconds: rightSeconds
        )
    }

    private func diaper(_ id: String, at offset: TimeInterval, kind: JackDiaperKind) -> JackDiaperEvent {
        JackDiaperEvent(id: id, start: base.addingTimeInterval(offset), kind: kind)
    }

    // MARK: - Feeding

    func testFeedingSummaryIsEmptyWhenNoFeedsAreInWindow() {
        let summary = PediatricianSummaryBuilder.feedingSummary(
            feeds: [feed("f1", at: -1000, kind: .bottle, bottleAmount: 4, bottleUnit: .oz)],
            start: base,
            end: base.addingTimeInterval(3600),
            unit: .oz
        )
        XCTAssertTrue(summary.isEmpty)
        XCTAssertEqual(summary.totalFeeds, 0)
        XCTAssertNil(summary.bottleTotalText)
    }

    func testFeedingSummaryCountsKindsAndTotalsBottleAmount() {
        let feeds = [
            feed("f1", at: 0, kind: .bottle, bottleAmount: 4, bottleUnit: .oz),
            feed("f2", at: 100, kind: .bottle, bottleAmount: 60, bottleUnit: .ml),
            feed("f3", at: 200, kind: .breast, leftSeconds: 300, rightSeconds: 0),
            feed("f4", at: 300, kind: .solids)
        ]
        let summary = PediatricianSummaryBuilder.feedingSummary(
            feeds: feeds,
            start: base,
            end: base.addingTimeInterval(3600),
            unit: .oz
        )
        XCTAssertEqual(summary.totalFeeds, 4)
        XCTAssertEqual(summary.bottleFeeds, 2)
        XCTAssertEqual(summary.breastFeeds, 1)
        XCTAssertEqual(summary.solidFeeds, 1)
        XCTAssertEqual(summary.bottleFeedsWithAmount, 2)
        XCTAssertEqual(summary.bottleFeedsMissingAmount, 0)
        XCTAssertNotNil(summary.bottleTotalText)
        XCTAssertTrue(summary.bottleTotalText?.contains("oz") ?? false)
        XCTAssertEqual(summary.breastFeedsWithDuration, 1)
        XCTAssertEqual(summary.nursingTotalDurationText, "5 min")
    }

    /// A bottle feed logged without an amount must not pull the total down
    /// toward zero — it's excluded from the total and tallied separately.
    func testBottleFeedMissingAmountIsExcludedFromTotalNotCountedAsZero() {
        let feeds = [
            feed("f1", at: 0, kind: .bottle, bottleAmount: 4, bottleUnit: .oz),
            feed("f2", at: 100, kind: .bottle, bottleAmount: nil, bottleUnit: nil)
        ]
        let summary = PediatricianSummaryBuilder.feedingSummary(
            feeds: feeds,
            start: base,
            end: base.addingTimeInterval(3600),
            unit: .oz
        )
        XCTAssertEqual(summary.bottleFeeds, 2)
        XCTAssertEqual(summary.bottleFeedsWithAmount, 1)
        XCTAssertEqual(summary.bottleFeedsMissingAmount, 1)
        XCTAssertEqual(summary.bottleTotalText, VolumeText.bothUnits(4, unit: .oz))
    }

    func testAllBottleFeedsMissingAmountLeavesTotalTextNil() {
        let summary = PediatricianSummaryBuilder.feedingSummary(
            feeds: [feed("f1", at: 0, kind: .bottle)],
            start: base,
            end: base.addingTimeInterval(3600),
            unit: .oz
        )
        XCTAssertEqual(summary.bottleFeeds, 1)
        XCTAssertEqual(summary.bottleFeedsMissingAmount, 1)
        XCTAssertNil(summary.bottleTotalText)
    }

    func testNursingFeedMissingDurationIsExcludedFromTotal() {
        let feeds = [
            feed("f1", at: 0, kind: .breast, leftSeconds: 60, rightSeconds: 60),
            feed("f2", at: 100, kind: .breast)
        ]
        let summary = PediatricianSummaryBuilder.feedingSummary(
            feeds: feeds,
            start: base,
            end: base.addingTimeInterval(3600),
            unit: .oz
        )
        XCTAssertEqual(summary.breastFeeds, 2)
        XCTAssertEqual(summary.breastFeedsWithDuration, 1)
        XCTAssertEqual(summary.breastFeedsMissingDuration, 1)
        XCTAssertEqual(summary.nursingTotalDurationText, "2 min")
    }

    func testUnboundedStartIncludesEveryFeedUpToEnd() {
        let feeds = [
            feed("old", at: -1_000_000, kind: .bottle, bottleAmount: 2, bottleUnit: .oz),
            feed("new", at: 0, kind: .bottle, bottleAmount: 2, bottleUnit: .oz)
        ]
        let summary = PediatricianSummaryBuilder.feedingSummary(feeds: feeds, start: nil, end: base, unit: .oz)
        XCTAssertEqual(summary.totalFeeds, 2)
    }

    // MARK: - Diapers

    func testDiaperSummaryCountsEachKindExactlyOnceNoDoubleCountingBoth() {
        let diapers = [
            diaper("d1", at: 0, kind: .pee),
            diaper("d2", at: 60, kind: .poo),
            diaper("d3", at: 120, kind: .both),
            diaper("d4", at: 180, kind: .dry)
        ]
        let summary = PediatricianSummaryBuilder.diaperSummary(diapers: diapers, start: base, end: base.addingTimeInterval(3600))
        // `total` matches the dashboard's `diaperCount` — wet + dirty +
        // both — and doesn't count the dry check as a diaper change.
        XCTAssertEqual(summary.total, 3)
        XCTAssertEqual(summary.wetOnly, 1)
        XCTAssertEqual(summary.dirtyOnly, 1)
        XCTAssertEqual(summary.both, 1)
        XCTAssertEqual(summary.dry, 1)
        XCTAssertEqual(summary.wetOnly + summary.dirtyOnly + summary.both, summary.total)
    }

    func testDiaperSummaryIsEmptyOutsideWindow() {
        let summary = PediatricianSummaryBuilder.diaperSummary(
            diapers: [diaper("d1", at: -10_000, kind: .pee)],
            start: base,
            end: base.addingTimeInterval(3600)
        )
        XCTAssertTrue(summary.isEmpty)
    }

    func testDiaperSummaryWithOnlyDryChecksIsNotEmptyButTotalIsZero() {
        let diapers = [diaper("d1", at: 0, kind: .dry)]
        let summary = PediatricianSummaryBuilder.diaperSummary(diapers: diapers, start: base, end: base.addingTimeInterval(3600))
        XCTAssertEqual(summary.total, 0)
        XCTAssertEqual(summary.dry, 1)
        XCTAssertFalse(summary.isEmpty)
    }

    // MARK: - Diaper optional details

    func testDiaperDetailSummaryIsEmptyWhenNoDiaperInWindowHasAnyDetail() {
        let diapers = [
            diaper("d1", at: 0, kind: .pee),
            diaper("d2", at: 60, kind: .poo)
        ]
        let summary = PediatricianSummaryBuilder.diaperDetailSummary(diapers: diapers, start: base, end: base.addingTimeInterval(3600))
        XCTAssertTrue(summary.isEmpty)
        XCTAssertTrue(summary.entries.isEmpty)
        XCTAssertFalse(summary.includesPediatricianColorMention)
    }

    /// A plain quick log mixed into the same window as a detailed entry
    /// must not show up in `entries` — only diapers with a detail set appear.
    func testDiaperDetailSummaryOnlyIncludesEntriesThatHaveDetailsSet() {
        var detailed = JackDiaperEvent(id: "d1", start: base.addingTimeInterval(0), kind: .poo)
        detailed.stoolColor = .brown
        detailed.consistency = .soft
        let plain = JackDiaperEvent(id: "d2", start: base.addingTimeInterval(60), kind: .pee)

        let summary = PediatricianSummaryBuilder.diaperDetailSummary(diapers: [detailed, plain], start: base, end: base.addingTimeInterval(3600))
        XCTAssertFalse(summary.isEmpty)
        XCTAssertEqual(summary.entries.count, 1)
        XCTAssertEqual(summary.entries.first?.id, "d1")
        XCTAssertEqual(summary.colorsLogged, ["Brown"])
        XCTAssertEqual(summary.consistenciesLogged, ["Soft"])
        XCTAssertFalse(summary.includesPediatricianColorMention)
        XCTAssertEqual(summary.rashNotedCount, 0)
    }

    /// Red, black, and white-or-gray are the pediatrician-flag colors — any
    /// one of them in the window should surface the same gentle mention the
    /// editor shows, without alarming language.
    func testDiaperDetailSummaryFlagsRedBlackOrWhiteGrayColors() {
        for flaggedColor in [DiaperStoolColor.red, .black, .whiteGray] {
            var entry = JackDiaperEvent(id: "flagged", start: base, kind: .poo)
            entry.stoolColor = flaggedColor
            let summary = PediatricianSummaryBuilder.diaperDetailSummary(diapers: [entry], start: base, end: base.addingTimeInterval(3600))
            XCTAssertTrue(summary.includesPediatricianColorMention, "expected \(flaggedColor) to flag the pediatrician mention")
        }

        var unflagged = JackDiaperEvent(id: "ok", start: base, kind: .poo)
        unflagged.stoolColor = .yellow
        let okSummary = PediatricianSummaryBuilder.diaperDetailSummary(diapers: [unflagged], start: base, end: base.addingTimeInterval(3600))
        XCTAssertFalse(okSummary.includesPediatricianColorMention)
    }

    func testDiaperDetailSummaryCountsRashAndDedupesRepeatedColorsAndConsistencies() {
        var d1 = JackDiaperEvent(id: "d1", start: base.addingTimeInterval(0), kind: .poo)
        d1.stoolColor = .yellow
        d1.consistency = .seedy
        d1.hasRash = true
        var d2 = JackDiaperEvent(id: "d2", start: base.addingTimeInterval(60), kind: .poo)
        d2.stoolColor = .yellow
        d2.consistency = .seedy
        d2.hasRash = true

        let summary = PediatricianSummaryBuilder.diaperDetailSummary(diapers: [d1, d2], start: base, end: base.addingTimeInterval(3600))
        XCTAssertEqual(summary.colorsLogged, ["Yellow"])
        XCTAssertEqual(summary.consistenciesLogged, ["Seedy"])
        XCTAssertEqual(summary.rashNotedCount, 2)
        XCTAssertEqual(summary.entries.count, 2)
    }

    // MARK: - Report period

    func testLast7DaysIntervalIsSevenDaysBeforeEnd() {
        let calendar = Calendar(identifier: .gregorian)
        let end = base
        let (start, resolvedEnd) = PediatricianReportPeriod.last7Days.interval(endingAt: end, calendar: calendar)
        XCTAssertEqual(resolvedEnd, end)
        XCTAssertEqual(start, calendar.date(byAdding: .day, value: -7, to: end))
    }

    func testAllTimeIntervalHasNoStart() {
        let (start, _) = PediatricianReportPeriod.allTime.interval(endingAt: base, calendar: .current)
        XCTAssertNil(start)
    }
}
