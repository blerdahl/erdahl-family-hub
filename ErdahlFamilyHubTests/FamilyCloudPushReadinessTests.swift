import XCTest
@testable import ErdahlFamilyHub

/// Exercises `FamilyCloudPushReadiness.shouldPollForeground`, the pure
/// decision behind `RootTabView`'s 60-second foreground sync poll — see
/// that type's doc comment for why polling has to keep running until push
/// is actually confirmed working, not merely enabled at compile time.
final class FamilyCloudPushReadinessTests: XCTestCase {
    func testPollsWhenPushFlagIsOff() {
        XCTAssertTrue(FamilyCloudPushReadiness.shouldPollForeground(
            pushFlagEnabled: false, registrationSucceeded: false, subscriptionReady: false
        ))
        XCTAssertTrue(FamilyCloudPushReadiness.shouldPollForeground(
            pushFlagEnabled: false, registrationSucceeded: true, subscriptionReady: true
        ))
    }

    func testPollsWhenFlagOnButRegistrationNotReady() {
        XCTAssertTrue(FamilyCloudPushReadiness.shouldPollForeground(
            pushFlagEnabled: true, registrationSucceeded: false, subscriptionReady: true
        ))
    }

    func testPollsWhenFlagOnButSubscriptionNotReady() {
        XCTAssertTrue(FamilyCloudPushReadiness.shouldPollForeground(
            pushFlagEnabled: true, registrationSucceeded: true, subscriptionReady: false
        ))
    }

    func testDoesNotPollOnceEverythingIsReady() {
        XCTAssertFalse(FamilyCloudPushReadiness.shouldPollForeground(
            pushFlagEnabled: true, registrationSucceeded: true, subscriptionReady: true
        ))
    }
}
