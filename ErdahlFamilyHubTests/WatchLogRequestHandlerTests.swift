import XCTest
@testable import ErdahlFamilyHub

final class WatchLogRequestHandlerTests: XCTestCase {
    private let kidID = "kid-1"
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testNotPremiumRejectsEveryActionKind() {
        let requests: [BrightDoorWatchLogRequest] = [
            .feed(kidID: kidID, kind: .bottle, at: now),
            .diaper(kidID: kidID, kind: .wet, at: now),
            .sleepStart(kidID: kidID, at: now),
            .sleepStop(kidID: kidID, at: now)
        ]
        for request in requests {
            let outcome = WatchLogRequestHandler.decide(request: request, isPremiumActive: false, activeSleep: nil)
            XCTAssertEqual(outcome, .rejectedNotPremium)
        }
    }

    func testBottleFeedWritesAPlainBottleEntryWithNoAmount() {
        let request = BrightDoorWatchLogRequest.feed(kidID: kidID, kind: .bottle, at: now)
        let outcome = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil)
        guard case .write(let entry) = outcome else { return XCTFail("expected .write") }
        XCTAssertEqual(entry.kind, .feed)
        XCTAssertEqual(entry.feed?.feedKind, .bottle)
        XCTAssertNil(entry.feed?.bottleAmount)
    }

    func testBreastLeftAndRightSetTheMatchingSideOnly() {
        let left = BrightDoorWatchLogRequest.feed(kidID: kidID, kind: .breastLeft, at: now)
        guard case .write(let leftEntry) = WatchLogRequestHandler.decide(request: left, isPremiumActive: true, activeSleep: nil) else {
            return XCTFail("expected .write")
        }
        XCTAssertEqual(leftEntry.feed?.feedKind, .breast)
        XCTAssertEqual(leftEntry.feed?.leftSeconds, WatchLogRequestHandler.quickNursingSeconds)
        XCTAssertNil(leftEntry.feed?.rightSeconds)

        let right = BrightDoorWatchLogRequest.feed(kidID: kidID, kind: .breastRight, at: now)
        guard case .write(let rightEntry) = WatchLogRequestHandler.decide(request: right, isPremiumActive: true, activeSleep: nil) else {
            return XCTFail("expected .write")
        }
        XCTAssertEqual(rightEntry.feed?.feedKind, .breast)
        XCTAssertEqual(rightEntry.feed?.rightSeconds, WatchLogRequestHandler.quickNursingSeconds)
        XCTAssertNil(rightEntry.feed?.leftSeconds)
    }

    func testDiaperKindsMapToTheNativeKinds() {
        let cases: [(BrightDoorWatchDiaperKind, JackDiaperKind)] = [(.wet, .pee), (.dirty, .poo), (.both, .both)]
        for (watchKind, expected) in cases {
            let request = BrightDoorWatchLogRequest.diaper(kidID: kidID, kind: watchKind, at: now)
            guard case .write(let entry) = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil) else {
                return XCTFail("expected .write")
            }
            XCTAssertEqual(entry.diaper?.kind, expected)
        }
    }

    func testSleepStartWritesANewSleepWhenNoneIsActive() {
        let request = BrightDoorWatchLogRequest.sleepStart(kidID: kidID, at: now)
        let outcome = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil)
        guard case .write(let entry) = outcome else { return XCTFail("expected .write") }
        XCTAssertEqual(entry.kind, .sleep)
        XCTAssertNil(entry.sleep?.end)
    }

    func testSleepStartIsANoOpWhenAlreadyAsleep() {
        let active = NativeLogEntry.sleep(kidID: kidID, start: now.addingTimeInterval(-600))
        let request = BrightDoorWatchLogRequest.sleepStart(kidID: kidID, at: now)
        let outcome = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: active)
        XCTAssertEqual(outcome, .alreadyAsleep)
    }

    func testSleepStopEndsTheActiveSleepAtTheRequestTime() {
        let active = NativeLogEntry.sleep(kidID: kidID, start: now.addingTimeInterval(-600))
        let request = BrightDoorWatchLogRequest.sleepStop(kidID: kidID, at: now)
        let outcome = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: active)
        guard case .stopSleep(let entry) = outcome else { return XCTFail("expected .stopSleep") }
        XCTAssertEqual(entry.id, active.id)
        XCTAssertEqual(entry.sleep?.end, now)
    }

    func testSleepStopIsANoOpWhenNotAsleep() {
        let request = BrightDoorWatchLogRequest.sleepStop(kidID: kidID, at: now)
        let outcome = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil)
        XCTAssertEqual(outcome, .notAsleep)
    }
}
