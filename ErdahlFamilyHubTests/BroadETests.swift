import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): baby logging, multi-kid.
final class BroadETests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func diaper(_ id: String, kid: String = "a", at seconds: TimeInterval, kind: JackDiaperKind, by: String, wet: DiaperAmount? = nil) -> NativeLogEntry {
        var entry = NativeLogEntry.diaper(id: id, kidID: kid, start: base.addingTimeInterval(seconds), kind: kind, wetAmount: wet)
        entry.loggedBy = by
        return entry
    }

    // MARK: - One running sleep per child

    func testSecondSleepStartForTheSameChildIsADuplicate() {
        let running = NativeLogEntry.sleep(id: "s1", kidID: "a", start: base)
        let again = NativeLogEntry.sleep(id: "s2", kidID: "a", start: base.addingTimeInterval(1))
        XCTAssertTrue(NativeLogEntry.isDuplicateSleepStart(again, existing: [running], inFlightKidIDs: []))
        // Re-saving the running sleep (e.g. an edited start) is fine.
        XCTAssertFalse(NativeLogEntry.isDuplicateSleepStart(running, existing: [running], inFlightKidIDs: []))
    }

    func testSleepStartWhileTheFirstStartIsStillSavingIsADuplicate() {
        let tap = NativeLogEntry.sleep(id: "s2", kidID: "a", start: base)
        XCTAssertTrue(NativeLogEntry.isDuplicateSleepStart(tap, existing: [], inFlightKidIDs: ["a"]))
        XCTAssertFalse(NativeLogEntry.isDuplicateSleepStart(tap, existing: [], inFlightKidIDs: []))
    }

    func testTwinsCanEachHaveTheirOwnRunningSleep() {
        let twinA = NativeLogEntry.sleep(id: "s1", kidID: "a", start: base)
        let twinB = NativeLogEntry.sleep(id: "s2", kidID: "b", start: base.addingTimeInterval(5))
        XCTAssertFalse(NativeLogEntry.isDuplicateSleepStart(twinB, existing: [twinA], inFlightKidIDs: ["a"]))
        XCTAssertEqual([twinA, twinB].activeSleep(forKidID: "a")?.id, "s1")
        XCTAssertEqual([twinA, twinB].activeSleep(forKidID: "b")?.id, "s2")
    }

    func testFinishedSleepsAndOtherKindsNeverCountAsDuplicateStarts() {
        let finished = NativeLogEntry.sleep(id: "s1", kidID: "a", start: base, end: base.addingTimeInterval(3600))
        let newNap = NativeLogEntry.sleep(id: "s2", kidID: "a", start: base.addingTimeInterval(7200))
        XCTAssertFalse(NativeLogEntry.isDuplicateSleepStart(newNap, existing: [finished], inFlightKidIDs: []))
        let manualPast = NativeLogEntry.sleep(id: "s3", kidID: "a", start: base, end: base.addingTimeInterval(60))
        XCTAssertFalse(NativeLogEntry.isDuplicateSleepStart(manualPast, existing: [newNap], inFlightKidIDs: ["a"]))
        let feed = NativeLogEntry.feed(kidID: "a", start: base, fields: NativeFeedFields(feedKind: .bottle))
        XCTAssertFalse(NativeLogEntry.isDuplicateSleepStart(feed, existing: [newNap], inFlightKidIDs: ["a"]))
    }

    // MARK: - Diaper and wipe reminders per child

    func testDiaperReminderNamesTheChildOnlyWithSeveralKids() {
        XCTAssertEqual(DiaperSupplyReminder.title(base: "Diapers", kidName: "Ava", includeKidName: true), "Diapers for Ava")
        XCTAssertEqual(DiaperSupplyReminder.title(base: "Diapers", kidName: "Ava", includeKidName: false), "Diapers")
        XCTAssertEqual(DiaperSupplyReminder.title(base: "Wipes", kidName: "  ", includeKidName: true), "Wipes")
    }

    func testOneKidsDiaperReminderDoesNotHideAnotherKidsDip() {
        let open = ["Diapers for Ava", "Milk"]
        XCTAssertTrue(DiaperSupplyReminder.hasExisting(openTitles: open, matchWord: "diaper", kidName: "Ava", includeKidName: true))
        XCTAssertFalse(DiaperSupplyReminder.hasExisting(openTitles: open, matchWord: "diaper", kidName: "Leo", includeKidName: true))
        XCTAssertFalse(DiaperSupplyReminder.hasExisting(openTitles: open, matchWord: "wipe", kidName: "Ava", includeKidName: true))
        // One kid: any diaper item counts.
        XCTAssertTrue(DiaperSupplyReminder.hasExisting(openTitles: ["Pampers diapers"], matchWord: "diaper", kidName: "Ava", includeKidName: false))
    }

    // MARK: - Cross-device diaper dedupe keeps its order

    func testMoreDetailedDuplicateMovesToTheTailSoALaterDuplicateIsStillCaught() {
        let a = diaper("A", at: 0, kind: .pee, by: "mom")
        let b = diaper("B", at: 50, kind: .poo, by: "mom")
        let c = diaper("C", at: 60, kind: .pee, by: "dad", wet: .medium)
        let d = diaper("D", at: 175, kind: .pee, by: "mom", wet: .medium)
        let kept = JackEventMerge.dedupedAcrossDevices([a, b, c, d])
        XCTAssertEqual(kept.map(\.id).sorted(), ["B", "C"])
        XCTAssertEqual(kept.map(\.start), kept.map(\.start).sorted())
    }

    func testDifferentKidsDiapersAtTheSameMomentAreNeverMerged() {
        let kept = JackEventMerge.dedupedAcrossDevices([
            diaper("A", kid: "a", at: 0, kind: .pee, by: "mom"),
            diaper("B", kid: "b", at: 10, kind: .pee, by: "dad")
        ])
        XCTAssertEqual(kept.count, 2)
    }
}
