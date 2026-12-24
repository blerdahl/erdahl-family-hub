import XCTest

/// System permission prompts (location for the weather) sit on top of the app
/// and ruin screenshots; say no to them.
private func dismissSystemAlerts(wait: TimeInterval) {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    for _ in 0..<3 {
        let alert = springboard.alerts.firstMatch
        let present = wait > 0 ? alert.waitForExistence(timeout: wait) : alert.exists
        guard present else { return }
        var tapped = false
        for title in ["Don\u{2019}t Allow", "Don't Allow", "Not Now", "Cancel", "OK", "Allow"] where alert.buttons[title].exists {
            alert.buttons[title].tap()
            tapped = true
            break
        }
        if !tapped { return }
    }
}

private func launchQA(
    _ test: XCTestCase,
    scenario: String = "newbornAndToddler",
    extra: [String] = []
) -> XCUIApplication {
    let app = ScenarioUI.launch(test, scenario: scenario, extra: extra)
    dismissSystemAlerts(wait: 2.5)
    return app
}

/// iPad simulator pass: every main tab in portrait and landscape, sheets at
/// iPad width, the Settings / Kids / Groceries / To-Dos flows, and a narrow
/// column (`-SeedNarrowWidth`, DEBUG only) that approximates a narrow Split
/// View / Slide Over window. Every step also attaches a screenshot so the
/// run's xcresult can be reviewed by eye. Skips itself on iPhone.
final class IPadWalkthroughTests: XCTestCase {
    private let tabs: [(id: String, name: String)] = [
        ("tab-home", "home"),
        ("tab-groceries", "groceries"),
        ("tab-todos", "todos"),
        ("tab-schedule", "schedule"),
        ("tab-kids", "kids")
    ]

    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    // MARK: - Tabs, portrait and landscape

    func testEveryTabInPortraitAndLandscape() {
        let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])
        for (orientation, label) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orientation
            pause(1.2)
            let window = app.windows.firstMatch.frame
            XCTAssertEqual(window.width > window.height, label == "landscape", "Window did not rotate to \(label)")
            for tab in tabs {
                ScenarioUI.tap(app, tab.id)
                pause(0.9)
                if tab.name == "home" && label == "landscape" {
                    // Make sure Home is scrolled all the way to the top after rotating.
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.35))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.85))
                    start.press(forDuration: 0.05, thenDragTo: end)
                    pause(0.6)
                }
                assertTabBarFits(app, label: "\(tab.name) \(label)")
                let report = inspect(app)
                XCTAssertGreaterThanOrEqual(report.visibleLabels, 5, "\(tab.name) looks blank in \(label)")
                attach(app, "ipad-\(label)-\(tab.name)")
                attachNote("ipad-\(label)-\(tab.name)-clipping", report.summary)
            }
            if label == "landscape" {
                // Schedule opens in Week; switch to Month to show the iPad
                // landscape layout with the month beside the day's agenda.
                ScenarioUI.tap(app, "tab-schedule")
                pause(0.9)
                let month = app.buttons["Month"].firstMatch
                if month.waitForExistence(timeout: 5) {
                    month.tap()
                    pause(1.0)
                    attach(app, "ipad-landscape-schedule-month")
                }
            }
        }
    }

    func testTabBarIsCappedAndCenteredOnIPad() {
        let app = launchQA(self, scenario: "oneBaby")
        let window = app.windows.firstMatch.frame
        let home = ScenarioUI.element(app, "tab-home").frame
        let ask = ScenarioUI.element(app, "tab-ask").frame
        let barWidth = ask.maxX - home.minX
        // Full-width iPad uses a left sidebar instead of the bottom tab bar.
        XCTAssertLessThanOrEqual(home.minX, 260, "Sidebar should sit on the left edge")
        XCTAssertLessThanOrEqual(ask.maxX, 280, "Sidebar items should stay in the left sidebar")
        XCTAssertGreaterThan(home.minY, window.height * 0.05, "Sidebar starts near the top")
        XCTAssertLessThan(home.maxY, window.height * 0.6, "Sidebar items are listed from the top, not along the bottom")
        _ = barWidth
    }

    // MARK: - Sheets

    func testSheetsPresentAndDismissAtIPadWidth() {
        let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])

        // Ask: opens as a centered sheet and has a Close button on iPad.
        ScenarioUI.tap(app, "tab-ask")
        let field = app.textFields["Ask me anything or tell me what to log"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Ask sheet did not open")
        attach(app, "ipad-sheet-ask")
        let close = ScenarioUI.element(app, "ask-close")
        XCTAssertTrue(close.waitForExistence(timeout: 3), "Ask has no Close button on iPad")
        if close.exists { close.tap() }
        XCTAssertTrue(field.waitForNonExistence(timeout: 6), "Ask sheet did not close from its Close button")

        // Settings sheet.
        ScenarioUI.openSettings(app)
        attach(app, "ipad-sheet-settings")
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 4), "Settings has no Done button")
        if done.exists { done.tap() }
        XCTAssertTrue(ScenarioUI.element(app, "tab-home").waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForNonExistence(timeout: 5), "Settings sheet did not close")

        // Paywall from Settings (free-tier preview).
        let free = launchQA(self, scenario: "oneBaby", extra: ["-SeedForceFreeTier"])
        ScenarioUI.tap(free, "nav-settings")
        let upgrade = free.staticTexts["Upgrade to BrightDoor Premium"].firstMatch
        let preview = free.buttons["Preview Premium paywall"].firstMatch
        if upgrade.waitForExistence(timeout: 6) {
            upgrade.tap()
        } else if preview.waitForExistence(timeout: 3) {
            preview.tap()
        } else {
            XCTFail("No paywall trigger in Settings on iPad")
            return
        }
        let paywallClose = ScenarioUI.element(free, "paywall-close")
        XCTAssertTrue(paywallClose.waitForExistence(timeout: 8), "Paywall has no Close button on iPad")
        attach(free, "ipad-sheet-paywall")
        if paywallClose.exists { paywallClose.tap() }
        XCTAssertTrue(paywallClose.waitForNonExistence(timeout: 6), "Paywall did not close")
    }

    // MARK: - Flows

    func testGroceriesTodosKidsAndSettingsFlows() {
        let app = launchQA(self, scenario: "newbornAndToddler")

        // Groceries: add an item with the keyboard, see it appear.
        ScenarioUI.tap(app, "tab-groceries")
        let groceryField = ScenarioUI.element(app, "grocery-add-field")
        XCTAssertTrue(groceryField.waitForExistence(timeout: 8), "Grocery add field missing on iPad")
        // iPad now fills the screen instead of a centered phone-width column.
        // Lists keep a contained reading width on iPad instead of full-bleed rows.
        XCTAssertLessThanOrEqual(groceryField.frame.width, 860, "Grocery add field should stay a readable width on iPad")
        XCTAssertGreaterThanOrEqual(groceryField.frame.width, 360, "Grocery add field should not be squeezed")
        groceryField.tap()
        groceryField.typeText("Pad pears\n")
        let pears = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Pad pears")).firstMatch
        XCTAssertTrue(pears.waitForExistence(timeout: 6), "Added grocery should appear on iPad")
        attach(app, "ipad-flow-groceries-added")

        // To-Dos: add a to-do.
        ScenarioUI.tap(app, "tab-todos")
        let todoField = ScenarioUI.element(app, "todo-add-field")
        XCTAssertTrue(todoField.waitForExistence(timeout: 8), "To-do add field missing on iPad")
        todoField.tap()
        todoField.typeText("Pad paperwork\n")
        let todo = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Pad paperwork")).firstMatch
        XCTAssertTrue(todo.waitForExistence(timeout: 6), "Added to-do should appear on iPad")
        attach(app, "ipad-flow-todos-added")

        // Kids: both children are selectable and the log buttons work.
        ScenarioUI.tap(app, "tab-kids")
        pause(1.0)
        let feed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Feed")).firstMatch
        XCTAssertTrue(feed.waitForExistence(timeout: 8), "Kids Feed tile missing on iPad")
        attach(app, "ipad-flow-kids")
        if feed.exists, feed.isHittable {
            feed.tap()
            let log = ScenarioUI.element(app, "quick-feed-log")
            XCTAssertTrue(log.waitForExistence(timeout: 6), "Quick feed sheet did not open on iPad")
            attach(app, "ipad-flow-kids-feed-sheet")
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.tap() } else if log.exists { log.tap() }
            XCTAssertTrue(log.waitForNonExistence(timeout: 6), "Quick feed sheet did not close on iPad")
        }

        // Settings: rows scroll and push on iPad (Kids tracking + the feedback row).
        ScenarioUI.openSettings(app)
        ScenarioUI.revealAndTap(app, "nav-kids-tracking", label: "Kids tracking")
        pause(0.8)
        attach(app, "ipad-flow-settings-kids-tracking")
        // The iPad sidebar layout puts the Kids screen's Settings gear
        // (nav-settings) in the navigation-bar button order, so "the first
        // button" tapped the gear hidden behind the sheet instead of Back.
        // Target the sheet's own Back button.
        let trackingBar = app.navigationBars["Kids & Tracking"]
        let back = trackingBar.buttons["BackButton"].exists
            ? trackingBar.buttons["BackButton"]
            : app.navigationBars.buttons["BackButton"].firstMatch
        if back.exists { back.tap() }
        pause(0.6)
        scrollSettingsToFeedbackAndAttach(app)
    }

    // MARK: - Narrow window (Split View / Slide Over approximation)

    func testNarrowColumnKeepsTheAppUsable() {
        for width in [320, 375] {
            let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light", "-SeedNarrowWidth", "\(width)"])
            let window = app.windows.firstMatch.frame
            for tab in tabs {
                ScenarioUI.tap(app, tab.id)
                pause(0.9)
                let report = inspect(app)
                XCTAssertGreaterThanOrEqual(report.visibleLabels, 4, "\(tab.name) is blank at \(width) pt")
                // Everything in the bar must stay inside the narrow column.
                for id in ["tab-home", "tab-groceries", "tab-todos", "tab-schedule", "tab-kids", "tab-ask"] {
                    let frame = ScenarioUI.element(app, id).frame
                    XCTAssertGreaterThan(frame.width, 20, "\(id) collapsed at \(width) pt")
                    XCTAssertLessThanOrEqual(frame.maxX, window.minX + CGFloat(width) + 1, "\(id) spills outside a \(width) pt column (\(tab.name))")
                }
                attach(app, "ipad-narrow\(width)-\(tab.name)")
                attachNote("ipad-narrow\(width)-\(tab.name)-clipping", report.summary)
            }
            app.terminate()
        }
    }

    // MARK: - Home greeting (screenshot for review)

    func testHomeGreetingScreenshots() {
        let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])
        pause(1.0)
        attach(app, "ipad-home-greeting-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(1.2)
        attach(app, "ipad-home-greeting-landscape")
    }

    // MARK: - Helpers

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        dismissSystemAlerts(wait: 0)
        // Capture the whole screen, not the app element: in iPad landscape
        // app.screenshot() comes back as a rotated, square-cropped portrait
        // frame with a black pad, which cuts off the right side.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "qa__\(name).png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func attachNote(_ name: String, _ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = "qa__\(name).txt"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertTabBarFits(_ app: XCUIApplication, label: String) {
        let window = app.windows.firstMatch.frame
        for id in ["tab-home", "tab-groceries", "tab-todos", "tab-schedule", "tab-kids", "tab-ask"] {
            let element = ScenarioUI.element(app, id)
            guard element.exists else {
                XCTFail("\(id) missing (\(label))")
                continue
            }
            let frame = element.frame
            XCTAssertTrue(frame.minX >= window.minX - 1 && frame.maxX <= window.maxX + 1, "\(id) clipped horizontally (\(label))")
            XCTAssertTrue(frame.maxY <= window.maxY + 1, "\(id) below the screen (\(label))")
            XCTAssertTrue(element.isHittable, "\(id) not hittable (\(label))")
        }
    }

    private struct LayoutReport {
        var visibleLabels = 0
        var clipped: [String] = []
        var summary: String {
            "visible labels: \(visibleLabels)\npartly outside the window (\(clipped.count)):\n" + clipped.joined(separator: "\n")
        }
    }

    /// One hierarchy snapshot: counts on-screen labelled text/buttons and notes
    /// any that straddle a window edge (informational; a scrolling chip row can
    /// legitimately do that, so the summary is attached for a human to read).
    private func inspect(_ app: XCUIApplication) -> LayoutReport {
        var report = LayoutReport()
        guard let snapshot = try? app.snapshot() else { return report }
        let window = app.windows.firstMatch.frame
        func walk(_ node: XCUIElementSnapshot) {
            let frame = node.frame
            if node.elementType == .staticText || node.elementType == .button,
               !node.label.isEmpty, frame.width > 0, frame.height > 0, frame.intersects(window) {
                report.visibleLabels += 1
                if frame.minX < window.minX - 1 || frame.maxX > window.maxX + 1 {
                    report.clipped.append("\(node.label) x=\(Int(frame.minX))..\(Int(frame.maxX))")
                }
            }
            for child in node.children { walk(child) }
        }
        walk(snapshot)
        return report
    }

    /// Settings > About, where "Send feedback" lives, with a screenshot of it.
    private func scrollSettingsToFeedbackAndAttach(_ app: XCUIApplication) {
        ScenarioUI.revealAndTap(app, "nav-about", label: "About")
        let row = ScenarioUI.element(app, "settings-send-feedback")
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Send feedback row missing in About on iPad")
        attach(app, "ipad-settings-feedback-row")
    }
}

/// iPhone screenshots for review (Home greeting in light, dark and at the
/// largest accessibility size, and the Settings feedback row). Run through
/// `screenshots.yml` with the `iphone-qa` tag; it attaches PNGs and asserts
/// only that the screens exist. Skips on iPad.
final class IPhoneQAScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        dismissSystemAlerts(wait: 0)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "qa__\(name).png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testHomeGreetingLightDarkAndLargeText() {
        for (appearance, extra, label) in [
            ("light", [String](), "light"),
            ("dark", [String](), "dark"),
            ("light", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "xxxl")
        ] {
            let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", appearance] + extra)
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            attach(app, "iphone-home-greeting-\(label)")
            app.terminate()
        }
    }

    /// In-app alerts (e.g. the simulator's unsigned-build push
    /// registration error) cover Home and block scrolling; tap them away.
    private func dismissAppAlerts(_ app: XCUIApplication, wait: TimeInterval) {
        for _ in 0..<3 {
            let alert = app.alerts.firstMatch
            let present = wait > 0 ? alert.waitForExistence(timeout: wait) : alert.exists
            guard present else { return }
            let ok = alert.buttons["OK"]
            if ok.exists { ok.tap() } else if alert.buttons.firstMatch.exists { alert.buttons.firstMatch.tap() } else { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    /// Home before/after captures for design reviews: the top of Home and
    /// one swipe down, at the default text size and at XXXL (largest
    /// non-accessibility size), plus the top at Accessibility XL.
    func testHomeDesignReviewCaptures() {
        for (extra, label) in [
            ([String](), "default"),
            (["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"], "xxxl"),
            (["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"], "ax-xl")
        ] {
            let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light"] + extra)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            dismissSystemAlerts(wait: 3)
            dismissAppAlerts(app, wait: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            dismissAppAlerts(app, wait: 0)
            attach(app, "iphone-home-review-\(label)-top")
            let scroll = app.scrollViews.firstMatch
            if scroll.exists {
                scroll.swipeUp(velocity: .slow)
                RunLoop.current.run(until: Date().addingTimeInterval(1.2))
                attach(app, "iphone-home-review-\(label)-scrolled")
                if label == "default" {
                    scroll.swipeUp(velocity: .slow)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.2))
                    attach(app, "iphone-home-review-default-scrolled-2")
                }
            }
            app.terminate()
        }
    }

    /// CP-26 round 16: the three alternative Home layouts (`-HomeVariant
    /// A|B|C`), each at the top, after one reliable drag-scroll, and in dark.
    func testHomeVariantCaptures() {
        for variant in ["A", "B", "C"] {
            for appearance in ["light", "dark"] {
                let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", appearance, "-HomeVariant", variant])
                RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                dismissSystemAlerts(wait: 3)
                dismissAppAlerts(app, wait: 3)
                RunLoop.current.run(until: Date().addingTimeInterval(1.0))
                dismissAppAlerts(app, wait: 0)
                attach(app, "iphone-home-variant-\(variant)-\(appearance)-top")
                if appearance == "light" {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
                    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                    attach(app, "iphone-home-variant-\(variant)-light-scrolled")
                }
                app.terminate()
            }
        }
    }

    /// CP-26 round 18: the V1 Sky Home (default): top, two reliable
    /// drag-scrolls, dark top, Accessibility XL top, and the top of each
    /// other tab for the color-consistency check.
    func testHomeSkyCaptures() {
        func settle(_ app: XCUIApplication) {
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            dismissSystemAlerts(wait: 3)
            dismissAppAlerts(app, wait: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            dismissAppAlerts(app, wait: 0)
        }
        func drag(_ app: XCUIApplication) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        }
        let light = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])
        settle(light)
        attach(light, "iphone-r18-home-top")
        drag(light)
        attach(light, "iphone-r18-home-scrolled")
        drag(light)
        attach(light, "iphone-r18-home-scrolled-2")
        for id in ["tab-groceries", "tab-todos", "tab-schedule", "tab-kids"] {
            let tab = ScenarioUI.element(light, id)
            if tab.waitForExistence(timeout: 6) {
                tab.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(1.8))
                dismissAppAlerts(light, wait: 0)
                attach(light, "iphone-r18-" + id.replacingOccurrences(of: "tab-", with: ""))
            }
        }
        light.terminate()

        let dark = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "dark"])
        settle(dark)
        attach(dark, "iphone-r18-home-dark-top")
        drag(dark)
        attach(dark, "iphone-r20-home-dark-scrolled")
        dark.terminate()

        let ax = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        settle(ax)
        attach(ax, "iphone-r18-home-ax-top")
        ax.terminate()
    }

    /// CP-27: Home Up next card. `timed` adds an all-day workout next to the
    /// demo's timed events (card should show the next timed event);
    /// `allday` leaves only the all-day event (quiet all-day fallback).
    func testHomeUpNextCaptures() {
        for mode in ["timed", "allday"] {
            for appearance in ["light", "dark"] {
                let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", appearance, "-SeedUpNext", mode])
                RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                dismissSystemAlerts(wait: 3)
                dismissAppAlerts(app, wait: 3)
                RunLoop.current.run(until: Date().addingTimeInterval(1.0))
                dismissAppAlerts(app, wait: 0)
                attach(app, "iphone-cp27-upnext-\(mode)-\(appearance)-top")
                do {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
                    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                    attach(app, "iphone-cp27-upnext-\(mode)-\(appearance)-scrolled")
                    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                    attach(app, "iphone-cp27-upnext-\(mode)-\(appearance)-scrolled-2")
                    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                    attach(app, "iphone-cp27-upnext-\(mode)-\(appearance)-scrolled-3")
                }
                app.terminate()
            }
        }
    }

    /// CP-30: Home after the Up next fixes, light and dark.
    /// - `evening`: clock pinned to 7 PM (`-SeedClockHour 19`), demo has
    ///   to-dos due today and a timed event tomorrow. Up next should show
    ///   tomorrow's event.
    /// - `allday`: `-SeedUpNext timed` adds an all-day workout plus a timed
    ///   event ~40 min out. Up next should show the timed event.
    /// - `alldayonly`: `-SeedUpNext allday` leaves only the all-day workout
    ///   and no due to-dos. Up next should not show an all-day card.
    /// - `kids`: the default demo family, whose last feed is ~1 hr ago.
    func testCP30HomeCaptures() {
        let cases: [(String, [String])] = [
            ("evening", ["-SeedClockHour", "19", "-SeedSkyPhase", "evening"]),
            ("allday", ["-SeedUpNext", "timed"]),
            ("alldayonly", ["-SeedUpNext", "allday"]),
            ("kids", []),
        ]
        for (name, hooks) in cases {
            for appearance in ["light", "dark"] {
                let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", appearance] + hooks)
                RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                dismissSystemAlerts(wait: 3)
                dismissAppAlerts(app, wait: 3)
                RunLoop.current.run(until: Date().addingTimeInterval(1.0))
                dismissAppAlerts(app, wait: 0)
                attach(app, "iphone-cp30-\(name)-\(appearance)-top")
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
                for suffix in ["scrolled", "scrolled-2", "scrolled-3"] {
                    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                    attach(app, "iphone-cp30-\(name)-\(appearance)-\(suffix)")
                }
                app.terminate()
            }
        }
    }

    /// CP-26 round 23: Home top for each pinned sky phase (morning/day are
    /// the pale skies where white text was hard to read), light and dark.
    func testHomeSkyPhaseCaptures() {
        for phase in ["morning", "day", "evening", "night"] {
            for appearance in ["light", "dark"] {
                let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", appearance, "-SeedSkyPhase", phase])
                RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                dismissSystemAlerts(wait: 3)
                dismissAppAlerts(app, wait: 3)
                RunLoop.current.run(until: Date().addingTimeInterval(1.0))
                dismissAppAlerts(app, wait: 0)
                attach(app, "iphone-r23-home-\(phase)-\(appearance)")
                app.terminate()
            }
        }
        let ax = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light", "-SeedSkyPhase", "morning", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        dismissSystemAlerts(wait: 3)
        dismissAppAlerts(ax, wait: 3)
        attach(ax, "iphone-r23-home-morning-light-ax")
        ax.terminate()
    }

    /// CP-26 round 11: Home in dark mode, and the Kids tab (light and dark,
    /// top plus two swipes) to check the order (Latest, Today so far, then
    /// the supply cards) and that no blank gap sits between the cards.
    func testKidsTabAndDarkHomeCaptures() {
        let dark = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "dark"])
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        dismissSystemAlerts(wait: 3)
        dismissAppAlerts(dark, wait: 3)
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        attach(dark, "iphone-home-review-dark-top")
        dark.terminate()

        for appearance in ["light", "dark"] {
            let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", appearance])
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            dismissSystemAlerts(wait: 3)
            dismissAppAlerts(app, wait: 3)
            let tab = ScenarioUI.element(app, "tab-kids")
            XCTAssertTrue(tab.waitForExistence(timeout: 10), "tab-kids missing")
            tab.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            dismissAppAlerts(app, wait: 0)
            attach(app, "iphone-kids-\(appearance)-top")
            let today = app.staticTexts["Today so far"]
            let formula = app.staticTexts["Formula supply"]
            if today.exists, formula.exists {
                XCTAssertLessThan(today.frame.minY, formula.frame.minY, "Today so far should sit above the supply cards")
            }
            let scroll = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
            if scroll.exists {
                for page in 1...2 {
                    scroll.swipeUp(velocity: .slow)
                    RunLoop.current.run(until: Date().addingTimeInterval(1.2))
                    attach(app, "iphone-kids-\(appearance)-scrolled-\(page)")
                }
            }
            app.terminate()
        }
    }

    /// CP-26 round 14: the Kids tab in Ben's real state (`-SeedStaleKids`):
    /// last feed ~19 days ago, no nap-window estimate, both supply cards
    /// unset. Captures the top and two swipes so the spacing between the
    /// supply cards, "Today so far" and Handoff can be checked.
    func testKidsStaleStateCaptures() {
        let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light", "-SeedStaleKids"])
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        dismissSystemAlerts(wait: 3)
        dismissAppAlerts(app, wait: 3)
        let tab = ScenarioUI.element(app, "tab-kids")
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "tab-kids missing")
        tab.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        dismissAppAlerts(app, wait: 0)
        attach(app, "iphone-kids-stale-top")
        let scroll = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        if scroll.exists {
            for page in 1...3 {
                scroll.swipeUp(velocity: .slow)
                RunLoop.current.run(until: Date().addingTimeInterval(1.2))
                attach(app, "iphone-kids-stale-scrolled-\(page)")
            }
        }
    }

    func testSettingsFeedbackRow() {
        let app = launchQA(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])
        ScenarioUI.openSettings(app)
        ScenarioUI.revealAndTap(app, "nav-about", label: "About")
        let row = ScenarioUI.element(app, "settings-send-feedback")
        XCTAssertTrue(row.waitForExistence(timeout: 6), "No Send feedback row found in Settings > About")
        attach(app, "iphone-settings-feedback-row")
    }
}
