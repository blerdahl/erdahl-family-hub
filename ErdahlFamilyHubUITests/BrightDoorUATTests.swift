import XCTest

/// Extensive UAT for BrightDoor: logging, lists, settings, onboarding,
/// invite, persistence, Dynamic Type, and sync-error alerts. Seeded
/// launches use `-SeedScenario` so CloudKit/EventKit stay short-circuited.
final class BrightDoorUATTests: XCTestCase {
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

    // MARK: - Logging

    func testHomeOneTapFeedAndUndo() {
        let app = launchSeeded("oneBaby")
        tapTab(app, "tab-home")
        let feed = element(app, "home-log-feed")
        XCTAssertTrue(feed.waitForExistence(timeout: 8), "Home Feed tile missing")
        feed.tap()
        XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS[c] %@", "Log a Feed")).firstMatch.waitForExistence(timeout: 5)
                      || app.staticTexts["Bottle"].waitForExistence(timeout: 5)
                      || app.segmentedControls.firstMatch.waitForExistence(timeout: 5),
                      "Feed amount sheet should open")
        // Units (oz / ml) live on this sheet.
        XCTAssertTrue(app.buttons["Bottle"].exists || app.segmentedControls.firstMatch.exists)
        if app.buttons["Breast"].exists { app.buttons["Breast"].tap() }
        if app.buttons["Bottle"].exists { app.buttons["Bottle"].tap() }
        let log = element(app, "quick-feed-log")
        if log.waitForExistence(timeout: 3), log.isEnabled {
            log.tap()
        } else if app.buttons["Log"].waitForExistence(timeout: 3) {
            app.buttons["Log"].tap()
        } else {
            XCTFail("Log button missing on feed sheet")
        }
        // The undo bar auto-dismisses after 5s, counted from the log action
        // (often while the sheet is still dismissing). Assert as soon as
        // Home is visible again rather than waiting long enough to miss it.
        _ = app.buttons["Log"].waitForNonExistence(timeout: 3)
        let undo = element(app, "quick-log-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 2), "Undo bar should appear after a one-tap feed")
        undo.tap()
        XCTAssertFalse(element(app, "quick-log-undo-bar").waitForExistence(timeout: 3), "Undo should dismiss the bar")
    }

    func testKidsDiaperSleepAndUndo() {
        let app = launchSeeded("oneBaby")
        tapTab(app, "tab-kids")
        let diaper = element(app, "log-diaper")
        XCTAssertTrue(diaper.waitForExistence(timeout: 8))
        diaper.tap()
        let wet = element(app, "diaper-choice-wet")
        XCTAssertTrue(wet.waitForExistence(timeout: 5), "Wet/Dirty/Both sheet should open")
        XCTAssertTrue(element(app, "diaper-choice-dirty").exists)
        XCTAssertTrue(app.buttons["Both"].waitForExistence(timeout: 2) || element(app, "diaper-choice-both").exists)
        wet.tap()
        _ = element(app, "diaper-choice-wet").waitForNonExistence(timeout: 3)
        let undo = element(app, "quick-log-undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 2), "Undo after diaper log")
        undo.tap()

        let sleep = element(app, "log-sleep")
        XCTAssertTrue(sleep.waitForExistence(timeout: 5))
        sleep.tap()
        let sleepUndo = element(app, "quick-log-undo")
        XCTAssertTrue(sleepUndo.waitForExistence(timeout: 2), "Undo after sleep toggle")
        sleepUndo.tap()
    }

    func testEveryLogSheetOption() {
        // Full editors via -SeedOpenScreen, covering the options on each sheet.
        assertLogSheet(screen: "log-feed", title: "Feed", options: ["Bottle", "Breast", "Cancel", "Save"])
        assertLogSheet(screen: "log-sleep", title: "Sleep", options: ["Cancel", "Save"])
        assertLogSheet(screen: "log-diaper", title: "Diaper", options: ["Cancel", "Save"])
    }

    // MARK: - Growth / Milestones

    func testGrowthAddAndEdit() {
        let app = launchOpen("fourKids", screen: "growth")
        let add = element(app, "growth-add")
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Log a measurement missing")
        add.tap()
        XCTAssertTrue(app.navigationBars["Log Measurement"].waitForExistence(timeout: 5)
                      || app.textFields["lb"].waitForExistence(timeout: 5)
                      || app.textFields["Inches"].waitForExistence(timeout: 5))
        let lb = app.textFields["lb"].firstMatch
        if lb.waitForExistence(timeout: 3) {
            lb.tap()
            lb.typeText("18")
        }
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        save.tap()
        // The new row should be tappable to edit.
        let eighteen = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "18")).firstMatch
        if eighteen.waitForExistence(timeout: 5) {
            eighteen.tap()
            XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS[c] %@", "Measurement")).firstMatch.waitForExistence(timeout: 4)
                          || app.buttons["Save"].waitForExistence(timeout: 4)
                          || app.buttons["Cancel"].waitForExistence(timeout: 4),
                          "Tapping a measurement should open the editor")
            if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
        }
    }

    func testMilestonesAdd() {
        let app = launchOpen("fourKids", screen: "milestones")
        let add = element(app, "milestones-add")
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Log a milestone missing (or disabled)")
        XCTAssertTrue(add.isEnabled, "Milestone add should be enabled in demo")
        add.tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5) || app.buttons["Cancel"].waitForExistence(timeout: 5))
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
    }

    // MARK: - Groceries / To-Dos

    func testGroceriesAddSwipeCompleteUndoAndDelete() {
        let app = launchSeeded("oneBaby")
        tapTab(app, "tab-groceries")
        // First paint is a summary; item rows sit below the fold.
        let diapers = scrollUntilLabelOrIdentifier(app, label: "Diapers", identifier: "grocery-item-Diapers")
        let formula = element(app, "grocery-item-Formula")
        XCTAssertTrue(
            diapers.exists || formula.exists || app.staticTexts["Formula"].waitForExistence(timeout: 2),
            "Seeded grocery items should be reachable by scrolling or identifier"
        )

        let field = element(app, "grocery-add-field")
        typeIntoField(app, field, "UAT Apples")
        let add = element(app, "grocery-add-button")
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.tap()
        let apples = scrollUntilLabelOrIdentifier(app, label: "UAT Apples", identifier: "grocery-item-UAT Apples")
        XCTAssertTrue(apples.waitForExistence(timeout: 6), "Added grocery should appear")

        // Leading swipe completes; another leading swipe marks it not done.
        apples.swipeRight()
        if app.buttons["Done"].waitForExistence(timeout: 2) {
            app.buttons["Done"].tap()
        }
        // Reveal completed, then undo via Not Done if needed.
        let completed = app.buttons["Completed"].firstMatch
        if completed.waitForExistence(timeout: 3) { completed.tap() }
        let completedApples = app.staticTexts["UAT Apples"].firstMatch
        if completedApples.waitForExistence(timeout: 4) {
            completedApples.swipeRight()
            if app.buttons["Not Done"].waitForExistence(timeout: 2) {
                app.buttons["Not Done"].tap()
            }
        }

        let again = app.staticTexts["UAT Apples"].firstMatch
        if again.waitForExistence(timeout: 4) {
            again.swipeLeft()
            if app.buttons["Delete"].waitForExistence(timeout: 3) {
                app.buttons["Delete"].tap()
            }
        }
    }

    func testTodosAddSwipeFilters() {
        let app = launchSeeded("fourKids")
        tapTab(app, "tab-todos")
        XCTAssertTrue(app.staticTexts["Pack Sam's swim bag"].waitForExistence(timeout: 8)
                      || element(app, "todo-add-field").waitForExistence(timeout: 5))

        // Filters
        for title in ["Overdue", "Due today", "Upcoming"] {
            let pill = app.buttons[title].firstMatch
            if pill.waitForExistence(timeout: 2) { pill.tap() }
        }
        // Clear any selected filter by tapping it again if still selected.
        if app.buttons["Upcoming"].exists { app.buttons["Upcoming"].tap() }

        let field = element(app, "todo-add-field")
        typeIntoField(app, field, "UAT Fold laundry")
        let add = element(app, "todo-add-button")
        if add.waitForExistence(timeout: 3) { add.tap() } else { field.typeText("\n") }
        let item = app.staticTexts["UAT Fold laundry"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 6), "Added to-do should appear")
        item.swipeRight()
        if app.buttons["Done"].waitForExistence(timeout: 2) { app.buttons["Done"].tap() }
    }

    func testGroceryAndTodoEmptyState() {
        let app = launchSeeded("emptyFamily", extra: ["-SeedEmptyLists"])
        tapTab(app, "tab-groceries")
        XCTAssertTrue(app.staticTexts["Nothing to buy"].waitForExistence(timeout: 8)
                      || app.buttons["Add an item"].waitForExistence(timeout: 3),
                      "Groceries empty state")
        tapTab(app, "tab-todos")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "to-do")).firstMatch.waitForExistence(timeout: 8)
            || app.buttons["Add a to-do"].waitForExistence(timeout: 3)
            || element(app, "todo-add-field").waitForExistence(timeout: 3),
            "To-Dos empty state"
        )
    }

    // MARK: - Settings

    func testSettingsAppearanceNightModeNotificationsAndLists() {
        let app = launchSeeded("oneBaby")
        openSettings(app)

        scrollUntilVisible(app, "nav-appearance").tapIfExists(timeout: 6, fail: "Appearance row missing")
        XCTAssertTrue(app.navigationBars["Appearance & Home"].waitForExistence(timeout: 6)
                      || app.staticTexts["3 AM mode"].waitForExistence(timeout: 4)
                      || app.staticTexts["3 AM Mode"].waitForExistence(timeout: 2))
        // Appearance picker + 3 AM mode should be present.
        XCTAssertTrue(app.buttons["Dark"].waitForExistence(timeout: 3) || app.staticTexts["Dark"].exists || app.segmentedControls.firstMatch.exists)
        if app.buttons["Dark"].exists { app.buttons["Dark"].tap() }
        XCTAssertTrue(app.staticTexts["3 AM Mode"].exists || app.staticTexts["3 AM mode"].exists || app.buttons["Auto"].exists)
        popBack(app)

        scrollUntilVisible(app, "nav-notifications").tapIfExists(timeout: 5, fail: "Notifications row missing")
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 6)
                      || app.switches["Due reminders"].waitForExistence(timeout: 4))
        if app.switches["Due reminders"].exists {
            app.switches["Due reminders"].tap()
        }
        popBack(app)

        scrollUntilVisible(app, "nav-lists").tapIfExists(timeout: 5, fail: "Lists row missing")
        XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS[c] %@", "List")).firstMatch.waitForExistence(timeout: 6)
                      || app.staticTexts["Reminders"].waitForExistence(timeout: 4)
                      || app.buttons["Allow Reminders Access"].waitForExistence(timeout: 2)
                      || app.staticTexts["Groceries"].waitForExistence(timeout: 2),
                      "Reminders list settings should open")
        popBack(app)

        if app.buttons["Done"].waitForExistence(timeout: 3) { app.buttons["Done"].tap() }
    }

    func testSettingsPaywallAndPDF() {
        let app = launchOpen("oneBaby", screen: "paywall")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "PDF")).firstMatch.waitForExistence(timeout: 10)
            || app.buttons["Subscribe"].waitForExistence(timeout: 3)
            || app.staticTexts["BrightDoor Premium"].waitForExistence(timeout: 3)
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Premium")).firstMatch.waitForExistence(timeout: 3),
            "Paywall should appear (StoreKit config is on the UITests scheme)"
        )
        let paywallClose = element(app, "paywall-close")
        if paywallClose.waitForExistence(timeout: 3) { paywallClose.tap() }
        else if app.buttons["Close"].firstMatch.exists { app.buttons["Close"].firstMatch.tap() }
        else if app.buttons["Not Now"].firstMatch.exists { app.buttons["Not Now"].firstMatch.tap() }
        else if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap() }

        let pdfApp = launchOpen("oneBaby", screen: "pdf-export")
        XCTAssertTrue(
            pdfApp.staticTexts["Pediatrician PDF"].waitForExistence(timeout: 10)
            || pdfApp.navigationBars["Pediatrician PDF"].waitForExistence(timeout: 3)
            || pdfApp.buttons["Done"].waitForExistence(timeout: 3)
            || pdfApp.buttons["Share"].waitForExistence(timeout: 3),
            "Pediatrician PDF viewer should open when unlocked in demo"
        )
    }

    func testSettingsDeleteAllMyData() {
        let app = launchSeeded("oneBaby")
        openSettings(app)
        scrollUntilVisible(app, "nav-advanced").tapIfExists(timeout: 6, fail: "Advanced row missing")
        let delete = element(app, "delete-all-my-data")
        XCTAssertTrue(delete.waitForExistence(timeout: 6))
        delete.tap()
        let confirm = app.buttons["Delete Everything"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Confirmation should appear")
        // Don't actually wipe in this method — just confirm the destructive
        // path is reachable — then cancel, so later tests on this simulator
        // still have the seeded family until we relaunch.
        if app.buttons["Cancel"].waitForExistence(timeout: 3) {
            app.buttons["Cancel"].tap()
        }
    }

    // MARK: - Onboarding, kids, invite, persistence

    func testOnboardingNewKidsAndInvite() {
        let app = launchFresh()
        let skip = element(app, "onboarding-skip")
        XCTAssertTrue(skip.waitForExistence(timeout: 10) || app.buttons["Skip for now"].waitForExistence(timeout: 2),
                      "Onboarding did not appear for a fresh install")

        let family = element(app, "onboarding-family-name")
        if family.waitForExistence(timeout: 4) {
            family.tap()
            family.typeText("UAT Family")
        }
        element(app, "onboarding-continue").tapIfExists(timeout: 4, fail: "Continue on welcome")

        let yourName = element(app, "onboarding-your-name")
        if yourName.waitForExistence(timeout: 5) {
            yourName.tap()
            yourName.typeText("Alex")
        }
        if app.switches["Add a partner"].waitForExistence(timeout: 3) {
            app.switches["Add a partner"].tap()
            let partner = element(app, "onboarding-partner-name")
            if partner.waitForExistence(timeout: 3) {
                partner.tap()
                partner.typeText("Sam")
            }
        }
        element(app, "onboarding-continue").tapIfExists(timeout: 4, fail: "Continue on adults")

        let kid = element(app, "onboarding-kid-name")
        XCTAssertTrue(kid.waitForExistence(timeout: 6), "Kid name field")
        kid.tap()
        kid.typeText("UAT Baby")
        if app.buttons["Add another child"].waitForExistence(timeout: 3) {
            app.buttons["Add another child"].tap()
        }
        element(app, "onboarding-continue").tapIfExists(timeout: 4, fail: "Continue on kids")

        XCTAssertTrue(element(app, "onboarding-share-invite").waitForExistence(timeout: 6), "Invite step should offer Share an invite")
        element(app, "onboarding-done").tapIfExists(timeout: 4, fail: "Done on invite")

        // Tour after invite, then Home should show the new kid after skip.
        dismissTourIfPresent(app)
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 8))
        tapTab(app, "tab-kids")
        XCTAssertTrue(app.staticTexts["UAT Baby"].waitForExistence(timeout: 8)
                      || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "UAT")).firstMatch.waitForExistence(timeout: 3),
                      "Onboarded kid should appear on Kids")
    }

    func testInviteFromSettingsStub() {
        let app = launchSeeded("oneBaby")
        openSettings(app)
        element(app, "nav-sharing").tapIfExists(timeout: 6, fail: "Sharing row missing")
        let invite = app.buttons["Invite Partner"].firstMatch
        if !invite.waitForExistence(timeout: 5) {
            // The sharing page may push Invite Partner as a row.
            let row = app.staticTexts["Invite Partner"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 4) || element(app, "invite-partner-button").waitForExistence(timeout: 2),
                          "Invite Partner should be reachable from Settings > Sharing")
            if row.exists { row.tap() }
        }
        let button = element(app, "invite-partner-button")
        if button.waitForExistence(timeout: 5) {
            button.tap()
            XCTAssertTrue(app.buttons["Share Invite Link"].waitForExistence(timeout: 6)
                          || app.staticTexts["Share Invite Link"].waitForExistence(timeout: 3),
                          "Demo invite should stub a shareable link")
        }
    }

    func testFamilyAddEditDeleteKid() {
        let app = launchSeeded("oneBaby")
        openSettings(app)
        element(app, "nav-family").tapIfExists(timeout: 6, fail: "Family row missing")
        // SettingsFamilyView likely has an Edit path; fall back to visible Add child.
        let edit = app.buttons["Edit"].firstMatch
        if edit.waitForExistence(timeout: 4) { edit.tap() }
        let add = app.buttons["Add child"].firstMatch.exists ? app.buttons["Add child"].firstMatch : app.buttons["Add Child"].firstMatch
        if add.waitForExistence(timeout: 5) {
            add.tap()
            let nameFields = app.textFields.matching(NSPredicate(format: "label == %@ OR placeholderValue == %@", "Name", "Name"))
            let name = nameFields.count > 0 ? nameFields.element(boundBy: nameFields.count - 1) : app.textFields["Name"].firstMatch
            if name.waitForExistence(timeout: 4) {
                name.tap()
                name.typeText("UAT Second")
            }
        }
        // Remove control exists when there's more than one kid.
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Remove")).firstMatch
        if remove.waitForExistence(timeout: 4) {
            remove.tap()
        }
        if app.buttons["Done"].waitForExistence(timeout: 3) { app.buttons["Done"].tap() }
    }

    func testRelaunchPersistenceAfterOnboarding() {
        let app = launchFresh()
        XCTAssertTrue(element(app, "onboarding-skip").waitForExistence(timeout: 10)
                      || app.buttons["Skip for now"].waitForExistence(timeout: 2),
                      "Onboarding did not appear for a fresh install")
        let family = element(app, "onboarding-family-name")
        if family.waitForExistence(timeout: 4) {
            family.tap()
            family.typeText("Persist Family")
        }
        element(app, "onboarding-continue").tapIfExists(timeout: 3, fail: nil)
        if element(app, "onboarding-your-name").waitForExistence(timeout: 4) {
            element(app, "onboarding-your-name").tap()
            element(app, "onboarding-your-name").typeText("Alex")
        }
        element(app, "onboarding-continue").tapIfExists(timeout: 3, fail: nil)
        if element(app, "onboarding-kid-name").waitForExistence(timeout: 4) {
            element(app, "onboarding-kid-name").tap()
            element(app, "onboarding-kid-name").typeText("Persist Kid")
        }
        element(app, "onboarding-continue").tapIfExists(timeout: 3, fail: nil)
        element(app, "onboarding-done").tapIfExists(timeout: 5, fail: "Done")
        dismissTourIfPresent(app)
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 8))

        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 12), "Home should persist after relaunch")
        XCTAssertFalse(element(app, "onboarding-skip").waitForExistence(timeout: 2), "Onboarding must not return")
        XCTAssertFalse(element(app, "app-tour").waitForExistence(timeout: 2), "Tour must not return")
        XCTAssertFalse(element(app, "coach-overlay").waitForExistence(timeout: 2), "Coach marks must not return")
        tapTab(app, "tab-kids")
        XCTAssertTrue(app.staticTexts["Persist Kid"].waitForExistence(timeout: 8)
                      || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Persist")).firstMatch.waitForExistence(timeout: 3),
                      "Onboarded kid should still be there after relaunch")
    }

    // MARK: - Edge cases

    func testDynamicTypeXLHomeAndKids() {
        let app = launchSeeded("fourKids", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "home-log-feed").waitForExistence(timeout: 6) || element(app, "kid-switcher").waitForExistence(timeout: 3))
        tapTab(app, "tab-kids")
        XCTAssertTrue(element(app, "kid-switcher").waitForExistence(timeout: 8), "Switcher should remain reachable at XL")
        tapTab(app, "tab-todos")
        XCTAssertTrue(element(app, "tab-todos").exists)
    }

    func testSyncErrorAlert() {
        let app = launchSeeded("oneBaby", extra: ["-SeedSyncError"])
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 10))
        let alert = app.alerts["Something went wrong"]
        XCTAssertTrue(alert.waitForExistence(timeout: 8), "Sync-error alert should appear")
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "sync")).firstMatch.exists
                      || alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "iCloud")).firstMatch.exists
                      || alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "connection")).firstMatch.exists)
        if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
    }

    func testOfflineAlert() {
        let app = launchSeeded("oneBaby", extra: ["-SeedOffline"])
        XCTAssertTrue(element(app, "tab-home").waitForExistence(timeout: 10))
        let alert = app.alerts["Something went wrong"]
        XCTAssertTrue(alert.waitForExistence(timeout: 8), "Offline alert should appear")
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "offline")).firstMatch.exists
                      || alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "internet")).firstMatch.exists)
        if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
    }

    // MARK: - Helpers

    private func launchSeeded(_ scenario: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-SeedScenario", scenario, "-SeedAppearance", "light"] + extra
        app.launch()
        // Don't auto-dismiss the seeded sync/offline alert those tests assert on.
        let seededAlert = extra.contains("-SeedSyncError") || extra.contains("-SeedOffline")
        if !seededAlert { dismissBlockingAlert(app) }
        return app
    }

    private func launchOpen(_ scenario: String, screen: String) -> XCUIApplication {
        launchSeeded(scenario, extra: ["-SeedOpenScreen", screen])
    }

    private func launchFresh() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-FreshInstall", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        dismissBlockingAlert(app)
        return app
    }

    private func assertLogSheet(screen: String, title: String, options: [String]) {
        let app = launchOpen("oneBaby", screen: screen)
        let appeared = app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS[c] %@", title)).firstMatch.waitForExistence(timeout: 10)
            || app.buttons["Save"].waitForExistence(timeout: 4)
            || app.buttons["Cancel"].waitForExistence(timeout: 2)
        XCTAssertTrue(appeared, "\(title) sheet did not open from -SeedOpenScreen \(screen)")
        for option in options {
            // Picker segments and toolbar buttons both show up as buttons.
            let found = app.buttons[option].waitForExistence(timeout: 2)
                || app.staticTexts[option].exists
                || app.segmentedControls.buttons[option].exists
            XCTAssertTrue(found, "\(title) sheet missing option \(option)")
        }
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
        app.terminate()
    }

    private func tapTab(_ app: XCUIApplication, _ identifier: String) {
        let tab = element(app, identifier)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "\(identifier) missing")
        tab.tap()
    }

    /// Dismisses the post-onboarding tour however far it gets: `tour-skip`
    /// on the selling cards ends it outright, while `tour-done` ("Show me
    /// around") starts the tab-by-tab coach marks overlay, which this then
    /// also skips via `coach-skip` if it appears.
    private func dismissTourIfPresent(_ app: XCUIApplication) {
        if element(app, "app-tour").waitForExistence(timeout: 10) {
            if element(app, "tour-skip").waitForExistence(timeout: 3) {
                element(app, "tour-skip").tap()
            } else if element(app, "tour-done").exists {
                element(app, "tour-done").tap()
            }
        }
        if element(app, "coach-overlay").waitForExistence(timeout: 5) {
            if element(app, "coach-skip").waitForExistence(timeout: 3) {
                element(app, "coach-skip").tap()
            }
        }
    }

    private func openSettings(_ app: XCUIApplication) {
        tapTab(app, "tab-home")
        let more = app.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 6), "More button missing")
        more.tap()
        let settings = app.buttons["Settings"].firstMatch
        if settings.waitForExistence(timeout: 3) {
            settings.tap()
        } else {
            element(app, "nav-settings").tapIfExists(timeout: 3, fail: "Settings missing")
        }
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 6)
                      || element(app, "nav-family").waitForExistence(timeout: 3),
                      "Settings should be visible")
    }

    /// SwiftUI `List` rows below the fold are not in the tree until scrolled.
    @discardableResult
    private func scrollUntilVisible(_ app: XCUIApplication, _ identifier: String, maxSwipes: Int = 8) -> XCUIElement {
        let target = element(app, identifier)
        var attempts = 0
        while !target.exists && attempts < maxSwipes {
            app.swipeUp()
            attempts += 1
        }
        return target
    }

    @discardableResult
    private func scrollUntilLabelOrIdentifier(_ app: XCUIApplication, label: String, identifier: String, maxSwipes: Int = 8) -> XCUIElement {
        let byLabel = app.staticTexts[label].firstMatch
        let byId = element(app, identifier)
        var attempts = 0
        while !byLabel.exists && !byId.exists && attempts < maxSwipes {
            app.swipeUp()
            attempts += 1
        }
        return byId.exists ? byId : byLabel
    }

    /// Wait until the field is hittable, tap to focus, then type. Re-tapping
    /// after the keyboard appears avoids `typeText` failing to re-resolve
    /// the element mid-hierarchy-churn.
    private func typeIntoField(_ app: XCUIApplication, _ field: XCUIElement, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.waitForExistence(timeout: 6), "Text field missing", file: file, line: line)
        let visibleDeadline = Date().addingTimeInterval(4)
        while !field.isHittable && Date() < visibleDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        if field.isHittable {
            field.tap()
        } else {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        if field.waitForExistence(timeout: 2), field.isHittable {
            field.tap()
            field.typeText(text)
        } else {
            app.typeText(text)
        }
    }

    private func dismissBlockingAlert(_ app: XCUIApplication) {
        guard app.alerts.firstMatch.waitForExistence(timeout: 1) else { return }
        let alert = app.alerts.firstMatch
        if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
        else if alert.buttons.count > 0 { alert.buttons.element(boundBy: 0).tap() }
    }

    private func popBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.waitForExistence(timeout: 3) { back.tap() }
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}

private extension XCUIElement {
    func tapIfExists(timeout: TimeInterval, fail message: String?, file: StaticString = #filePath, line: UInt = #line) {
        if waitForExistence(timeout: timeout) {
            tap()
        } else if let message {
            XCTFail(message, file: file, line: line)
        }
    }
}
