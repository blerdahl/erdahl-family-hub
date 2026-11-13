import XCTest

/// End-to-end UAT for the post-onboarding how-to tour and a smoke pass
/// over the main tabs. Uses `-FreshInstall` (onboarding + first-run tour)
/// or `-SeedScenario` (seeded family, tour already marked seen) so these
/// never touch CloudKit or EventKit.
final class AppTourUATTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "System permission alert") { alert in
            let titles = ["Allow", "Allow While Using App", "Allow Once", "OK", "Don't Allow", "Keep Only While Using App"]
            for title in titles where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    /// After a fresh onboarding finish, the tour is shown once, covering
    /// the first card, Skip, and page dots.
    func testTourShownAfterOnboarding() {
        let app = launchFresh()
        finishOnboarding(app)
        assertTourVisible(app)
        XCTAssertTrue(element(app, "tour-card-0").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "tour-skip").exists)
        XCTAssertTrue(element(app, "tour-page-dots").exists)
        XCTAssertTrue(element(app, "tour-next").exists)
    }

    /// Skip dismisses the tour, Home appears, and a relaunch does not
    /// show the tour again.
    func testTourSkipPersistsHasSeenTour() {
        let app = launchFresh()
        finishOnboarding(app)
        assertTourVisible(app)
        let skip = element(app, "tour-skip")
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 8), "Home should appear after Skip")
        XCTAssertFalse(element(app, "app-tour").exists)

        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "app-tour").waitForExistence(timeout: 2), "Tour must not appear again after Skip")
    }

    /// Swipe (and Continue) through all five cards, then Done opens Home.
    func testTourSwipeThroughAndDone() {
        let app = launchFresh()
        finishOnboarding(app)
        assertTourVisible(app)

        for index in 0..<4 {
            XCTAssertTrue(element(app, "tour-card-\(index)").waitForExistence(timeout: 5), "card \(index)")
            let next = element(app, "tour-next")
            XCTAssertTrue(next.waitForExistence(timeout: 3))
            next.tap()
        }
        XCTAssertTrue(element(app, "tour-card-4").waitForExistence(timeout: 5))
        let done = element(app, "tour-done")
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Done should replace Continue on the last card")
        done.tap()
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 8))
        XCTAssertFalse(element(app, "app-tour").exists)
    }

    /// A seeded family can replay the tour from Settings > Show App Tour.
    func testTourReplayFromSettings() {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-SeedScenario", "oneBaby", "-SeedAppearance", "light"]
        app.launch()
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "app-tour").waitForExistence(timeout: 2))

        openSettings(app)
        let row = element(app, "nav-show-app-tour")
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Show App Tour row missing in Settings")
        row.tap()
        assertTourVisible(app)
        let skip = element(app, "tour-skip")
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 8))
    }

    /// Smoke: every main tab opens on a seeded four-kid family.
    func testMainTabsSmokeFourKids() {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-SeedScenario", "fourKids", "-SeedAppearance", "light"]
        app.launch()
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 10))
        for tab in ["tab-groceries", "tab-todos", "tab-schedule", "tab-kids", "tab-home"] {
            let item = element(app, tab)
            XCTAssertTrue(item.waitForExistence(timeout: 6), "\(tab) missing")
            item.tap()
        }
        XCTAssertTrue(element(app, "kid-switcher").waitForExistence(timeout: 5), "four-kid switcher should be visible on Kids")
    }

    // MARK: - Helpers

    private func launchFresh() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-FreshInstall", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        return app
    }

    /// Skip-for-now finishes onboarding immediately (same `finishNow()` as
    /// Done on the invite step), then the tour should appear.
    private func finishOnboarding(_ app: XCUIApplication) {
        dismissBlockingAlert(app)
        let skip = element(app, "onboarding-skip")
        if skip.waitForExistence(timeout: 10) {
            skip.tap()
            return
        }
        let labeled = app.buttons["Skip for now"].firstMatch
        XCTAssertTrue(labeled.waitForExistence(timeout: 2), "Onboarding did not appear for a fresh install")
        labeled.tap()
    }

    private func assertTourVisible(_ app: XCUIApplication) {
        XCTAssertTrue(element(app, "app-tour").waitForExistence(timeout: 10), "App tour did not appear")
    }

    private func openSettings(_ app: XCUIApplication) {
        let moreButton = app.buttons["More"].firstMatch
        XCTAssertTrue(moreButton.waitForExistence(timeout: 6), "More button missing")
        moreButton.tap()
        let settingsItem = app.buttons["Settings"].firstMatch
        if settingsItem.waitForExistence(timeout: 3) {
            settingsItem.tap()
        } else {
            let fallback = element(app, "nav-settings")
            XCTAssertTrue(fallback.waitForExistence(timeout: 3), "Settings item missing")
            fallback.tap()
        }
        // Show App Tour sits below the fold on a long Settings list.
        var attempts = 0
        let row = element(app, "nav-show-app-tour")
        while !row.exists && attempts < 8 {
            app.swipeUp()
            attempts += 1
        }
    }

    private func dismissBlockingAlert(_ app: XCUIApplication) {
        guard app.alerts.firstMatch.waitForExistence(timeout: 1) else { return }
        let alert = app.alerts.firstMatch
        if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
        else if alert.buttons.count > 0 { alert.buttons.element(boundBy: 0).tap() }
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
