import XCTest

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
        let app = ScenarioUI.launch(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])
        for (orientation, label) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orientation
            pause(1.2)
            let window = app.windows.firstMatch.frame
            XCTAssertEqual(window.width > window.height, label == "landscape", "Window did not rotate to \(label)")
            for tab in tabs {
                ScenarioUI.tap(app, tab.id)
                pause(0.9)
                assertTabBarFits(app, label: "\(tab.name) \(label)")
                let report = inspect(app)
                XCTAssertGreaterThanOrEqual(report.visibleLabels, 5, "\(tab.name) looks blank in \(label)")
                attach(app, "ipad-\(label)-\(tab.name)")
                attachNote("ipad-\(label)-\(tab.name)-clipping", report.summary)
            }
        }
    }

    func testTabBarIsCappedAndCenteredOnIPad() {
        let app = ScenarioUI.launch(self, scenario: "oneBaby")
        let window = app.windows.firstMatch.frame
        let home = ScenarioUI.element(app, "tab-home").frame
        let ask = ScenarioUI.element(app, "tab-ask").frame
        let barWidth = ask.maxX - home.minX
        XCTAssertLessThanOrEqual(barWidth, 600, "Floating tab bar should not stretch across the iPad")
        let leftGap = home.minX - window.minX
        let rightGap = window.maxX - ask.maxX
        XCTAssertEqual(leftGap, rightGap, accuracy: 40, "Tab bar should be centered")
    }

    // MARK: - Sheets

    func testSheetsPresentAndDismissAtIPadWidth() {
        let app = ScenarioUI.launch(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])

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
        let free = ScenarioUI.launch(self, scenario: "oneBaby", extra: ["-SeedForceFreeTier"])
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
        let app = ScenarioUI.launch(self, scenario: "newbornAndToddler")

        // Groceries: add an item with the keyboard, see it appear.
        ScenarioUI.tap(app, "tab-groceries")
        let groceryField = ScenarioUI.element(app, "grocery-add-field")
        XCTAssertTrue(groceryField.waitForExistence(timeout: 8), "Grocery add field missing on iPad")
        XCTAssertLessThanOrEqual(groceryField.frame.width, 720, "Grocery add field should stay in the readable column")
        groceryField.tap()
        groceryField.typeText("Pad pears\n")
        let pears = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Pad pears")).firstMatch
        XCTAssertTrue(pears.waitForExistence(timeout: 6), "Added grocery should appear on iPad")
        attach(app, "ipad-flow-groceries-added")

        // To-Dos: add a to-do.
        ScenarioUI.tap(app, "tab-todos")
        let todoField = ScenarioUI.element(app, "todo-add-field")
        XCTAssertTrue(todoField.waitForExistence(timeout: 8), "To-do add field missing on iPad")
        todoField.tap()
        todoField.typeText("Pad paperwork\n")
        let todo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Pad paperwork")).firstMatch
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
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists { back.tap() }
        pause(0.6)
        scrollSettingsToFeedbackAndAttach(app)
    }

    // MARK: - Narrow window (Split View / Slide Over approximation)

    func testNarrowColumnKeepsTheAppUsable() {
        for width in [320, 375] {
            let app = ScenarioUI.launch(self, scenario: "appStore", extra: ["-SeedAppearance", "light", "-SeedNarrowWidth", "\(width)"])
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
        let app = ScenarioUI.launch(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])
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
        let attachment = XCTAttachment(screenshot: app.screenshot())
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

    /// Settings, scrolled down until the feedback row (if the build has one)
    /// is on screen, so the screenshot shows it.
    private func scrollSettingsToFeedbackAndAttach(_ app: XCUIApplication) {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", "feedback")
        let row = app.descendants(matching: .any).matching(predicate).firstMatch
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 10 {
            app.swipeUp()
            swipes += 1
        }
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
            let app = ScenarioUI.launch(self, scenario: "appStore", extra: ["-SeedAppearance", appearance] + extra)
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            attach(app, "iphone-home-greeting-\(label)")
            app.terminate()
        }
    }

    func testSettingsFeedbackRow() {
        let app = ScenarioUI.launch(self, scenario: "appStore", extra: ["-SeedAppearance", "light"])
        ScenarioUI.openSettings(app)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "feedback")).firstMatch
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(row.exists, "No Send feedback row found in Settings")
        attach(app, "iphone-settings-feedback-row")
    }
}
