import XCTest

/// Drives BrightDoor through every demo scenario (`DemoSeed`, app-target
/// only, DEBUG-only) and writes PNG screenshots to `SCREENSHOT_DIR` so
/// Codemagic's `ui-screenshots` workflow can be reviewed visually without a
/// Mac. Never asserts on pixel content — a missing control fails the test
/// with a clear message (so CI shows which screen broke) rather than
/// silently producing a blank image.
final class ScreenshotTests: XCTestCase {
    enum CaptureMode: String {
        case light
        case dark
        case night
        case xl
    }

    override func setUpWithError() throws {
        continueAfterFailure = true
        // System alerts (location/notifications permission) live in
        // SpringBoard, a different process XCUITest only reaches through an
        // interruption monitor — without this, a permission prompt could
        // sit on screen covering every screenshot taken after it.
        addUIInterruptionMonitor(withDescription: "System permission alert") { alert in
            let candidateTitles = ["Allow", "Allow While Using App", "Allow Once", "OK", "Don't Allow", "Keep Only While Using App"]
            for title in candidateTitles where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    // MARK: - Scenario/mode test methods

    /// Full tab walk — large phone only. Other scenarios, dark, and the
    /// SE were duplicate launches that pushed ui8 to ~100 minutes.
    func testFourKidsLight() throws { try run(scenario: "fourKids", mode: .light) }

    func testFourKidsOpenScreensLight() throws {
        try captureOpenScreens(scenario: "fourKids", mode: .light, screens: [
            "growth", "milestones", "memories", "log-feed", "settings", "tour"
        ])
    }

    func testFourKidsTourDark() throws {
        try captureOpenScreens(scenario: "fourKids", mode: .dark, screens: ["tour"])
    }

    func testFourKidsTourNight() throws {
        try captureOpenScreens(scenario: "fourKids", mode: .night, screens: ["tour"])
    }

    /// XL only needs 4–5 key screens, not another full tab walk.
    func testFourKidsDynamicTypeXL() throws {
        try runKeyScreens(scenario: "fourKids", mode: .xl, screens: [
            "home", "kids-switcher", "todos", "kids", "log-feed"
        ])
    }

    /// Compact SE pass: fourKids Home, switcher, To-Dos, Kids, one log,
    /// plus the tour. The script runs only this method on the small phone.
    func testKeyScreensSE() throws {
        let device = deviceTag()
        if isLargePhone(device) {
            throw XCTSkip("SE key screens only run on the small phone (device under test: \(device))")
        }
        try runKeyScreens(scenario: "fourKids", mode: .light, screens: [
            "home", "kids-switcher", "todos", "kids", "log-feed"
        ])
        try captureOpenScreens(scenario: "fourKids", mode: .light, screens: ["tour"])
    }

    // MARK: - Driver

    /// Launches fresh (so `DemoSeed` always re-applies), sets the requested
    /// appearance, and captures every required screen. `.night` and `.xl`
    /// only make sense on one device (the large phone per the task spec);
    /// on any other device they skip rather than fail.
    private func run(scenario: String, mode: CaptureMode) throws {
        let device = deviceTag()
        if !isLargePhone(device) {
            throw XCTSkip("Full tab walks only run on the large phone (device under test: \(device))")
        }
        // SCREENSHOT_DIR is forwarded by xcodebuild only when prefixed with
        // TEST_RUNNER_, and even then the UI-test runner is an iOS process
        // that often cannot write to a host path. Attachments are the
        // reliable store; a writable SCREENSHOT_DIR is a best-effort extra.
        let screenshotDir = screenshotDirectory()

        // Set before `app.launch()`, not after — the simulator applies this
        // asynchronously, and setting it only after the process is already
        // running left a window where the app's first paint (and anything
        // `DemoSeed` seeds synchronously at launch) still read the previous
        // test's appearance. `-SeedAppearance` below is the more reliable
        // half of the fix (it drives `.preferredColorScheme` directly inside
        // the app rather than depending on this propagating in time), but
        // this still needs to be right for system chrome (status bar, alerts).
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = (mode == .dark || mode == .night) ? .dark : .light
        }

        let app = XCUIApplication()
        app.terminate()
        var launchArguments = ["-SeedScenario", scenario]
        if mode == .night {
            launchArguments += ["-SeedNightMode", "on"]
        } else {
            launchArguments += ["-SeedAppearance", mode == .dark ? "dark" : "light"]
        }
        if mode == .xl {
            launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launchArguments = launchArguments
        app.launchEnvironment = ["SCREENSHOT_DEVICE": device]
        app.launch()

        captureAllScreens(app: app, scenario: scenario, device: device, mode: mode.rawValue, dir: screenshotDir, isEmptyFamily: scenario == "emptyFamily")
        app.terminate()
    }

    /// One launch, then only the named key screens (Home, switcher, To-Dos,
    /// Kids, a log sheet). Used for the SE and XL passes.
    private func runKeyScreens(scenario: String, mode: CaptureMode, screens: [String]) throws {
        let device = deviceTag()
        if (mode == .night || mode == .xl), !isLargePhone(device) {
            throw XCTSkip("\(mode.rawValue) pass only runs on the large phone (device under test: \(device))")
        }
        let screenshotDir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = (mode == .dark || mode == .night) ? .dark : .light
        }
        let app = XCUIApplication()
        app.terminate()
        var launchArguments = ["-SeedScenario", scenario]
        if mode == .night {
            launchArguments += ["-SeedNightMode", "on"]
        } else {
            launchArguments += ["-SeedAppearance", mode == .dark ? "dark" : "light"]
        }
        if mode == .xl {
            launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        }
        app.launchArguments = launchArguments
        app.launchEnvironment = ["SCREENSHOT_DEVICE": device]
        app.launch()

        dismissAlertsIfNeeded(app)
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 15), "tab-home never appeared for \(scenario)/\(mode.rawValue) key screens")
        let save = makeSaver(app: app, scenario: scenario, device: device, mode: mode.rawValue, dir: screenshotDir)
        for name in screens {
            switch name {
            case "home":
                tapTab(app, "tab-home")
                save("home")
            case "todos":
                tapTab(app, "tab-todos")
                save("todos")
            case "kids", "kids-switcher":
                tapTab(app, "tab-kids")
                if name == "kids" { save("kids") }
                let switcher = element(app, "kid-switcher")
                if switcher.waitForExistence(timeout: 5) {
                    save("kids-switcher")
                } else if name == "kids-switcher" {
                    XCTFail("kid-switcher not found")
                }
            case "log-feed", "log-sleep", "log-diaper":
                tapTab(app, "tab-kids")
                captureLogTile(app: app, identifier: name, screenshotName: name, save: save)
            default:
                XCTFail("Unsupported key screen \(name)")
            }
        }
        app.terminate()
    }

    /// Launches a scenario directly onto a named screen (`-SeedOpenScreen`)
    /// so Growth, the tour, the paywall, and log sheets do not depend on
    /// swiping a Kids list to a disclosure row.
    private func captureOpenScreens(scenario: String, mode: CaptureMode, screens: [String]) throws {
        let device = deviceTag()
        if (mode == .night || mode == .xl), !isLargePhone(device) {
            throw XCTSkip("\(mode.rawValue) pass only runs on the large phone (device under test: \(device))")
        }
        let screenshotDir = screenshotDirectory()
        if #available(iOS 17.0, *) {
            XCUIDevice.shared.appearance = (mode == .dark || mode == .night) ? .dark : .light
        }
        for screen in screens {
            let app = XCUIApplication()
            app.terminate()
            var launchArguments = ["-SeedScenario", scenario, "-SeedOpenScreen", screen]
            if mode == .night {
                launchArguments += ["-SeedNightMode", "on"]
            } else {
                launchArguments += ["-SeedAppearance", mode == .dark ? "dark" : "light"]
            }
            app.launchArguments = launchArguments
            app.launchEnvironment = ["SCREENSHOT_DEVICE": device]
            app.launch()

            let save = makeSaver(app: app, scenario: scenario, device: device, mode: mode.rawValue, dir: screenshotDir)
            if screen == "tour" {
                captureTour(app: app, save: save)
            } else {
                _ = app.descendants(matching: .any).firstMatch.waitForExistence(timeout: 8)
                save(screen)
            }
            app.terminate()
        }
    }

    private func captureTour(app: XCUIApplication, save: (String) -> Void) {
        let tour = app.descendants(matching: .any).matching(identifier: "app-tour").firstMatch
        XCTAssertTrue(tour.waitForExistence(timeout: 10), "app tour did not appear")
        for index in 0..<2 {
            _ = app.descendants(matching: .any).matching(identifier: "tour-card-\(index)").firstMatch.waitForExistence(timeout: 5)
            save("tour-\(index + 1)")
            if index < 1 {
                let next = app.descendants(matching: .any).matching(identifier: "tour-next").firstMatch
                if next.waitForExistence(timeout: 3) {
                    next.tap()
                } else {
                    app.swipeLeft()
                }
            }
        }
        // "Show me around" (still id `tour-done`) starts the coach marks
        // overlay rather than dismissing the tour outright; captured
        // screens only cover the selling cards above, so just leave it be.
        let done = app.descendants(matching: .any).matching(identifier: "tour-done").firstMatch
        if done.waitForExistence(timeout: 3) {
            done.tap()
        }
    }

    private func isLargePhone(_ device: String) -> Bool {
        !device.lowercased().contains("se")
    }

    /// Stable label used in screenshot filenames. Prefers `SCREENSHOT_DEVICE`
    /// (injected via `TEST_RUNNER_SCREENSHOT_DEVICE`) so the SE pass stays
    /// tagged `iphone-se` even when the actual simulator is an "e" model.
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
        // The runner may not be allowed to write to a host path. Probe now
        // so `save` can skip the file write and still rely on attachments.
        let probe = url.appendingPathComponent(".writable-probe")
        if (try? Data().write(to: probe)) == nil { return nil }
        try? FileManager.default.removeItem(at: probe)
        return url
    }

    // MARK: - Screen capture

    /// Walks every tab, the Kids sub-screens, Settings, and Ask, saving one
    /// PNG per screen named `<scenario>__<device>__<mode>__<screen>.png`.
    /// `isEmptyFamily` skips per-kid and log-sheet screens that don't exist
    /// when there are no kids.
    private func makeSaver(app: XCUIApplication, scenario: String, device: String, mode: String, dir: URL?) -> (String) -> Void {
        { name in
            let screenshot = app.screenshot()
            let filename = "\(scenario)__\(device)__\(mode)__\(name).png"
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = filename
            attachment.lifetime = .keepAlways
            self.add(attachment)
            if let dir {
                let url = dir.appendingPathComponent(filename)
                do {
                    try screenshot.pngRepresentation.write(to: url)
                } catch {
                    // Host-path writes are best-effort; the attachment is
                    // extracted from the xcresult after the test run.
                    NSLog("Screenshot file write skipped for \(filename): \(error)")
                }
            }
        }
    }

    private func captureAllScreens(app: XCUIApplication, scenario: String, device: String, mode: String, dir: URL?, isEmptyFamily: Bool) {
        let save = makeSaver(app: app, scenario: scenario, device: device, mode: mode, dir: dir)

        dismissAlertsIfNeeded(app)
        guard element(app, "tab-home").waitForExistence(timeout: 15) else {
            XCTFail("tab-home never appeared for \(scenario)/\(mode)")
            return
        }

        save("home")

        tapTab(app, "tab-groceries")
        save("groceries")

        tapTab(app, "tab-todos")
        save("todos")

        tapTab(app, "tab-schedule")
        save("schedule")

        tapTab(app, "tab-kids")
        save("kids")

        if !isEmptyFamily {
            captureKidsSubscreens(app: app, save: save)
        }

        tapTab(app, "tab-home")
        openSettings(app: app)
        save("settings")
        closeSettings(app: app)

        let askTab = element(app, "tab-ask")
        if askTab.waitForExistence(timeout: 5) {
            askTab.tap()
            _ = app.scrollViews.firstMatch.waitForExistence(timeout: 5)
            dismissAlertsIfNeeded(app)
            save("ask")
            closeAskSheet(app: app)
        } else {
            XCTFail("tab-ask not found for \(scenario)/\(mode)")
        }
    }

    /// Kid switcher, each kid (discovered from the switcher's own segments
    /// rather than hard-coded, so this tracks whatever `DemoSeedBuilder`
    /// actually names each kid), growth/milestones/memories, and the three
    /// quick-log tiles.
    private func captureKidsSubscreens(app: XCUIApplication, save: (String) -> Void) {
        let switcher = element(app, "kid-switcher")
        if switcher.waitForExistence(timeout: 3) {
            save("kids-switcher")
            let segments = switcher.buttons
            let count = segments.count
            for index in 0..<count {
                let segment = segments.element(boundBy: index)
                let label = segment.label
                guard segment.exists else { continue }
                segment.tap()
                save("kids-\(sanitize(label))")
            }
        }
        // A single-kid family has no switcher (by design — see JackView);
        // "kids" already captured that kid's default view above.
        //
        // Log tiles first, while they are still on first paint — scrolling
        // down to Growth previously hid them under the tab bar and the
        // later `log-feed` lookup failed. Growth / Milestones / Memories /
        // log sheets / the tour are captured by `testFourKidsOpenScreens`
        // via `-SeedOpenScreen`, which does not depend on swipes.

        captureLogTile(app: app, identifier: "log-feed", screenshotName: "log-feed", save: save)
        captureLogTile(app: app, identifier: "log-sleep", screenshotName: "log-sleep", save: save)
        captureLogTile(app: app, identifier: "log-diaper", screenshotName: "log-diaper", save: save)
    }

    /// `nav-growth`/`nav-milestones`/`nav-memories` live inside a collapsed
    /// `DisclosureGroup` (collapsed by default), so it has to be expanded
    /// before the row exists in the accessibility tree. Checks whether the
    /// row it's expected to reveal already exists rather than guessing the
    /// disclosure's own expand/collapse state, so this is a no-op once
    /// expanded (e.g. the second call for the same group, after popping
    /// back from its first row).
    ///
    /// Both groups sit below the fold on every scenario, and SwiftUI's
    /// `List` only instantiates rows near the visible area — `waitForExistence`
    /// alone just timed out without ever scrolling, so Growth/Milestones/
    /// Memories were never captured. Scrolling first until the disclosure
    /// actually exists in the accessibility tree fixes that.
    private func expandDisclosureIfNeeded(_ app: XCUIApplication, disclosureIdentifier: String, revealsIdentifier: String) {
        guard !element(app, revealsIdentifier).exists else { return }
        let disclosure = element(app, disclosureIdentifier)
        scrollKidsListUntilVisible(app, element: disclosure)
        guard disclosure.waitForExistence(timeout: 5) else { return }
        disclosure.tap()
    }

    /// Swipes the Kids tab's own list up until `target` exists in the
    /// accessibility tree, or `maxSwipes` is exhausted — a bounded loop
    /// rather than an indefinite one so a genuinely missing element still
    /// fails fast via the caller's own `waitForExistence` check.
    private func scrollKidsListUntilVisible(_ app: XCUIApplication, element target: XCUIElement, maxSwipes: Int = 8) {
        var attempts = 0
        while !target.exists && attempts < maxSwipes {
            app.swipeUp()
            attempts += 1
        }
    }

    private func tapNavRowAndCapture(app: XCUIApplication, identifier: String, screenshotName: String, save: (String) -> Void) {
        let row = element(app, identifier)
        scrollKidsListUntilVisible(app, element: row)
        guard row.waitForExistence(timeout: 5) else {
            XCTFail("\(identifier) not found")
            return
        }
        row.tap()
        save(screenshotName)
        popBack(app: app)
    }

    /// Taps the tile, gives any sheet/dialog it opens a moment to animate
    /// in, screenshots, then dismisses. `log-sleep` opens nothing (it logs
    /// immediately) — dismissal is then a no-op, which is fine.
    private func captureLogTile(app: XCUIApplication, identifier: String, screenshotName: String, save: (String) -> Void) {
        let tile = element(app, identifier)
        guard tile.waitForExistence(timeout: 5) else {
            XCTFail("\(identifier) not found")
            return
        }
        tile.tap()
        _ = app.sheets.firstMatch.waitForExistence(timeout: 2)
        dismissAlertsIfNeeded(app)
        save(screenshotName)
        dismissPresentedIfNeeded(app: app)
    }

    // MARK: - Navigation helpers

    private func tapTab(_ app: XCUIApplication, _ identifier: String) {
        let tab = element(app, identifier)
        guard tab.waitForExistence(timeout: 10) else {
            XCTFail("\(identifier) not found")
            return
        }
        tab.tap()
        dismissAlertsIfNeeded(app)
    }

    /// Finds an element by `accessibilityIdentifier` regardless of its
    /// underlying type (`Button`, segmented-control segment, table row) —
    /// SwiftUI maps the same identifier to different `XCUIElement` types
    /// depending on the control, so matching `.any` is more robust than
    /// guessing (`app.buttons[...]`) for every call site.
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func popBack(app: XCUIApplication) {
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        if backButton.waitForExistence(timeout: 3) {
            backButton.tap()
        }
        // The pop animation and the Kids list's own re-layout need a beat
        // to settle before the next disclosure-group scroll/tap runs —
        // scrolling mid-transition could land on an offset that doesn't
        // contain the next target row before `scrollKidsListUntilVisible`'s
        // swipe budget runs out.
        Thread.sleep(forTimeInterval: 0.4)
    }

    /// Opens Settings from Home's "⋯" ("More") toolbar menu.
    private func openSettings(app: XCUIApplication) {
        let moreButton = app.buttons["More"].firstMatch
        if moreButton.waitForExistence(timeout: 5) {
            moreButton.tap()
        }
        let settingsItem = app.buttons["Settings"].firstMatch
        if settingsItem.waitForExistence(timeout: 3) {
            settingsItem.tap()
        } else {
            let fallback = element(app, "nav-settings")
            if fallback.waitForExistence(timeout: 3) {
                fallback.tap()
            }
        }
    }

    private func closeSettings(app: XCUIApplication) {
        if app.buttons["Done"].waitForExistence(timeout: 3) {
            app.buttons["Done"].tap()
        }
    }

    /// Ask has no close button in its own toolbar — it's a plain
    /// `.sheet` without `.interactiveDismissDisabled()`, so a swipe down
    /// dismisses it the same way a user would.
    private func closeAskSheet(app: XCUIApplication) {
        app.swipeDown()
    }

    private func dismissPresentedIfNeeded(app: XCUIApplication) {
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
            return
        }
        if app.navigationBars.buttons["Cancel"].exists {
            app.navigationBars.buttons["Cancel"].tap()
            return
        }
        if app.sheets.firstMatch.exists, app.sheets.buttons.count > 0 {
            app.sheets.buttons.element(boundBy: app.sheets.buttons.count - 1).tap()
        }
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

    /// Any disallowed scalar (emoji, punctuation, whitespace) collapses to a
    /// single `-`, not one dash per scalar — "🌟 Nova" used to turn into
    /// "kids---Nova" (the emoji and the space each contributing their own
    /// dash on top of the "kids-" prefix) because consecutive replacements
    /// were never collapsed. Leading/trailing dashes are trimmed too, so a
    /// name that's *only* an emoji doesn't leave a bare "kids-" behind.
    private func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        var joined = String(cleaned)
        while joined.contains("--") {
            joined = joined.replacingOccurrences(of: "--", with: "-")
        }
        joined = joined.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return joined.isEmpty ? "kid" : joined
    }
}
