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

        let feed = element(app, "log-feed")
        if feed.waitForExistence(timeout: 8) {
            feed.tap()
            let log = element(app, "quick-feed-log")
            if log.waitForExistence(timeout: 4), log.isEnabled {
                log.tap()
                XCTAssertTrue(log.waitForNonExistence(timeout: 5), "Feed sheet should close")
            } else if app.buttons["Log"].waitForExistence(timeout: 3) {
                app.buttons["Log"].tap()
                _ = app.buttons["Log"].waitForNonExistence(timeout: 5)
            } else if app.buttons["Save"].waitForExistence(timeout: 2) {
                app.buttons["Save"].tap()
                _ = app.buttons["Save"].waitForNonExistence(timeout: 5)
            }
        }

        let diaper = element(app, "log-diaper")
        XCTAssertTrue(waitUntilHittable(diaper, timeout: 6), "Diaper log button missing or obscured")
        diaper.tap()
        let wet = app.staticTexts["Wet"].firstMatch
        XCTAssertTrue(wet.waitForExistence(timeout: 5), "Diaper choice sheet should open")
        wet.tap()
        XCTAssertTrue(wet.waitForNonExistence(timeout: 5), "Diaper choice sheet should close")
        XCTAssertTrue(element(app, "quick-log-undo").waitForExistence(timeout: 4), "Undo bar after diaper log")

        let sleep = element(app, "log-sleep")
        XCTAssertTrue(waitUntilHittable(sleep, timeout: 5), "Sleep log button missing or obscured")
        sleep.tap()
        XCTAssertTrue(element(app, "quick-log-undo").waitForExistence(timeout: 4), "Undo bar after sleep start")
        // Stop the sleep again so the seeded state is left as found.
        if waitUntilHittable(sleep, timeout: 3) { sleep.tap() }
    }

    func testCompleteAToDoAndAGrocery() {
        let app = launchSeeded("oneBaby")

        tap(app, "tab-todos")
        let todoField = element(app, "todo-add-field")
        type(app, into: todoField, "Smoke to-do")
        let todoAdd = element(app, "todo-add-button")
        if todoAdd.waitForExistence(timeout: 3) { todoAdd.tap() } else { todoField.typeText("\n") }
        let todo = findByScrolling(app, label: "Smoke to-do")
        XCTAssertTrue(todo.waitForExistence(timeout: 6), "Added to-do should appear")
        todo.swipeRight()
        if app.buttons["Done"].waitForExistence(timeout: 3) { app.buttons["Done"].tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 3))

        tap(app, "tab-groceries")
        let groceryField = element(app, "grocery-add-field")
        type(app, into: groceryField, "Smoke apples")
        let groceryAdd = element(app, "grocery-add-button")
        XCTAssertTrue(groceryAdd.waitForExistence(timeout: 3), "Grocery add button missing")
        groceryAdd.tap()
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

    private func launchSeeded(_ scenario: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SeedScenario", scenario, "-SeedAppearance", "light"] + extra
        app.launch()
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

    private func waitUntilHittable(_ target: XCUIElement, timeout: TimeInterval) -> Bool {
        guard target.waitForExistence(timeout: timeout) else { return false }
        let deadline = Date().addingTimeInterval(timeout)
        while !target.isHittable && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return target.isHittable
    }

    private func findByScrolling(_ app: XCUIApplication, label: String) -> XCUIElement {
        let match = app.staticTexts[label].firstMatch
        if match.waitForExistence(timeout: 3) { return match }
        var swipes = 0
        while !match.exists && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        return match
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
}
