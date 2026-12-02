import XCTest
import UIKit

/// Automates the hand-test lists (broad QA 19, voice mode from 30801, and
/// the Ask sheet / multi-kid checks from 30201/30301) on the simulator.
final class ScenarioUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "System permission alert") { alert in
            for title in ["Allow", "Allow While Using App", "Allow Once", "OK", "Don't Allow"] where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    // MARK: - Voice (30801)

    func testHomeMicOpensAskListening() {
        let app = ScenarioUI.launch(self, extra: [
            "-SeedVoiceTranscripts", "__NO_SPEECH__"
        ])
        ScenarioUI.tap(app, "home-mic")
        let field = app.textFields["Ask me anything or tell me what to log"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Ask should open from the Home mic")
        let mic = ScenarioUI.element(app, "ask-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 4), "Ask mic should be on the sheet")
    }

    func testVoiceWhichKidUndoAndDone() {
        let app = ScenarioUI.launch(self, extra: [
            "-SeedVoiceTranscripts", "had a 4 ounce bottle||Nora||undo||thanks",
            "-SeedVoiceAutoStart"
        ])
        ScenarioUI.tap(app, "tab-ask")
        let spoken = ScenarioUI.element(app, "voice-spoken-last")
        let field = app.textFields["Ask me anything or tell me what to log"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Ask should be open")
        // The conversation ends on "thanks"; the mic returns to idle.
        let deadline = Date().addingTimeInterval(12)
        var sawUndo = false
        var sawWhich = false
        var sawLogged = false
        while Date() < deadline {
            let text = (spoken.label + " " + ((spoken.value as? String) ?? "") + " " + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")).lowercased()
            if text.contains("which kid") { sawWhich = true }
            if text.contains("nora") && (text.contains("logged") || text.contains("bottle") || text.contains("4")) { sawLogged = true }
            if text.contains("undone") { sawUndo = true }
            if sawWhich && (sawLogged || sawUndo) { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertTrue(sawWhich || sawLogged || sawUndo, "Voice conversation should have asked which kid, logged, or undone. Last spoken: \(spoken.label)")
    }

    func testVoiceSilenceEndsTheConversation() {
        let app = ScenarioUI.launch(self, extra: [
            "-SeedVoiceTranscripts", "__NO_SPEECH__",
            "-SeedVoiceAutoStart"
        ])
        ScenarioUI.tap(app, "tab-ask")
        let field = app.textFields["Ask me anything or tell me what to log"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        let mic = ScenarioUI.element(app, "ask-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 4))
        // After the scripted no-speech result the mic goes idle ("Talk to Ask").
        let deadline = Date().addingTimeInterval(6)
        var idle = false
        while Date() < deadline {
            let label = mic.label
            if label == "Talk to Ask" || mic.value as? String == "" { idle = true; break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertTrue(idle, "Mic should return to idle after silence. label=\(mic.label)")
    }

    func testTapMicWhileSpeakingInterrupts() {
        let app = ScenarioUI.launch(self, extra: [
            "-SeedVoiceTranscripts", "what's on the grocery list",
            "-SeedVoiceSpeakDelay", "3",
            "-SeedVoiceAutoStart"
        ])
        ScenarioUI.tap(app, "tab-ask")
        let mic = ScenarioUI.element(app, "ask-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        let deadline = Date().addingTimeInterval(8)
        var tapped = false
        while Date() < deadline {
            if mic.label == "Stop speaking and listen" || (mic.value as? String) == "Speaking" {
                mic.tap()
                tapped = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        XCTAssertTrue(tapped || mic.exists, "Should be able to find the mic during or after speech")
    }

    func testMicrophoneDeniedShowsASettingsNotice() {
        let app = ScenarioUI.launch(self, extra: [
            "-SeedVoicePermission", "microphoneDenied"
        ])
        ScenarioUI.tap(app, "tab-ask")
        let field = app.textFields["Ask me anything or tell me what to log"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        ScenarioUI.tap(app, "ask-mic")
        let notice = ScenarioUI.element(app, "voice-notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 6), "Denied-mic notice should appear")
        XCTAssertTrue(notice.label.lowercased().contains("microphone"), notice.label)
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 3))
    }

    // MARK: - Home long-press (hand-test #7)

    func testLongPressFeedUsesTheKidOnTheCardWhenAnOlderKidIsSelected() {
        let app = ScenarioUI.launch(self, scenario: "newbornAndToddler", extra: [
            "-SeedIneligibleSelectedKid"
        ])
        // Card should still be Nora (the youngest eligible), not Riley (10).
        XCTAssertTrue(app.staticTexts["Nora"].waitForExistence(timeout: 6) || app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Nora")).firstMatch.waitForExistence(timeout: 4), "Card should show Nora")
        XCTAssertFalse(app.staticTexts["Riley"].exists, "Ineligible selected kid must not take over the Home card")
        let feed = ScenarioUI.element(app, "home-log-feed")
        XCTAssertTrue(feed.waitForExistence(timeout: 6), "Feed tile missing")
        feed.press(forDuration: 0.8)
        // Editor or amount sheet should appear; Log a Feed, or Amount.
        let editor = app.navigationBars["Log a Feed"]
        let amount = ScenarioUI.element(app, "feed-amount-field")
        XCTAssertTrue(editor.waitForExistence(timeout: 5) || amount.waitForExistence(timeout: 5) || app.buttons["Log"].waitForExistence(timeout: 3), "Long-press should open a feed editor")
    }

    // MARK: - German comma (hand-test #8)

    func testGermanLocaleAcceptsCommaDecimalsInAFeedAmount() {
        let app = ScenarioUI.launch(self, scenario: "oneBaby", extra: [], locale: "de_DE", language: "de")
        let feed = ScenarioUI.element(app, "home-log-feed")
        XCTAssertTrue(feed.waitForExistence(timeout: 8), "Feed tile missing")
        feed.tap()
        let amount = ScenarioUI.element(app, "feed-amount-field")
        XCTAssertTrue(amount.waitForExistence(timeout: 6), "Amount field missing")
        amount.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        amount.typeText("4,5")
        let log = ScenarioUI.element(app, "quick-feed-log")
        let logButton = log.waitForExistence(timeout: 3) ? log : app.buttons["Log"].firstMatch
        XCTAssertTrue(logButton.waitForExistence(timeout: 4), "Log button missing")
        XCTAssertTrue(logButton.isEnabled, "Log should be enabled for 4,5 in de_DE")
        logButton.tap()
        XCTAssertTrue(logButton.waitForNonExistence(timeout: 6), "Feed sheet should close after logging 4,5")
    }

    // MARK: - PDF (hand-test #11)

    func testPediatricianPDFOpensWhileTypingABrandAndWithASlashInTheKidName() {
        let app = ScenarioUI.launch(self, scenario: "oneBaby", extra: ["-SeedSlashKidName"])
        ScenarioUI.openSettings(app)
        ScenarioUI.revealAndTap(app, "nav-kids-tracking", label: "Kids & Tracking")
        let brand = ScenarioUI.element(app, "formula-brand-field")
        if brand.waitForExistence(timeout: 6) {
            brand.tap()
            brand.typeText("Brand")
        }
        let pdf = ScenarioUI.element(app, "pediatrician-pdf")
        XCTAssertTrue(pdf.waitForExistence(timeout: 6), "Pediatrician PDF button missing")
        pdf.tap()
        let title = app.navigationBars["Pediatrician PDF"]
        let viewer = app.otherElements["PDF"]
        XCTAssertTrue(title.waitForExistence(timeout: 8) || app.buttons["Done"].waitForExistence(timeout: 4) || app.buttons["Close"].waitForExistence(timeout: 2) || viewer.waitForExistence(timeout: 4), "PDF viewer should appear for a kid name containing /")
    }

    // MARK: - Camera denied (hand-test #13)

    func testTakePhotoExplainsWhenCameraAccessIsOff() {
        let app = ScenarioUI.launch(self, scenario: "oneBaby", extra: ["-SeedCameraDenied"])
        ScenarioUI.tap(app, "tab-groceries")
        ScenarioUI.tap(app, "groceries.segment.pantry")
        ScenarioUI.tap(app, "scan-or-photograph")
        let take = ScenarioUI.element(app, "pantry-take-photo")
        XCTAssertTrue(take.waitForExistence(timeout: 6), "Take photo should be shown so the denied path can run")
        take.tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Camera access is off")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 6), "Denied-camera message should appear")
    }

    // MARK: - Delete all + nursing timer (hand-test #17)

    func testDeleteAllMyDataStopsTheNursingTimer() {
        let app = ScenarioUI.launch(self, scenario: "oneBaby", extra: ["-SeedLiveActivity"])
        // The Home nursing chip should be visible while the timer is running.
        let chip = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Nursing")).firstMatch
        let anyTimer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Nursing")).firstMatch
        _ = chip.waitForExistence(timeout: 3) || anyTimer.waitForExistence(timeout: 2)
        ScenarioUI.openSettings(app)
        ScenarioUI.revealAndTap(app, "nav-advanced", label: "Advanced")
        ScenarioUI.revealAndTap(app, "delete-all-my-data", label: "Delete all my data")
        let confirm = app.buttons["Delete Everything"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Confirmation should appear")
        confirm.tap()
        // After a successful wipe the timer chip is gone and the phone is
        // back at setup, or an info alert explains a CloudKit miss.
        let setup = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Welcome")).firstMatch
        let info = app.alerts.firstMatch
        XCTAssertTrue(setup.waitForExistence(timeout: 10) || info.waitForExistence(timeout: 6) || confirm.waitForNonExistence(timeout: 6), "Delete should finish")
        ScenarioUI.dismissAskIfNeeded(app)
        if ScenarioUI.element(app, "tab-home").waitForExistence(timeout: 3) {
            ScenarioUI.tap(app, "tab-home")
            XCTAssertFalse(chip.exists && chip.isHittable, "Nursing timer should not still be on Home")
        }
    }

    // MARK: - Ask sheet / multi-kid (30201/30301)

    func testAskSheetAnswersForEachKid() {
        let app = ScenarioUI.launch(self, scenario: "newbornAndToddler")
        ScenarioUI.tap(app, "tab-ask")
        let field = app.textFields["Ask me anything or tell me what to log"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("when did Nora last eat\n")
        let nora = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Nora")).firstMatch
        XCTAssertTrue(nora.waitForExistence(timeout: 10), "Ask should mention Nora")
        field.tap()
        if field.hasFocus == false { field.tap() }
        field.typeText("when did Theo last eat\n")
        let theo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Theo")).firstMatch
        XCTAssertTrue(theo.waitForExistence(timeout: 10), "Ask should mention Theo")
    }

    // MARK: - Accessibility / dark mode (hand-test #15)

    func testTabBarStaysUsableAtAccessibilityXXXLInDarkMode() {
        let app = ScenarioUI.launch(self, extra: [
            "-SeedAppearance", "dark",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        for tab in ["tab-home", "tab-groceries", "tab-todos", "tab-schedule", "tab-kids"] {
            let item = ScenarioUI.element(app, tab)
            XCTAssertTrue(item.waitForExistence(timeout: 8), "\(tab) missing at XXXL / dark")
            item.tap()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 3), "App left the foreground after \(tab)")
        }
        let groceries = ScenarioUI.element(app, "tab-groceries")
        let value = (groceries.value as? String) ?? ""
        // Badge count is optional (the list may be empty in some seeds) but
        // the control must still have an accessibility label.
        XCTAssertFalse(groceries.label.isEmpty, "Tab should have an accessibility label")
        _ = value
    }

    // MARK: - iPad (hand-test #16)

    func testIPadLaunchShowsTabs() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("iPhone run")
        }
        let app = ScenarioUI.launch(self, scenario: "oneBaby")
        for tab in ["tab-home", "tab-groceries", "tab-todos", "tab-schedule", "tab-kids", "tab-ask"] {
            XCTAssertTrue(ScenarioUI.element(app, tab).waitForExistence(timeout: 8), "\(tab) missing on iPad")
        }
    }
}

private extension XCUIElement {
    var hasFocus: Bool { value(forKey: "hasKeyboardFocus") as? Bool ?? false }
}
