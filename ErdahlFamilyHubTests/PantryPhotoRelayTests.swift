import XCTest
@testable import ErdahlFamilyHub

final class PantryPhotoRelayTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "PantryPhotoRelayTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return .standard }
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testParsesSuccessWithOptionalFields() throws {
        let json = """
        {"items":[
            {"name":"Peanut butter","quantity":"2 jars","brand":"Jif","confidence":0.9},
            {"name":"Milk","confidence":0.4}
        ],"remainingToday":17}
        """
        let success = try PantryPhotoRelay.parseSuccess(Data(json.utf8))
        XCTAssertEqual(success.remainingToday, 17)
        XCTAssertEqual(success.items, [
            PantryPhotoRelayItem(name: "Peanut butter", quantity: "2 jars", brand: "Jif", confidence: 0.9),
            PantryPhotoRelayItem(name: "Milk", quantity: nil, brand: nil, confidence: 0.4)
        ])
    }

    func testParsesEmptyItemsAndMissingRemainingToday() throws {
        let success = try PantryPhotoRelay.parseSuccess(Data("{\"items\":[]}".utf8))
        XCTAssertTrue(success.items.isEmpty)
        XCTAssertNil(success.remainingToday)
    }

    func testDropsEmptyNamesAndClampsConfidence() throws {
        let json = """
        {"items":[
            {"name":"   ","confidence":0.5},
            {"name":"Eggs","confidence":1.5},
            {"name":"Bread","confidence":-0.4}
        ]}
        """
        let success = try PantryPhotoRelay.parseSuccess(Data(json.utf8))
        XCTAssertEqual(success.items, [
            PantryPhotoRelayItem(name: "Eggs", quantity: nil, brand: nil, confidence: 1),
            PantryPhotoRelayItem(name: "Bread", quantity: nil, brand: nil, confidence: 0)
        ])
    }

    func testParsesDailyLimitError() {
        let json = """
        {"error":{"code":"daily_limit","message":"You’ve used today’s 20 photo checks."}}
        """
        let error = PantryPhotoRelay.parseError(status: 429, data: Data(json.utf8))
        XCTAssertEqual(error, .dailyLimit("You’ve used today’s 20 photo checks."))
    }

    func testParsesBusyErrorForBothBusyCodes() {
        let busy = PantryPhotoRelay.parseError(
            status: 503,
            data: Data("{\"error\":{\"code\":\"busy\",\"message\":\"Give it a moment.\"}}".utf8)
        )
        XCTAssertEqual(busy, .busy("Give it a moment."))

        let cap = PantryPhotoRelay.parseError(
            status: 503,
            data: Data("{\"error\":{\"code\":\"daily_cap\",\"message\":\"Everyone is busy right now.\"}}".utf8)
        )
        XCTAssertEqual(cap, .busy("Everyone is busy right now."))
    }

    func testParsesTooLargeError() {
        let error = PantryPhotoRelay.parseError(
            status: 413,
            data: Data("{\"error\":{\"code\":\"too_large\",\"message\":\"That photo is too big.\"}}".utf8)
        )
        XCTAssertEqual(error, .tooLarge("That photo is too big."))
    }

    func testUnknownCodesMapToOther() {
        let error = PantryPhotoRelay.parseError(
            status: 400,
            data: Data("{\"error\":{\"code\":\"bad_image\",\"message\":\"Couldn’t read that photo.\"}}".utf8)
        )
        XCTAssertEqual(error, .other("Couldn’t read that photo."))
    }

    func testMalformedErrorBodyFallsBackToStatusCode() {
        let error = PantryPhotoRelay.parseError(status: 429, data: Data("not json".utf8))
        guard case .dailyLimit(let message) = error else {
            return XCTFail("expected dailyLimit fallback for status 429, got \(error)")
        }
        XCTAssertFalse(message.isEmpty)
    }

    func testMapsItemsToPhotoCandidates() {
        let success = PantryPhotoRelaySuccess(
            items: [PantryPhotoRelayItem(name: "Peanut butter", quantity: "2 jars", brand: "Jif", confidence: 0.9)],
            remainingToday: 17
        )
        let candidates = PantryPhotoRelay.candidates(from: success)
        XCTAssertEqual(candidates, [PhotoCandidate(name: "Peanut butter", source: .relay, confidence: 0.9)])
    }

    func testFallbackMessageUsesServerWordingWhenPresent() {
        let message = PantryPhotoRelay.fallbackMessage(
            for: PantryPhotoRelayError.dailyLimit("You’ve used today’s 20 photo checks.")
        )
        XCTAssertEqual(message, "You’ve used today’s 20 photo checks. Showing what the phone could find instead.")
    }

    func testFallbackMessageIsGenericWhenOffline() {
        XCTAssertEqual(
            PantryPhotoRelay.fallbackMessage(for: PantryPhotoRelayError.offline),
            "Couldn’t reach photo checking. Showing what the phone could find instead."
        )
    }

    func testFallbackMessageIsGenericForUnrelatedErrors() {
        struct OtherError: Error {}
        XCTAssertEqual(
            PantryPhotoRelay.fallbackMessage(for: OtherError()),
            "Couldn’t reach photo checking. Showing what the phone could find instead."
        )
    }

    func testInstallIDIsStableAndAnonymous() {
        let defaults = makeDefaults()
        let first = PantryPhotoRelayInstallID.current(defaults: defaults)
        let second = PantryPhotoRelayInstallID.current(defaults: defaults)
        XCTAssertEqual(first, second)
        XCTAssertTrue(first.count >= 16 && first.count <= 64)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-")
        XCTAssertTrue(first.unicodeScalars.allSatisfy(allowed.contains))
    }
}
