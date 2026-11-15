import XCTest
@testable import ErdahlFamilyHub

@MainActor
final class NursingTimerStoreTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "NursingTimerStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testStartBanksNoSecondsUntilTimePasses() {
        let defaults = makeDefaults()
        let store = NursingTimerStore(defaults: defaults)

        store.start(kidID: "kid-1", side: .left)
        // `start()` stamps `startedAt`/`segmentStartedAt` with the wall-clock
        // `Date()`, so `now` has to be relative to that, not a fixed epoch
        // instant — a fixed 1970 `now` is always before a 2026 `startedAt`,
        // which `seconds(for:now:)`/`elapsedSeconds(now:)` clamp to 0 via
        // `max(0, ...)`, same as a real clock never running backwards.
        let startedAt = store.session!.startedAt

        XCTAssertEqual(store.seconds(for: .left, now: startedAt), 0, accuracy: 0.001)
        XCTAssertEqual(store.seconds(for: .right, now: startedAt), 0, accuracy: 0.001)

        let later = startedAt.addingTimeInterval(90)
        XCTAssertEqual(store.seconds(for: .left, now: later), 90, accuracy: 0.001)
        XCTAssertEqual(store.elapsedSeconds(now: later), 90, accuracy: 0.001)
    }

    func testSwitchSideBanksThePreviousSideAndAccumulatesIndependently() {
        let defaults = makeDefaults()
        let store = NursingTimerStore(defaults: defaults)

        store.start(kidID: "kid-1", side: .left)
        let session = store.session
        XCTAssertNotNil(session)

        // Simulate 60s on the left by rewinding the segment start.
        var withElapsedLeft = session!
        withElapsedLeft.segmentStartedAt = withElapsedLeft.startedAt.addingTimeInterval(-60)
        persist(withElapsedLeft, in: defaults)
        let resumed = NursingTimerStore(defaults: defaults)

        resumed.switchSide()
        XCTAssertEqual(resumed.session?.currentSide, .right)
        XCTAssertEqual(resumed.session?.leftSeconds ?? 0, 60, accuracy: 2.0)
        XCTAssertEqual(resumed.session?.rightSeconds ?? 0, 0, accuracy: 0.001)

        // Right now accumulates on its own; left stays banked.
        let afterSwitch = resumed.session!.segmentStartedAt.addingTimeInterval(30)
        XCTAssertEqual(resumed.seconds(for: .right, now: afterSwitch), 30, accuracy: 0.5)
        XCTAssertEqual(resumed.seconds(for: .left, now: afterSwitch), 60, accuracy: 2.0)
    }

    func testSelectSideStartsWhenNothingRunningAndSwitchesWhenRunning() {
        let defaults = makeDefaults()
        let store = NursingTimerStore(defaults: defaults)

        store.selectSide(kidID: "kid-1", side: .right)
        XCTAssertEqual(store.session?.currentSide, .right)
        XCTAssertEqual(store.session?.kidID, "kid-1")

        // Tapping the already-running side is a no-op (no pause).
        let before = store.session
        store.selectSide(kidID: "kid-1", side: .right)
        XCTAssertEqual(store.session, before)

        // Tapping the other side switches.
        store.selectSide(kidID: "kid-1", side: .left)
        XCTAssertEqual(store.session?.currentSide, .left)
    }

    func testStopAndSaveReturnsOnlyPositiveSidesThenClearsPersistence() {
        let defaults = makeDefaults()
        let store = NursingTimerStore(defaults: defaults)

        store.start(kidID: "kid-7", side: .left)
        let startedAt = store.session!.startedAt
        var withElapsed = store.session!
        withElapsed.segmentStartedAt = startedAt.addingTimeInterval(-45)
        persist(withElapsed, in: defaults)
        let resumed = NursingTimerStore(defaults: defaults)

        let result = resumed.stopAndSave()
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.kidID, "kid-7")
        XCTAssertEqual(result?.startedAt, startedAt)
        XCTAssertEqual(result?.leftSeconds ?? 0, 45, accuracy: 2.0)
        XCTAssertNil(result?.rightSeconds)

        XCTAssertNil(resumed.session)
        XCTAssertNil(NursingTimerStore(defaults: defaults).session)
    }

    func testCancelClearsPersistenceAndLogsNothing() {
        let defaults = makeDefaults()
        let store = NursingTimerStore(defaults: defaults)

        store.start(kidID: "kid-1", side: .left)
        store.cancel()

        XCTAssertNil(store.session)
        XCTAssertNil(store.stopAndSave())
        XCTAssertNil(NursingTimerStore(defaults: defaults).session)
    }

    func testReloadingFromTheSameDefaultsResumesTheSession() {
        let defaults = makeDefaults()
        let store = NursingTimerStore(defaults: defaults)
        store.start(kidID: "kid-9", side: .right)

        let resumed = NursingTimerStore(defaults: defaults)
        XCTAssertEqual(resumed.session?.kidID, "kid-9")
        XCTAssertEqual(resumed.session?.currentSide, .right)
        XCTAssertEqual(resumed.session?.startedAt, store.session?.startedAt)
        XCTAssertEqual(resumed.session?.leftSeconds, 0)
        XCTAssertEqual(resumed.session?.rightSeconds, 0)
    }

    func testBankedSecondsSumsBothSidesIncludingTheOpenSegment() {
        let defaults = makeDefaults()
        let store = NursingTimerStore(defaults: defaults)

        store.start(kidID: "kid-1", side: .left)
        let startedAt = store.session!.startedAt
        var withElapsedLeft = store.session!
        withElapsedLeft.segmentStartedAt = startedAt.addingTimeInterval(-40)
        persist(withElapsedLeft, in: defaults)
        let resumed = NursingTimerStore(defaults: defaults)

        XCTAssertEqual(resumed.bankedSeconds(now: resumed.session!.segmentStartedAt.addingTimeInterval(40)), 40, accuracy: 0.5)

        resumed.switchSide()
        let afterSwitch = resumed.session!.segmentStartedAt.addingTimeInterval(30)
        XCTAssertEqual(resumed.bankedSeconds(now: afterSwitch), 70, accuracy: 2.0)
    }

    private func persist(_ session: NursingSession, in defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(session) else {
            XCTFail("Failed to encode session")
            return
        }
        defaults.set(data, forKey: "phone.nursingSession")
    }
}
