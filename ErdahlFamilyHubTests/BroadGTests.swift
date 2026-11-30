import XCTest
@testable import ErdahlFamilyHub

/// Broad pre-launch pass (Nov 30, 2026): Watch / widget / Siri logging.
final class BroadGTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    func testQueuedWatchStopOlderThanTheRunningSleepDoesNotEndIt() {
        // Watch: start 1:00 → stop 1:30 queued offline. Phone meanwhile
        // starts a new sleep at 2:00. The 1:30 stop arrives at 2:10.
        let running = NativeLogEntry.sleep(id: "phone", kidID: "a", start: base.addingTimeInterval(3600))
        let staleStop = BrightDoorWatchLogRequest.sleepStop(kidID: "a", at: base.addingTimeInterval(1800))
        XCTAssertEqual(
            WatchLogRequestHandler.decide(request: staleStop, isPremiumActive: true, activeSleep: running),
            .notAsleep
        )
    }

    func testWatchStopAfterTheRunningSleepStartedEndsIt() {
        let running = NativeLogEntry.sleep(id: "s", kidID: "a", start: base)
        let stop = BrightDoorWatchLogRequest.sleepStop(kidID: "a", at: base.addingTimeInterval(1200))
        guard case .stopSleep(let ended) = WatchLogRequestHandler.decide(request: stop, isPremiumActive: true, activeSleep: running) else {
            return XCTFail("expected stopSleep")
        }
        XCTAssertEqual(ended.id, "s")
        XCTAssertEqual(ended.sleep?.end, base.addingTimeInterval(1200))
    }

    func testWatchStopAtTheSameInstantAsTheStartIsAllowed() {
        let running = NativeLogEntry.sleep(id: "s", kidID: "a", start: base)
        let stop = BrightDoorWatchLogRequest.sleepStop(kidID: "a", at: base)
        if case .stopSleep = WatchLogRequestHandler.decide(request: stop, isPremiumActive: true, activeSleep: running) {} else {
            XCTFail("expected stopSleep")
        }
    }

    func testResentWatchRequestKeepsItsIDSoTheRetryOverwritesInsteadOfDuplicating() {
        let request = BrightDoorWatchLogRequest.diaper(kidID: "b", kind: .both, at: base)
        let first = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil)
        let retry = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil)
        XCTAssertEqual(first, retry)
        guard case .write(let entry) = first else { return XCTFail("expected write") }
        XCTAssertEqual(entry.id, request.id)
        XCTAssertEqual(entry.kidID, "b")
    }

    func testFreeTierWatchTapIsRejectedNotSilentlyDropped() {
        let request = BrightDoorWatchLogRequest.feed(kidID: "a", kind: .bottle, at: base)
        XCTAssertEqual(WatchLogRequestHandler.decide(request: request, isPremiumActive: false, activeSleep: nil), .rejectedNotPremium)
    }

    func testWatchSleepStartWhileAlreadyAsleepIsRefused() {
        let running = NativeLogEntry.sleep(id: "s", kidID: "a", start: base)
        let start = BrightDoorWatchLogRequest.sleepStart(kidID: "a", at: base.addingTimeInterval(60))
        XCTAssertEqual(WatchLogRequestHandler.decide(request: start, isPremiumActive: true, activeSleep: running), .alreadyAsleep)
    }
}
