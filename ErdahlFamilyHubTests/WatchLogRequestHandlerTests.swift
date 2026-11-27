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

    func testTimedBreastFeedWithOnlyLeftSecondsSetsLeftOnly() {
        let request = BrightDoorWatchLogRequest.breastFeed(kidID: kidID, leftSeconds: 182, rightSeconds: nil, at: now)
        guard case .write(let entry) = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil) else {
            return XCTFail("expected .write")
        }
        XCTAssertEqual(entry.feed?.feedKind, .breast)
        XCTAssertEqual(entry.feed?.leftSeconds, 182)
        XCTAssertNil(entry.feed?.rightSeconds)
        XCTAssertEqual(entry.start, now)
    }

    func testTimedBreastFeedWithOnlyRightSecondsSetsRightOnly() {
        let request = BrightDoorWatchLogRequest.breastFeed(kidID: kidID, leftSeconds: nil, rightSeconds: 95, at: now)
        guard case .write(let entry) = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil) else {
            return XCTFail("expected .write")
        }
        XCTAssertEqual(entry.feed?.feedKind, .breast)
        XCTAssertEqual(entry.feed?.rightSeconds, 95)
        XCTAssertNil(entry.feed?.leftSeconds)
    }

    func testTimedBreastFeedWithBothSidesSetsBothSeconds() {
        let request = BrightDoorWatchLogRequest.breastFeed(kidID: kidID, leftSeconds: 120, rightSeconds: 240, at: now)
        guard case .write(let entry) = WatchLogRequestHandler.decide(request: request, isPremiumActive: true, activeSleep: nil) else {
            return XCTFail("expected .write")
        }
        XCTAssertEqual(entry.feed?.feedKind, .breast)
        XCTAssertEqual(entry.feed?.leftSeconds, 120)
        XCTAssertEqual(entry.feed?.rightSeconds, 240)
        XCTAssertEqual(entry.start, now)
    }

    func testLegacyBreastLeftAndRightWithNoDurationsWriteNilSecondsNeverTheOldQuickDefault() {
        let left = BrightDoorWatchLogRequest.feed(kidID: kidID, kind: .breastLeft, at: now)
        guard case .write(let leftEntry) = WatchLogRequestHandler.decide(request: left, isPremiumActive: true, activeSleep: nil) else {
            return XCTFail("expected .write")
        }
        XCTAssertEqual(leftEntry.feed?.feedKind, .breast)
        XCTAssertNil(leftEntry.feed?.leftSeconds)
        XCTAssertNil(leftEntry.feed?.rightSeconds)

        let right = BrightDoorWatchLogRequest.feed(kidID: kidID, kind: .breastRight, at: now)
        guard case .write(let rightEntry) = WatchLogRequestHandler.decide(request: right, isPremiumActive: true, activeSleep: nil) else {
            return XCTFail("expected .write")
        }
        XCTAssertEqual(rightEntry.feed?.feedKind, .breast)
        XCTAssertNil(rightEntry.feed?.leftSeconds)
        XCTAssertNil(rightEntry.feed?.rightSeconds)
    }

    func testOldEncodedPayloadWithoutDurationKeysStillDecodes() {
        let json = """
        {"id":"abc","kidID":"\(kidID)","action":"feed","feedKind":"breastLeft","at":"2023-11-14T22:13:20Z"}
        """
        let decoded = try? BrightDoorWatchCoding.decoder.decode(BrightDoorWatchLogRequest.self, from: Data(json.utf8))
        XCTAssertNotNil(decoded)
        XCTAssertNil(decoded?.leftSeconds)
        XCTAssertNil(decoded?.rightSeconds)
    }

    func testTimedBreastFeedIsStillRejectedWhenNotPremium() {
        let request = BrightDoorWatchLogRequest.breastFeed(kidID: kidID, leftSeconds: 60, rightSeconds: nil, at: now)
        let outcome = WatchLogRequestHandler.decide(request: request, isPremiumActive: false, activeSleep: nil)
        XCTAssertEqual(outcome, .rejectedNotPremium)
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

final class BrightDoorWatchLogReplyTests: XCTestCase {
    func testEmptyReplyIsARejection() {
        XCTAssertEqual(BrightDoorWatchLogReply.rejectionMessage(from: [:]), BrightDoorWatchLogReply.fallbackMessage)
    }

    func testSuccessfulReplyIsSilent() {
        let reply = BrightDoorWatchLogResponse(requestID: "1", success: true, message: "").encodedContext() ?? [:]
        XCTAssertNil(BrightDoorWatchLogReply.rejectionMessage(from: reply))
    }

    func testFailedReplyUsesThePhoneMessage() {
        let reply = BrightDoorWatchLogResponse(requestID: "1", success: false, message: "Already asleep.").encodedContext() ?? [:]
        XCTAssertEqual(BrightDoorWatchLogReply.rejectionMessage(from: reply), "Already asleep.")
    }

    func testFailedReplyWithBlankMessageUsesFallback() {
        let reply = BrightDoorWatchLogResponse(requestID: "1", success: false, message: "  ").encodedContext() ?? [:]
        XCTAssertEqual(BrightDoorWatchLogReply.rejectionMessage(from: reply), BrightDoorWatchLogReply.fallbackMessage)
    }
}
