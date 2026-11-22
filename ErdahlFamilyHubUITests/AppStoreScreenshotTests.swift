import XCTest

/// Lean App Store capture pass. Launches the fictional Parker family
/// (`-SeedScenario appStore`: Sam, Alex, Wren, Theo) and saves named
/// attachments for every required device. Unlike `ScreenshotTests`, this
/// does not skip iPad or 6.3" phones — those are required store sizes.
final class AppStoreScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        addUIInterruptionMonitor(withDescription: "System permission alert") { alert in
            let titles = ["Cancel", "Allow While Using App", "Allow", "Allow Once", "Don't Allow", "Keep Only While Using App", "Not Now", "OK"]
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
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .dark
        }
        let app = launchApp(
            args: ["-SeedScenario", "appStore", "-SeedNightMode", "on"],
            device: device
        )
        let save = makeSaver(app: app, mode: "night", dir: dir)
        tapTab(app, "tab-kids")
        Thread.sleep(forTimeInterval: 1.0)
        save("kids-night")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.6)
        save("kids-night-detail")
        app.terminate()
    }

    func testAppStoreDarkHome() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .dark
        }
        let app = launchApp(
            args: ["-SeedScenario", "appStore", "-SeedAppearance", "dark"],
            device: device
        )
        let save = makeSaver(app: app, mode: "dark", dir: dir)
        Thread.sleep(forTimeInterval: 0.8)
        save("home-dark")
        app.terminate()
    }

    func testAppStorePaywall() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .light
        }
        let app = launchApp(
            args: ["-SeedScenario", "appStore", "-SeedAppearance", "light", "-SeedForceFreeTier"],
            device: device
        )
        let save = makeSaver(app: app, mode: "light", dir: dir)

        openSettings(app: app)
        let appeared = app.navigationBars["Settings"].waitForExistence(timeout: 10)
            || element(app, "nav-sharing").waitForExistence(timeout: 4)
        XCTAssertTrue(appeared, "Settings did not appear before paywall")

        let upgradeText = app.staticTexts["Upgrade to BrightDoor Premium"]
        let previewBtn = app.buttons["Preview Premium paywall"]
        if upgradeText.waitForExistence(timeout: 4) {
            upgradeText.tap()
        } else if tapIfNeededAfterScroll(app, previewBtn) {
            // Opened via fallback button
        } else {
            XCTFail("Could not find Paywall trigger in Settings")
        }

        let close = element(app, "paywall-close")
        let paywallReady = close.waitForExistence(timeout: 8)
            || app.navigationBars["BrightDoor Premium"].waitForExistence(timeout: 2)
        XCTAssertTrue(paywallReady, "Paywall did not appear")

        let lifetime = element(app, "paywall-lifetime")
        _ = lifetime.waitForExistence(timeout: 6)
        dismissAlertsIfNeeded(app)
        Thread.sleep(forTimeInterval: 1.5)
        save("paywall")
        app.terminate()
    }

    func testAppStoreSettings() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .light
        }
        let app = launchApp(
            args: ["-SeedScenario", "appStore", "-SeedAppearance", "light"],
            device: device
        )
        let save = makeSaver(app: app, mode: "light", dir: dir)

        openSettings(app: app)
        let sharing = element(app, "nav-sharing")
        let appeared = app.navigationBars["Settings"].waitForExistence(timeout: 10)
            || sharing.waitForExistence(timeout: 4)
        guard appeared else {
            XCTFail("Settings did not appear")
            app.terminate()
            return
        }
        Thread.sleep(forTimeInterval: 0.8)
        save("settings")

        if tapIfNeededAfterScroll(app, sharing) {
            _ = app.navigationBars["Sharing"].waitForExistence(timeout: 5)
            Thread.sleep(forTimeInterval: 0.8)
            save("sharing")

            let invite = app.buttons["Invite Partner"]
            if tapIfNeededAfterScroll(app, invite) {
                _ = app.navigationBars["Invite Partner"].waitForExistence(timeout: 5)
                Thread.sleep(forTimeInterval: 0.8)
                save("invite-partner")
                // Pop back to Settings so we can also capture Settings > Advanced (export / delete).
                let back1 = app.navigationBars["Invite Partner"].buttons.element(boundBy: 0)
                if back1.exists { back1.tap() }
                Thread.sleep(forTimeInterval: 0.4)
            }
            let back2 = app.navigationBars["Sharing"].buttons.element(boundBy: 0)
            if back2.exists { back2.tap() }
            Thread.sleep(forTimeInterval: 0.5)
            let advanced = element(app, "nav-advanced")
            if tapIfNeededAfterScroll(app, advanced) {
                _ = app.navigationBars["Advanced"].waitForExistence(timeout: 5)
                Thread.sleep(forTimeInterval: 0.6)
                save("advanced")
            }
        } else {
            XCTFail("nav-sharing not found")
        }
        app.terminate()
    }

    func testAppStoreHandoff() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .light
        }
        let app = launchApp(
            args: ["-SeedScenario", "appStore", "-SeedAppearance", "light"],
            device: device
        )
        let save = makeSaver(app: app, mode: "light", dir: dir)

        let more = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "More")
        ).firstMatch
        if more.waitForExistence(timeout: 6) {
            more.tap()
            let handoffBtn = app.buttons["Hand off"]
            if handoffBtn.waitForExistence(timeout: 4) {
                handoffBtn.tap()
            } else {
                XCTFail("Hand off menu item not found")
            }
        } else {
            XCTFail("Home More button not found")
        }

        let appeared = app.navigationBars["Hand off"].waitForExistence(timeout: 6)
            || app.staticTexts["Hand off"].waitForExistence(timeout: 3)
        XCTAssertTrue(appeared, "Handoff sheet did not appear")
        Thread.sleep(forTimeInterval: 1.2)
        save("handoff")
        app.terminate()
    }

    func testAppStoreLiveActivity() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .light
        }
        let app = launchApp(
            args: ["-SeedScenario", "appStore", "-SeedAppearance", "light", "-SeedLiveActivity"],
            device: device
        )
        Thread.sleep(forTimeInterval: 1.5)

        // Background to SpringBoard and pull down Notification Center to check
        // whether ActivityKit renders the live nursing timer on this simulator.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.0)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.01))
        let mid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.75))
        top.press(forDuration: 0.05, thenDragTo: mid)
        Thread.sleep(forTimeInterval: 1.2)

        let allowLiveActivities = springboard.buttons["Allow"]
        if allowLiveActivities.waitForExistence(timeout: 1.5) {
            allowLiveActivities.tap()
            Thread.sleep(forTimeInterval: 1.0)
        }

        let hasFeed = springboard.staticTexts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", "Wren")
        ).firstMatch.exists
            || springboard.staticTexts.containing(
                NSPredicate(format: "label CONTAINS[c] %@", "Feeding")
            ).firstMatch.exists
        if hasFeed {
            saveFullScreen(name: "live-activity", mode: "light", dir: dir)
        } else {
            NSLog("Live Activity did not render in SpringBoard on this simulator; skipping attachment")
        }
        app.terminate()
    }

    // MARK: - Light walk

    private func runLightScreens() throws {
        let device = deviceTag()
        let dir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = .light
        }

        let app = launchApp(
            args: ["-SeedScenario", "appStore", "-SeedAppearance", "light"],
            device: device
        )
        let save = makeSaver(app: app, mode: "light", dir: dir)

        Thread.sleep(forTimeInterval: 1.0)
        save("home")

        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.5)
        save("home-detail")

        tapTab(app, "tab-todos")
        Thread.sleep(forTimeInterval: 0.6)
        save("todos")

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
        if app.staticTexts["Nothing on the calendar"].exists {
            selectScheduleDayWithEvents(app)
            Thread.sleep(forTimeInterval: 0.6)
        }
        save("schedule")

        captureAsk(app, save: save)

        app.terminate()
    }

    // MARK: - Launch & navigation

    private func launchApp(args: [String], device: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = args
        app.launchEnvironment = ["SCREENSHOT_DEVICE": device]
        app.launch()
        pokeForAlerts(app)
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 20), "Home tab never appeared")
        dismissAlertsIfNeeded(app)
        return app
    }

    private func captureAsk(_ app: XCUIApplication, save: (String) -> Void) {
        let askTab = element(app, "tab-ask")
        guard askTab.waitForExistence(timeout: 8) else {
            XCTFail("tab-ask not found")
            return
        }
        askTab.tap()
        dismissAlertsIfNeeded(app)
        // Do NOT call pokeForAlerts here: on iPad a top-edge tap lands outside
        // the modal Ask sheet and dismisses it.
        let field = app.textFields["Ask me anything or tell me what to log"]
        guard field.waitForExistence(timeout: 8) else {
            XCTFail("Ask text field did not appear")
            return
        }

        field.tap()
        field.typeText("When is the next feed?")
        field.typeText("\n")
        _ = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", "feed")
        ).firstMatch.waitForExistence(timeout: 8)
        Thread.sleep(forTimeInterval: 0.4)

        field.tap()
        field.typeText("What is on the grocery list?")
        field.typeText("\n")
        let appeared = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "Milk")).firstMatch.waitForExistence(timeout: 8)
            || app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "Diapers")).firstMatch.waitForExistence(timeout: 4)
        if !appeared {
            XCTFail("Ask did not show an instant grocery answer")
        }
        Thread.sleep(forTimeInterval: 0.6)
        save("ask")
    }

    // MARK: - Helpers

    private func makeSaver(app: XCUIApplication, mode: String, dir: URL?) -> (String) -> Void {
        let device = deviceTag()
        return { name in
            if self.dismissAlertsIfNeeded(app) {
                Thread.sleep(forTimeInterval: 0.4)
            }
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

    private func saveFullScreen(name: String, mode: String, dir: URL?) {
        let device = deviceTag()
        let screenshot = XCUIScreen.main.screenshot()
        let filename = "appstore__\(device)__\(mode)__\(name).png"
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = filename
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir {
            let url = dir.appendingPathComponent(filename)
            try? screenshot.pngRepresentation.write(to: url)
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

    @discardableResult
    private func tapIfNeededAfterScroll(_ app: XCUIApplication, _ target: XCUIElement) -> Bool {
        if target.waitForExistence(timeout: 3) && target.isHittable {
            target.tap()
            return true
        }
        for _ in 0..<2 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.3)
            if target.exists && target.isHittable {
                target.tap()
                return true
            }
        }
        if target.exists {
            target.tap()
            return true
        }
        return false
    }

    private func selectGroceriesSegment(_ app: XCUIApplication, _ title: String) {
        let button = app.buttons[title]
        if button.waitForExistence(timeout: 3) {
            button.tap()
            return
        }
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

    /// Nudges the root tab view so the interruption monitor can dismiss a system alert.
    private func pokeForAlerts(_ app: XCUIApplication) {
        Thread.sleep(forTimeInterval: 0.5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        dismissAlertsIfNeeded(app)
    }

    /// Dismisses any visible system alert without reading `.label` across a
    /// racy monitor dismissal (`No matches found for Identity Binding`).
    @discardableResult
    private func dismissAlertsIfNeeded(_ app: XCUIApplication) -> Bool {
        let titles = ["Cancel", "Allow While Using App", "Allow", "OK", "Not Now", "Don't Allow"]
        for host in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            let alert = host.alerts.firstMatch
            guard alert.exists else { continue }
            for title in titles {
                let button = alert.buttons[title]
                if button.exists {
                    button.tap()
                    return true
                }
            }
        }
        return false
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
