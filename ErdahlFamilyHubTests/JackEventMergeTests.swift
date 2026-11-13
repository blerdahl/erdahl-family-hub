import XCTest
@testable import ErdahlFamilyHub

final class JackEventMergeTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - dedupedAcrossDevices (cross-device double-logging)

    private func nativeDiaper(_ id: String, at date: Date, kind: JackDiaperKind = .pee, loggedBy: String?) -> NativeLogEntry {
        var entry = NativeLogEntry.diaper(id: id, kidID: "jack", start: date, kind: kind)
        entry.loggedBy = loggedBy
        return entry
    }

    private func nativeBottleFeed(_ id: String, at date: Date, amount: Double, unit: VolumeUnit = .oz, loggedBy: String?) -> NativeLogEntry {
        var entry = NativeLogEntry.feed(
            id: id,
            kidID: "jack",
            start: date,
            fields: NativeFeedFields(feedKind: .bottle, bottleAmount: amount, bottleUnit: unit, leftSeconds: nil, rightSeconds: nil, solidFoodID: nil)
        )
        entry.loggedBy = loggedBy
        return entry
    }

    private func nativeSleep(_ id: String, at date: Date, loggedBy: String?) -> NativeLogEntry {
        var entry = NativeLogEntry.sleep(id: id, kidID: "jack", start: date)
        entry.loggedBy = loggedBy
        return entry
    }

    func testDedupedAcrossDevicesCollapsesSameDiaperFromDifferentLoggers() {
        let deduped = JackEventMerge.dedupedAcrossDevices([
            nativeDiaper("ben", at: base, kind: .poo, loggedBy: "ben"),
            nativeDiaper("jordyn", at: base.addingTimeInterval(90), kind: .poo, loggedBy: "jordyn")
        ])

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, "ben")
    }

    func testDedupedAcrossDevicesKeepsBothWhenLoggedBySameOrNil() {
        let sameLogger = JackEventMerge.dedupedAcrossDevices([
            nativeDiaper("a", at: base, loggedBy: "ben"),
            nativeDiaper("b", at: base.addingTimeInterval(60), loggedBy: "ben")
        ])
        XCTAssertEqual(sameLogger.count, 2)

        let unknownLogger = JackEventMerge.dedupedAcrossDevices([
            nativeDiaper("a", at: base, loggedBy: nil),
            nativeDiaper("b", at: base.addingTimeInterval(60), loggedBy: "ben")
        ])
        XCTAssertEqual(unknownLogger.count, 2)
    }

    func testDedupedAcrossDevicesKeepsBothWhenOutsideWindow() {
        let deduped = JackEventMerge.dedupedAcrossDevices([
            nativeDiaper("ben", at: base, loggedBy: "ben"),
            nativeDiaper("jordyn", at: base.addingTimeInterval(121), loggedBy: "jordyn")
        ])
        XCTAssertEqual(deduped.count, 2)
    }

    func testDedupedAcrossDevicesKeepsBothWhenDifferentKid() {
        var other = nativeDiaper("jordyn", at: base.addingTimeInterval(60), loggedBy: "jordyn")
        other.kidID = "other-kid"
        let deduped = JackEventMerge.dedupedAcrossDevices([
            nativeDiaper("ben", at: base, loggedBy: "ben"),
            other
        ])
        XCTAssertEqual(deduped.count, 2)
    }

    func testDedupedAcrossDevicesKeepsBothWhenDiaperKindDiffers() {
        let deduped = JackEventMerge.dedupedAcrossDevices([
            nativeDiaper("ben", at: base, kind: .pee, loggedBy: "ben"),
            nativeDiaper("jordyn", at: base.addingTimeInterval(60), kind: .poo, loggedBy: "jordyn")
        ])
        XCTAssertEqual(deduped.count, 2)
    }

    func testDedupedAcrossDevicesCollapsesBottleFeedWithinAmountTolerance() {
        let deduped = JackEventMerge.dedupedAcrossDevices([
            nativeBottleFeed("ben", at: base, amount: 4, unit: .oz, loggedBy: "ben"),
            nativeBottleFeed("jordyn", at: base.addingTimeInterval(60), amount: 120, unit: .ml, loggedBy: "jordyn")
        ])

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, "ben")
    }

    func testDedupedAcrossDevicesKeepsBothWhenBottleAmountsDifferSignificantly() {
        let deduped = JackEventMerge.dedupedAcrossDevices([
            nativeBottleFeed("ben", at: base, amount: 2, unit: .oz, loggedBy: "ben"),
            nativeBottleFeed("jordyn", at: base.addingTimeInterval(60), amount: 6, unit: .oz, loggedBy: "jordyn")
        ])
        XCTAssertEqual(deduped.count, 2)
    }

    func testDedupedAcrossDevicesCollapsesSleepMatchingOnStartAlone() {
        let deduped = JackEventMerge.dedupedAcrossDevices([
            nativeSleep("ben", at: base, loggedBy: "ben"),
            nativeSleep("jordyn", at: base.addingTimeInterval(90), loggedBy: "jordyn")
        ])

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, "ben")
    }
}
