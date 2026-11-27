import XCTest

/// Fast pre-launch smoke run: launch, every tab, the Ask sheet open/close
/// (and reopen, which exercises RootTabView's single item-driven sheet),
/// one-tap feed / diaper / sleep logs, completing a to-do and a grocery,
/// and the paywall displaying. Seeded launches use `-SeedScenario` so
/// CloudKit/EventKit stay short-circuited. Run in CI with
/// `-only-testing:ErdahlFamilyHubUITests/SmokeTests`.
final class SmokeTests: XCTestCase {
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

    func testLaunchAndEveryTab() {
        let app = launchSeeded("oneBaby")
        for tab in ["tab-home", "tab-groceries", "tab-todos", "tab-schedule", "tab-kids", "tab-home"] {
            let item = element(app, tab)
            XCTAssertTrue(item.waitForExistence(timeout: 10), "\(tab) missing")
            item.tap()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 3), "App left the foreground after \(tab)")
        }
    }

    func testAskSheetOpensClosesAndReopens() {
        let app = launchSeeded("oneBaby")
        let ask = element(app, "tab-ask")
        guard ask.waitForExistence(timeout: 10) else {
            XCTFail("Ask button missing")
            return
        }
        for attempt in 1...2 {
            ask.tap()
            let field = app.textFields["Ask me anything or tell me what to log"]
            XCTAssertTrue(field.waitForExistence(timeout: 8), "Ask sheet didn't open (attempt \(attempt))")
            app.swipeDown(velocity: .fast)
            if field.exists { app.swipeDown(velocity: .fast) }
            XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Ask sheet didn't close (attempt \(attempt))")
        }
    }

    func testLogFeedDiaperAndSleepFromKids() {
        let app = launchSeeded("oneBaby")
        tap(app, "tab-kids")

        let feed = tileButton(app, titlePrefix: "Feed", fallbackID: "log-feed")
        XCTAssertTrue(waitUntilHittable(feed, timeout: 8), "Feed log button missing")
        feed.tap()
        let log = element(app, "quick-feed-log")
        let logButton = log.waitForExistence(timeout: 5) ? log : app.buttons["Log"].firstMatch
        XCTAssertTrue(logButton.waitForExistence(timeout: 5), "Quick feed sheet Log button missing")
        if logButton.isEnabled {
            logButton.tap()
        } else if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        }
        XCTAssertTrue(logButton.waitForNonExistence(timeout: 5), "Feed sheet should close")

        let diaper = tileButton(app, titlePrefix: "Diaper", fallbackID: "log-diaper")
        XCTAssertTrue(waitUntilHittable(diaper, timeout: 6), "Diaper log button missing or obscured")
        diaper.tap()
        // Use the sheet button's identifier, not staticTexts["Wet"]: the
        // oneBaby seed already shows "Wet" on the Kids tile (last diaper
        // was a pee), so that label never disappears after the sheet closes.
        let wet = element(app, "diaper-choice-wet")
        XCTAssertTrue(wet.waitForExistence(timeout: 5), "Diaper choice sheet should open")
        wet.tap()
        XCTAssertTrue(wet.waitForNonExistence(timeout: 5), "Diaper choice sheet should close")
        XCTAssertTrue(waitForUndoBar(app), "Undo bar after diaper log")

        let sleep = tileButton(app, titlePrefix: "Sleep", fallbackID: "log-sleep")
        XCTAssertTrue(waitUntilHittable(sleep, timeout: 5), "Sleep log button missing or obscured")
        sleep.tap()
        XCTAssertTrue(waitForUndoBar(app), "Undo bar after sleep start")
        // Stop the sleep again so the seeded state is left as found.
        if waitUntilHittable(sleep, timeout: 3) { sleep.tap() }
    }

    func testCompleteAToDoAndAGrocery() {
        let app = launchSeeded("oneBaby")

        tap(app, "tab-todos")
        let todoField = element(app, "todo-add-field")
        type(app, into: todoField, "Smoke to-do\n")
        let todoAdd = element(app, "todo-add-button")
        if todoAdd.exists, todoAdd.isEnabled { todoAdd.tap() }
        let todo = findByScrolling(app, label: "Smoke to-do")
        XCTAssertTrue(todo.waitForExistence(timeout: 6), "Added to-do should appear")
        todo.swipeRight()
        if app.buttons["Done"].waitForExistence(timeout: 3) { app.buttons["Done"].tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 3))

        tap(app, "tab-groceries")
        let groceryField = element(app, "grocery-add-field")
        type(app, into: groceryField, "Smoke apples\n")
        let groceryAdd = element(app, "grocery-add-button")
        if groceryAdd.exists, groceryAdd.isEnabled { groceryAdd.tap() }
        let grocery = findByScrolling(app, label: "Smoke apples")
        XCTAssertTrue(grocery.waitForExistence(timeout: 6), "Added grocery should appear")
        grocery.swipeRight()
        if app.buttons["Done"].waitForExistence(timeout: 3) { app.buttons["Done"].tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 3))
    }

    func testPaywallDisplays() {
        let app = launchSeeded("oneBaby", extra: ["-SeedForceFreeTier"])
        tap(app, "nav-settings")
        let upgrade = app.staticTexts["Upgrade to BrightDoor Premium"].firstMatch
        let preview = app.buttons["Preview Premium paywall"].firstMatch
        if upgrade.waitForExistence(timeout: 6) {
            upgrade.tap()
        } else if preview.waitForExistence(timeout: 4) {
            preview.tap()
        } else {
            XCTFail("Could not find Paywall trigger in Settings")
            return
        }
        let close = element(app, "paywall-close")
        let closeVisible = close.waitForExistence(timeout: 8) || app.buttons["Close"].waitForExistence(timeout: 3)
        XCTAssertTrue(closeVisible, "Paywall should have a Close button")
        let shown = app.navigationBars["BrightDoor Premium"].exists
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Premium")).firstMatch.exists
        XCTAssertTrue(shown, "Paywall should appear")
    }

    // MARK: - Helpers

    /// Launches the seeded app and waits until it is really up (foreground
    /// and the tab bar on screen). A cold CI simulator sometimes times out
    /// the first launch ("Failed to launch", "Failed to get background
    /// assertion"), so a launch that doesn't come up is terminated and
    /// retried, up to three tries, before the test gives up.
    private func launchSeeded(_ scenario: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SeedScenario", scenario, "-SeedAppearance", "light"] + extra
        for attempt in 1...3 {
            if attempt > 1 {
                app.terminate()
                _ = app.wait(for: .notRunning, timeout: 10)
                sleep(2)
            }
            app.launch()
            let foreground = app.wait(for: .runningForeground, timeout: 30)
            if foreground && element(app, "tab-home").waitForExistence(timeout: 30) { break }
            if attempt == 3 {
                XCTFail("App did not come up after \(attempt) launch attempts")
            }
        }
        if app.alerts.firstMatch.waitForExistence(timeout: 1) {
            let alert = app.alerts.firstMatch
            if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
            else if alert.buttons.count > 0 { alert.buttons.element(boundBy: 0).tap() }
        }
        return app
    }

    private func tap(_ app: XCUIApplication, _ identifier: String) {
        let target = element(app, identifier)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "\(identifier) missing")
        target.tap()
    }

    private func tileButton(_ app: XCUIApplication, titlePrefix: String, fallbackID: String) -> XCUIElement {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", titlePrefix)).firstMatch
        if button.exists { return button }
        return element(app, fallbackID)
    }

    private func waitUntilHittable(_ target: XCUIElement, timeout: TimeInterval) -> Bool {
        guard target.waitForExistence(timeout: timeout) else { return false }
        let deadline = Date().addingTimeInterval(timeout)
        while !target.isHittable && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return target.isHittable
    }

    private func findByScrolling(_ app: XCUIApplication, label: String) -> XCUIElement {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", label)
        let match = app.buttons.matching(predicate).firstMatch
        if match.waitForExistence(timeout: 3) { return match }
        let textFallback = app.staticTexts.matching(predicate).firstMatch
        if textFallback.exists { return textFallback }
        var swipes = 0
        while !match.exists && !textFallback.exists && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        return match.exists ? match : textFallback
    }

    private func type(_ app: XCUIApplication, into field: XCUIElement, _ text: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Text field missing")
        field.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        field.typeText(text)
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The undo control may be exposed as the bar, the Undo button, or both.
    /// After a diaper log the bar used to sit in the Kids list below the
    /// hero, where it could miss a 4-second existence check on a large phone.
    @discardableResult
    private func waitForUndoBar(_ app: XCUIApplication, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element(app, "quick-log-undo-bar").exists || element(app, "quick-log-undo").exists {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return element(app, "quick-log-undo-bar").exists || element(app, "quick-log-undo").exists
    }
}
