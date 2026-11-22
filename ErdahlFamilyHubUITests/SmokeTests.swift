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
            } else if app.buttons["Log"].waitForExistence(timeout: 3) {
                app.buttons["Log"].tap()
            } else if app.buttons["Save"].waitForExistence(timeout: 2) {
                app.buttons["Save"].tap()
            }
            _ = app.buttons["Log"].waitForNonExistence(timeout: 3)
        }

        let diaper = element(app, "log-diaper")
        XCTAssertTrue(diaper.waitForExistence(timeout: 8), "Diaper log button missing")
        diaper.tap()
        let wet = element(app, "diaper-choice-wet")
        XCTAssertTrue(wet.waitForExistence(timeout: 5), "Diaper choice sheet should open")
        wet.tap()
        XCTAssertTrue(element(app, "quick-log-undo").waitForExistence(timeout: 4), "Undo bar after diaper log")

        let sleep = element(app, "log-sleep")
        XCTAssertTrue(sleep.waitForExistence(timeout: 5), "Sleep log button missing")
        sleep.tap()
        XCTAssertTrue(element(app, "quick-log-undo").waitForExistence(timeout: 4), "Undo bar after sleep start")
        // Stop the sleep again so the seeded state is left as found.
        if sleep.waitForExistence(timeout: 3) { sleep.tap() }
    }

    func testCompleteAToDoAndAGrocery() {
        let app = launchSeeded("oneBaby")

        tap(app, "tab-todos")
        let todoField = element(app, "todo-add-field")
        type(app, into: todoField, "Smoke to-do")
        let todoAdd = element(app, "todo-add-button")
        if todoAdd.waitForExistence(timeout: 3) { todoAdd.tap() } else { todoField.typeText("\n") }
        let todo = app.staticTexts["Smoke to-do"].firstMatch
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
        var grocery = app.staticTexts["Smoke apples"].firstMatch
        var swipes = 0
        while !grocery.exists && swipes < 8 {
            app.swipeUp()
            swipes += 1
            grocery = app.staticTexts["Smoke apples"].firstMatch
        }
        XCTAssertTrue(grocery.waitForExistence(timeout: 6), "Added grocery should appear")
        grocery.swipeRight()
        if app.buttons["Done"].waitForExistence(timeout: 3) { app.buttons["Done"].tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 3))
    }

    func testPaywallDisplays() {
        let app = launchSeeded("oneBaby", extra: ["-SeedOpenScreen", "paywall"])
        let shown = app.buttons["Subscribe"].waitForExistence(timeout: 10)
            || app.staticTexts["BrightDoor Premium"].waitForExistence(timeout: 3)
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Premium")).firstMatch.waitForExistence(timeout: 3)
        XCTAssertTrue(shown, "Paywall should appear")
        XCTAssertTrue(element(app, "paywall-close").waitForExistence(timeout: 4), "Paywall should have a Close button")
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
