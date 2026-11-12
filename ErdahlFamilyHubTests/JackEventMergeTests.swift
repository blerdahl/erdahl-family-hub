import XCTest
@testable import ErdahlFamilyHub

final class JackEventMergeTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func feed(_ id: String, at date: Date, kind: JackFeedKind = .bottle) -> JackFeedEvent {
        JackFeedEvent(id: id, start: date, kind: kind)
    }

    private func diaper(_ id: String, at date: Date, kind: JackDiaperKind = .pee) -> JackDiaperEvent {
        JackDiaperEvent(id: id, start: date, kind: kind)
    }

    private func sleep(_ id: String, at date: Date) -> JackSleepEvent {
        JackSleepEvent(id: id, start: date, end: date.addingTimeInterval(1800))
    }

    private func mergeFeeds(huckleberry: [JackFeedEvent], native: [JackFeedEvent]) -> [JackFeedEvent] {
        JackEventMerge.merge(huckleberry: huckleberry, native: native, start: \.start, sameKind: { $0.kind == $1.kind })
    }

    private func mergeDiapers(huckleberry: [JackDiaperEvent], native: [JackDiaperEvent]) -> [JackDiaperEvent] {
        JackEventMerge.merge(huckleberry: huckleberry, native: native, start: \.start, sameKind: { $0.kind == $1.kind })
    }

    private func mergeSleeps(huckleberry: [JackSleepEvent], native: [JackSleepEvent]) -> [JackSleepEvent] {
        JackEventMerge.merge(huckleberry: huckleberry, native: native, start: \.start, sameKind: { _, _ in true })
    }

    func testKeepsHuckleberryAndNativeWhenThereIsNoOverlap() {
        let merged = mergeFeeds(
            huckleberry: [feed("h1", at: base)],
            native: [feed("n1", at: base.addingTimeInterval(3600))]
        )

        XCTAssertEqual(Set(merged.map(\.id)), ["h1", "n1"])
    }

    func testDropsHuckleberryEntryThatSharesAnIDWithANativeEntry() {
        let merged = mergeFeeds(
            huckleberry: [feed("shared", at: base)],
            native: [feed("shared", at: base.addingTimeInterval(1800))]
        )

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.id, "shared")
    }

    func testDropsHuckleberryEntryOfTheSameKindWithinTwoMinutesOfANativeEntry() {
        let merged = mergeFeeds(
            huckleberry: [feed("h1", at: base.addingTimeInterval(110))],
            native: [feed("n1", at: base)]
        )

        XCTAssertEqual(merged.map(\.id), ["n1"])
    }

    func testKeepsBothWhenMoreThanTwoMinutesApart() {
        let merged = mergeFeeds(
            huckleberry: [feed("h1", at: base.addingTimeInterval(121))],
            native: [feed("n1", at: base)]
        )

        XCTAssertEqual(Set(merged.map(\.id)), ["h1", "n1"])
    }

    func testKeepsBothWhenWithinTheWindowButDifferentKinds() {
        let merged = mergeFeeds(
            huckleberry: [feed("h1", at: base.addingTimeInterval(30), kind: .breast)],
            native: [feed("n1", at: base, kind: .bottle)]
        )

        XCTAssertEqual(Set(merged.map(\.id)), ["h1", "n1"])
    }

    func testDiaperMergeMatchesOnKindAndWindow() {
        let merged = mergeDiapers(
            huckleberry: [diaper("h1", at: base.addingTimeInterval(60), kind: .poo)],
            native: [diaper("n1", at: base, kind: .poo)]
        )

        XCTAssertEqual(merged.map(\.id), ["n1"])
    }

    func testSleepMergeIgnoresKindAndMatchesOnWindowAlone() {
        let merged = mergeSleeps(
            huckleberry: [sleep("h1", at: base.addingTimeInterval(90))],
            native: [sleep("n1", at: base)]
        )

        XCTAssertEqual(merged.map(\.id), ["n1"])
    }

    func testEmptyNativeKeepsAllHuckleberryEntries() {
        let merged = mergeFeeds(
            huckleberry: [feed("h1", at: base), feed("h2", at: base.addingTimeInterval(7200))],
            native: []
        )

        XCTAssertEqual(Set(merged.map(\.id)), ["h1", "h2"])
    }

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
