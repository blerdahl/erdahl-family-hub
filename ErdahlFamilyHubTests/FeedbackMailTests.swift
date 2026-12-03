import XCTest
@testable import ErdahlFamilyHub

final class FeedbackMailTests: XCTestCase {
    private let version = "1.4"
    private let build = "31401"
    private let device = "iPhone17,1"
    private let system = "26.1"

    func testFooterIncludesVersionBuildDeviceAndSystem() {
        let footer = FeedbackMail.footer(
            version: version,
            build: build,
            deviceModel: device,
            systemVersion: system
        )
        XCTAssertTrue(footer.contains("App version: 1.4"), footer)
        XCTAssertTrue(footer.contains("Build: 31401"), footer)
        XCTAssertTrue(footer.contains("Device: iPhone17,1"), footer)
        XCTAssertTrue(footer.contains("iOS: 26.1"), footer)
        XCTAssertTrue(footer.contains("———"), footer)
    }

    func testMessageBodyPutsTheFooterBelowBlankLines() {
        let body = FeedbackMail.messageBody(
            version: version,
            build: build,
            deviceModel: device,
            systemVersion: system
        )
        XCTAssertTrue(body.hasPrefix("\n\n"), body)
        XCTAssertTrue(body.contains(FeedbackMail.footer(
            version: version,
            build: build,
            deviceModel: device,
            systemVersion: system
        )))
    }

    func testFooterHasNoPersonalOrFamilyData() {
        let footer = FeedbackMail.footer(
            version: version,
            build: build,
            deviceModel: device,
            systemVersion: system
        )
        for name in ["Erdahl", "Jack", "Jordyn", "Ben"] {
            XCTAssertFalse(footer.contains(name), "footer should not contain \(name)")
        }
        // The hardware model, not a personalized "X's iPhone" name.
        XCTAssertFalse(footer.lowercased().contains("iphone name"))
        XCTAssertFalse(footer.contains("'s "))
    }

    func testSubjectAndSupportEmailMatchTheSite() {
        XCTAssertEqual(FeedbackMail.subject, "BrightDoor feedback")
        XCTAssertEqual(FeedbackMail.supportEmail, "brightdoorapp@gmail.com")
        XCTAssertEqual(FeedbackMail.supportEmail, LegalLinks.supportEmail)
    }

    func testMailtoURLEncodesSubjectBodyAndRecipient() {
        let url = FeedbackMail.mailtoURL(
            version: version,
            build: build,
            deviceModel: device,
            systemVersion: system
        )
        XCTAssertNotNil(url)
        let string = url?.absoluteString ?? ""
        XCTAssertTrue(string.hasPrefix("mailto:brightdoorapp@gmail.com"), string)
        XCTAssertTrue(string.contains("subject=BrightDoor%20feedback"), string)
        XCTAssertTrue(string.contains("body="), string)
        XCTAssertTrue(string.contains("31401"), string)
        XCTAssertTrue(string.contains("iPhone17,1"), string)
    }

    func testCurrentDeviceModelAndSystemVersionAreNonPersonalIdentifiers() {
        let model = FeedbackMail.currentDeviceModel()
        XCTAssertFalse(model.isEmpty)
        XCTAssertFalse(model.contains("'s "))
        let system = FeedbackMail.currentSystemVersion()
        XCTAssertNotNil(system.range(of: #"^\d+\.\d+(\.\d+)?$"#, options: .regularExpression), system)
    }
}
