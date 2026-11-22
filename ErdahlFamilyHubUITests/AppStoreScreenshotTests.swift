import XCTest

/// Lean App Store capture pass. Launches the fictional Parker family
/// (`-SeedScenario appStore`: Sam, Alex, Wren, Theo) and saves named
/// attachments for every required device. Unlike `ScreenshotTests`, this
/// does not skip iPad or 6.3" phones — those are required store sizes.
final class AppStoreScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        addUIInterruptionMonitor(withDescription: "System permission alert") { alert in
            let label = alert.label
            if label.localizedCaseInsensitiveContains("Apple Account")
                || label.localizedCaseInsensitiveContains("Apple ID")
                || label.localizedCaseInsensitiveContains("Sign in") {
                if alert.buttons["Cancel"].exists {
                    alert.buttons["Cancel"].tap()
                    return true
                }
            }
            let titles = ["Allow", "Allow While Using App", "Allow Once", "Don't Allow", "Keep Only While Using App", "Cancel", "Not Now", "OK"]
            for title in titles where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    func testAppStoreLightScreens() throws {
        try runLightScreens()
    }

    func testAppStoreNightKids() throws {
        try captureOpenScreen(name: "kids-night", mode: "night", nightMode: true, openScreen: nil, tab: "tab-kids") { app in
            self.pokeForAlerts(app)
            self.dismissAlertsIfNeeded(app)
            Thread.sleep(forTimeInterval: 0.6)
        }
    }

    func testAppStoreDarkHome() throws {
        try captureOpenScreen(name: "home-dark", mode: "dark", nightMode: false, openScreen: nil, tab: "tab-home", appearance: "dark")
    }

    func testAppStorePaywall() throws {
        try captureOpenScreen(name: "paywall", mode: "light", nightMode: false, openScreen: "paywall") { app in
            // Do not wait for the words "BrightDoor Premium" as static text —
            // the Kids tab's prediction card uses the same title. The sheet's
            // navigation bar and paywall-close are unique to PaywallView.
            func paywallVisible() -> Bool {
                let close = app.descendants(matching: .any).matching(identifier: "paywall-close").firstMatch
                return close.waitForExistence(timeout: 6)
                    || app.navigationBars["BrightDoor Premium"].waitForExistence(timeout: 1)
            }
            if !paywallVisible() {
                self.dismissAlertsIfNeeded(app)
                let unlock = app.descendants(matching: .any).matching(
                    NSPredicate(format: "label CONTAINS[c] %@", "Unlock predictions")
                ).firstMatch
                if unlock.waitForExistence(timeout: 4) {
                    unlock.tap()
                }
            }
            if !paywallVisible() {
                XCTFail("Paywall did not appear")
            }
            let lifetime = app.descendants(matching: .any).matching(identifier: "paywall-lifetime").firstMatch
            _ = lifetime.waitForExistence(timeout: 6)
            self.dismissAlertsIfNeeded(app)
            Thread.sleep(forTimeInterval: 2.0)
        }
    }

    func testAppStoreSettings() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .light
        }
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-SeedScenario", "appStore", "-SeedAppearance", "light", "-SeedOpenScreen", "settings"]
        app.launchEnvironment = ["SCREENSHOT_DEVICE": device]
        app.launch()
        pokeForAlerts(app)
        let save = makeSaver(app: app, mode: "light", dir: dir)
        let sharing = element(app, "nav-sharing")
        let appeared = app.navigationBars["Settings"].waitForExistence(timeout: 10)
            || sharing.waitForExistence(timeout: 4)
        if !appeared {
            XCTFail("Settings did not appear")
            app.terminate()
            return
        }
        Thread.sleep(forTimeInterval: 0.8)
        save("settings")
        if sharing.waitForExistence(timeout: 4) {
            sharing.tap()
            Thread.sleep(forTimeInterval: 0.8)
            save("sharing")
        } else {
            XCTFail("nav-sharing not found")
        }
        app.terminate()
    }

    func testAppStoreHandoff() throws {
        try captureOpenScreen(name: "handoff", mode: "light", nightMode: false, openScreen: "handoff") { app in
            var appeared = app.navigationBars["Hand off"].waitForExistence(timeout: 6)
            if !appeared {
                // Sheet didn't present on launch; open it from the Kids row.
                let row = app.buttons["Handoff"]
                if !row.exists {
                    app.swipeUp()
                    Thread.sleep(forTimeInterval: 0.3)
                    if !row.exists { app.swipeUp() }
                }
                if row.waitForExistence(timeout: 4) {
                    row.tap()
                }
                appeared = app.navigationBars["Hand off"].waitForExistence(timeout: 6)
                    || app.staticTexts["Hand off"].waitForExistence(timeout: 3)
            }
            if !appeared {
                XCTFail("Handoff sheet did not appear")
            }
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    // MARK: - Light walk

    private func runLightScreens() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .light
        }

        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-SeedScenario", "appStore", "-SeedAppearance", "light"]
        app.launchEnvironment = ["SCREENSHOT_DEVICE": device]
        app.launch()

        pokeForAlerts(app)
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 20), "Home tab never appeared")
        Thread.sleep(forTimeInterval: 1.0)

        let save = makeSaver(app: app, mode: "light", dir: dir)

        save("home")

        tapTab(app, "tab-groceries")
        selectGroceriesSegment(app, "Groceries & Home")
        Thread.sleep(forTimeInterval: 0.6)
        save("groceries")
        // Reveal assigned items and In pantry badges below the trip summary.
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.5)
        save("groceries-list")

        selectGroceriesSegment(app, "Pantry")
        Thread.sleep(forTimeInterval: 0.6)
        save("pantry")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.5)
        save("pantry-list")

        tapTab(app, "tab-schedule")
        Thread.sleep(forTimeInterval: 0.8)
        // Prefer a day that actually has events if today is empty.
        if app.staticTexts["Nothing on the calendar"].exists {
            selectScheduleDayWithEvents(app)
            Thread.sleep(forTimeInterval: 0.6)
        }
        save("schedule")

        captureAsk(app, save: save)

        app.terminate()
    }

    // MARK: - Single-screen launches

    private func captureOpenScreen(
        name: String,
        mode: String,
        nightMode: Bool,
        openScreen: String?,
        tab: String? = nil,
        appearance: String = "light",
        wait: ((XCUIApplication) -> Void)? = nil
    ) throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = (mode == "dark" || mode == "night") ? .dark : .light
        }

        let app = XCUIApplication()
        app.terminate()
        var args = ["-SeedScenario", "appStore"]
        if nightMode {
            args += ["-SeedNightMode", "on"]
        } else {
            args += ["-SeedAppearance", appearance]
        }
        if let openScreen {
            args += ["-SeedOpenScreen", openScreen]
        }
        app.launchArguments = args
        app.launchEnvironment = ["SCREENSHOT_DEVICE": device]
        app.launch()

        pokeForAlerts(app)
        if let tab {
            XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 20), "tab-home never appeared for \(name)")
            tapTab(app, tab)
        } else {
            _ = app.descendants(matching: .any).firstMatch.waitForExistence(timeout: 15)
        }
        wait?(app)
        Thread.sleep(forTimeInterval: 0.8)
        makeSaver(app: app, mode: mode, dir: dir)(name)
        app.terminate()
    }

    private func captureAsk(_ app: XCUIApplication, save: (String) -> Void) {
        let askTab = element(app, "tab-ask")
        guard askTab.waitForExistence(timeout: 8) else {
            // iPad sometimes hides Ask in the sidebar; skip rather than
            // failing the rest of the light walk.
            return
        }
        askTab.tap()
        pokeForAlerts(app)
        let field = app.textFields["Ask me anything or tell me what to log"]
        guard field.waitForExistence(timeout: 8) else { return }
        field.tap()
        field.typeText("grocery list")
        field.typeText("\n")
        // Instant grocery answer should appear without the on-device model.
        let appeared = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "Milk")).firstMatch.waitForExistence(timeout: 8)
            || app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "Diapers")).firstMatch.waitForExistence(timeout: 4)
        if !appeared {
            XCTFail("Ask did not show an instant grocery answer")
        }
        Thread.sleep(forTimeInterval: 0.6)
        save("ask")
        app.swipeDown()
    }

    // MARK: - Helpers

    private func makeSaver(app: XCUIApplication, mode: String, dir: URL?) -> (String) -> Void {
        let device = deviceTag()
        return { name in
            let screenshot = app.screenshot()
            let filename = "appstore__\(device)__\(mode)__\(name).png"
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = filename
            attachment.lifetime = .keepAlways
            self.add(attachment)
            if let dir {
                let url = dir.appendingPathComponent(filename)
                do {
                    try screenshot.pngRepresentation.write(to: url)
                } catch {
                    NSLog("Screenshot file write skipped for \(filename): \(error)")
                }
            }
        }
    }

    private func deviceTag() -> String {
        if let path = ProcessInfo.processInfo.environment["SCREENSHOT_DEVICE"], !path.isEmpty {
            return path
        }
        return "device"
    }

    private func screenshotDirectory() -> URL? {
        guard let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let probe = url.appendingPathComponent(".writable-probe")
        if (try? Data().write(to: probe)) == nil { return nil }
        try? FileManager.default.removeItem(at: probe)
        return url
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tapTab(_ app: XCUIApplication, _ identifier: String) {
        let tab = element(app, identifier)
        guard tab.waitForExistence(timeout: 10) else {
            XCTFail("\(identifier) not found")
            return
        }
        tab.tap()
        dismissAlertsIfNeeded(app)
    }

    private func selectGroceriesSegment(_ app: XCUIApplication, _ title: String) {
        let button = app.buttons[title]
        if button.waitForExistence(timeout: 3) {
            button.tap()
            return
        }
        // Accessibility-size fallback uses a menu picker.
        let segment = element(app, "groceries.segment")
        if segment.waitForExistence(timeout: 3) {
            segment.tap()
            if app.buttons[title].waitForExistence(timeout: 3) {
                app.buttons[title].tap()
            }
        }
    }

    private func openSettings(app: XCUIApplication) {
        let gear = element(app, "nav-settings")
        if gear.waitForExistence(timeout: 5) {
            gear.tap()
        } else {
            XCTFail("nav-settings not found")
        }
    }

    private func popBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.waitForExistence(timeout: 3) {
            back.tap()
        }
        Thread.sleep(forTimeInterval: 0.3)
    }

    /// Nudges the app so the interruption monitor can dismiss a system alert.
    private func pokeForAlerts(_ app: XCUIApplication) {
        Thread.sleep(forTimeInterval: 0.4)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        dismissAlertsIfNeeded(app)
    }

    private func dismissAlertsIfNeeded(_ app: XCUIApplication) {
        guard app.alerts.firstMatch.exists else { return }
        let alert = app.alerts.firstMatch
        let label = alert.label
        if label.localizedCaseInsensitiveContains("Apple Account")
            || label.localizedCaseInsensitiveContains("Apple ID")
            || label.localizedCaseInsensitiveContains("Sign in") {
            if alert.buttons["Cancel"].exists {
                alert.buttons["Cancel"].tap()
                return
            }
        }
        for title in ["Allow", "Don't Allow", "Cancel", "Not Now", "OK"] where alert.buttons[title].exists {
            alert.buttons[title].tap()
            return
        }
        if alert.buttons.count > 0 {
            alert.buttons.element(boundBy: 0).tap()
        }
    }

    /// Taps the next day chip in the week strip (`schedule.day.yyyy-MM-dd`).
    private func selectScheduleDayWithEvents(_ app: XCUIApplication) {
        let calendar = Calendar(identifier: .gregorian)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        for offset in 1...6 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: Date()) else { continue }
            let chip = element(app, "schedule.day.\(formatter.string(from: day))")
            if chip.waitForExistence(timeout: 1) {
                chip.tap()
                return
            }
        }
    }
}
