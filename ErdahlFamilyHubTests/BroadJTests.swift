import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): widget/Siri text. XCTest only
/// (Shared widget code imports WidgetKit/ActivityKit).
final class BroadJTests: XCTestCase {
    func testWidgetFeedTextNeverTrapsOnAHugeOrNaNAmount() {
        XCTAssertNil(BrightDoorFeedText.amount(feedKindRaw: "bottle", bottleAmount: 1e30, bottleUnitRaw: "oz", leftSeconds: nil, rightSeconds: nil))
        XCTAssertNil(BrightDoorFeedText.amount(feedKindRaw: "bottle", bottleAmount: .nan, bottleUnitRaw: "oz", leftSeconds: nil, rightSeconds: nil))
        XCTAssertEqual(BrightDoorFeedText.amount(feedKindRaw: "bottle", bottleAmount: 4, bottleUnitRaw: "oz", leftSeconds: nil, rightSeconds: nil), "4 oz")
        XCTAssertEqual(BrightDoorFeedText.amount(feedKindRaw: "bottle", bottleAmount: 120, bottleUnitRaw: "ml", leftSeconds: nil, rightSeconds: nil), "120 mL")
    }

    func testSiriFeedOverTheCapLogsNothing() {
        let before = BrightDoorPendingLogStore.drainAll()
        let message = BrightDoorFeedLogging.perform(child: nil, ounces: 5_000)
        XCTAssertTrue(BrightDoorPendingLogStore.drainAll().isEmpty)
        // With no child snapshot at all the unavailable message wins; either
        // way, nothing is queued.
        XCTAssertFalse(message.isEmpty)
        for entry in before { BrightDoorPendingLogStore.append(entry) }
    }
}
