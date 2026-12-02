import XCTest

/// Shared launch and query helpers for the scenario UI suite. Seeded
/// launches always pass `-SeedScenario` so CloudKit/EventKit stay
/// short-circuited, matching `SmokeTests`.
enum ScenarioUI {
    static func launch(
        _ test: XCTestCase,
        scenario: String = "newbornAndToddler",
        extra: [String] = [],
        locale: String? = nil,
        language: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-SeedScenario", scenario, "-ApplePersistenceIgnoreState", "YES"] + extra
        if let language {
            args += ["-AppleLanguages", "(\(language))"]
        }
        if let locale {
            args += ["-AppleLocale", locale]
        }
        app.launchArguments = args
        for attempt in 1...3 {
            if attempt > 1 {
                app.terminate()
                _ = app.wait(for: .notRunning, timeout: 10)
                sleep(2)
            }
            app.launch()
            if app.wait(for: .runningForeground, timeout: 30),
               element(app, "tab-home").waitForExistence(timeout: 30) {
                break
            }
            if attempt == 3 {
                test.continueAfterFailure = true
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

    static func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    static func tap(_ app: XCUIApplication, _ identifier: String, timeout: TimeInterval = 10) {
        let target = element(app, identifier)
        XCTAssertTrue(target.waitForExistence(timeout: timeout), "\(identifier) missing")
        if target.isHittable { target.tap() } else { target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    /// Opens Settings and waits until the first row is on screen.
    static func openSettings(_ app: XCUIApplication) {
        tap(app, "nav-settings")
        let family = element(app, "nav-family")
        let bar = app.navigationBars["Settings"]
        XCTAssertTrue(family.waitForExistence(timeout: 8) || bar.waitForExistence(timeout: 4), "Settings did not open")
    }

    /// Scrolls the front screen until `identifier` (or a button titled
    /// `label`) is hittable, then taps it. Settings rows toward the bottom
    /// of the list are off-screen on a small iPhone.
    static func revealAndTap(_ app: XCUIApplication, _ identifier: String, label: String? = nil, timeout: TimeInterval = 10) {
        let target = element(app, identifier)
        if target.waitForExistence(timeout: 1.5), target.isHittable {
            target.tap()
            return
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if target.exists, target.isHittable { break }
            app.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        if target.exists {
            if target.isHittable { target.tap() } else { target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            return
        }
        if let label {
            let button = app.buttons[label].firstMatch
            if button.waitForExistence(timeout: 2) {
                if button.isHittable { button.tap() } else { button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
                return
            }
        }
        XCTFail("\(identifier) missing")
    }

    @discardableResult
    static func waitFor(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        element.waitForExistence(timeout: timeout)
    }

    static func dismissAskIfNeeded(_ app: XCUIApplication) {
        let field = app.textFields["Ask me anything or tell me what to log"]
        guard field.exists else { return }
        app.swipeDown(velocity: .fast)
        if field.exists { app.swipeDown(velocity: .fast) }
    }
}
