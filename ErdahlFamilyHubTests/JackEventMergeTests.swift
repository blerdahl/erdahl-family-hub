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
}
