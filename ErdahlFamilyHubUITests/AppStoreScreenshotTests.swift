import XCTest

/// Lean App Store capture pass. Launches the fictional Parker family
/// (`-SeedScenario appStore`: Sam, Alex, Wren, Theo) and saves named
/// attachments for every required device. Unlike `ScreenshotTests`, this
/// does not skip iPad or 6.3" phones — those are required store sizes.
final class AppStoreScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        addUIInterruptionMonitor(withDescription: "System permission alert") { alert in
            let titles = ["Allow", "Allow While Using App", "Allow Once", "OK", "Don't Allow", "Keep Only While Using App"]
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
        try captureOpenScreen(name: "kids-night", mode: "night", nightMode: true, openScreen: nil, tab: "tab-kids")
    }

    func testAppStoreDarkHome() throws {
        try captureOpenScreen(name: "home-dark", mode: "dark", nightMode: false, openScreen: nil, tab: "tab-home", appearance: "dark")
    }

    func testAppStorePaywall() throws {
        try captureOpenScreen(name: "paywall", mode: "light", nightMode: false, openScreen: "paywall") {
            _ = $0.staticTexts["BrightDoor Premium"].waitForExistence(timeout: 8)
            _ = $0.descendants(matching: .any).matching(identifier: "paywall-lifetime").firstMatch.waitForExistence(timeout: 6)
            // Give StoreKit's product picker a beat to populate prices.
            Thread.sleep(forTimeInterval: 2.0)
        }
    }

    func testAppStoreHandoff() throws {
        try captureOpenScreen(name: "handoff", mode: "light", nightMode: false, openScreen: "handoff") { app in
            _ = app.navigationBars["Hand off"].waitForExistence(timeout: 8)
                || app.staticTexts["Hand off"].waitForExistence(timeout: 4)
            // Summary text is built asynchronously from the seeded log.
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

        selectGroceriesSegment(app, "Pantry")
        Thread.sleep(forTimeInterval: 0.6)
        save("pantry")

        tapTab(app, "tab-schedule")
        Thread.sleep(forTimeInterval: 0.8)
        save("schedule")

        captureAsk(app, save: save)

        tapTab(app, "tab-home")
        openSettings(app: app)
        Thread.sleep(forTimeInterval: 0.6)
        save("settings")

        let sharing = element(app, "nav-sharing")
        if sharing.waitForExistence(timeout: 5) {
            sharing.tap()
            Thread.sleep(forTimeInterval: 0.6)
            save("sharing")
            popBack(app)
        } else {
            XCTFail("nav-sharing not found")
        }

        let advanced = element(app, "nav-advanced")
        if advanced.waitForExistence(timeout: 4) {
            advanced.tap()
            Thread.sleep(forTimeInterval: 0.6)
            save("settings-advanced")
        }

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
            XCTFail("tab-ask not found")
            return
        }
        askTab.tap()
        pokeForAlerts(app)
        let field = app.textFields["Ask me anything or tell me what to log"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Ask composer never appeared")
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
        for title in ["OK", "Allow", "Don't Allow", "Cancel"] where alert.buttons[title].exists {
            alert.buttons[title].tap()
            return
        }
        if alert.buttons.count > 0 {
            alert.buttons.element(boundBy: 0).tap()
        }
    }
}
