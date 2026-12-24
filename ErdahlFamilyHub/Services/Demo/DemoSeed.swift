#if DEBUG
import Foundation

/// DEBUG-only demo-family seeding, driven by launch arguments so Codemagic's
/// `ui-screenshots` workflow (and local debugging) can put the app into a
/// known, realistic multi-kid state without ever touching CloudKit or
/// EventKit. Entirely compiled out of Release/TestFlight builds.
///
/// Usage: `-SeedScenario <name>` (see `DemoScenario` for the exact,
/// case-sensitive names), optionally `-SeedNightMode on` to force 3 AM mode
/// at launch, and optionally `-SeedAppearance light`/`dark` to force
/// `HubSettings.appearanceMode` — more reliable than `XCUIDevice.shared.
/// appearance` alone for a UI test, since it drives `.preferredColorScheme`
/// directly instead of depending on the simulator's own system setting
/// propagating into the app by the time it launches. All are parsed from
/// `ProcessInfo.processInfo.arguments`, the same array `XCUIApplication.
/// launchArguments` populates in a UI test.
enum DemoSeed {
    /// True for the rest of this process once a recognized `-SeedScenario`
    /// argument has been applied. `FamilySyncStore`, `FamilyCloud`,
    /// `ReminderStore`, and `CalendarStore` check this to short-circuit
    /// CloudKit/EventKit entirely, so the seeded in-memory data is never
    /// overwritten by a real (and, in a CI simulator, empty or
    /// permission-walled) fetch.
    private(set) static var isActive = false
    /// When true, `prepareForLaunch` always starts onboarding instead of
    /// seeding an existing-install profile from leftover simulator data.
    private(set) static var forceOnboarding = false

    /// Called once from `AppGraph.init`, after every store exists but
    /// before `FamilyProfileStore.prepareForLaunch` — seeding the profile
    /// first means `prepareForLaunch` sees a non-nil profile and skips its
    /// own onboarding/seeding entirely, so a demo scenario launches directly
    /// into `RootTabView`, including `emptyFamily`'s zero-kid state.
    @MainActor
    static func applyIfNeeded(to graph: AppGraph) {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-FreshInstall") {
            isActive = true
            forceOnboarding = true
            graph.settings.resetAllToDefaults()
            graph.familyProfile.applyFreshInstall()
            return
        }
        guard let name = scenarioName(in: arguments), let scenario = DemoScenario(rawValue: name) else { return }
        isActive = true

        let now = Date()
        var seed = DemoSeedBuilder.build(scenario: scenario, now: now)
        applyUpNextSeedIfRequested(to: &seed, arguments: arguments, now: now)
        VoiceTestProbe.shared.load(from: arguments)

        var profile = seed.profile
        var selectedKidID = seed.selectedKidID
        if arguments.contains("-SeedIneligibleSelectedKid") {
            let older = FamilyKidProfile(
                id: "seed-ineligible-older",
                name: "Riley",
                birthday: Calendar.current.date(byAdding: .year, value: -10, to: now),
                sex: .female
            )
            profile.kids.append(older)
            selectedKidID = older.id
        }
        if arguments.contains("-SeedSlashKidName"), let index = profile.kids.firstIndex(where: { $0.id == selectedKidID }) ?? profile.kids.indices.first {
            var kid = profile.kids[index]
            if !kid.name.contains("/") {
                kid.name = "\(kid.name)/Test"
                profile.kids[index] = kid
            }
        }
        graph.familyProfile.applyDemoProfile(profile, selectedKidID: selectedKidID)
        graph.reminders.applyDemoData(
            lists: seed.lists,
            groceryItems: seed.groceryItems,
            houseItems: seed.houseItems,
            taskItems: seed.taskItems,
            milestoneItems: seed.milestoneItems,
            pantryItems: seed.pantryItems
        )
        applyDemoListMappings(seed.lists, to: graph.settings)
        graph.schedule.applyDemoEvents(seed.events)
        let demoHour = Calendar.current.dateInterval(of: .hour, for: Date())?.start ?? Date()
        let demoTemps = ["68°", "66°", "64°", "62°", "60°", "58°", "57°", "56°", "55°", "55°", "54°", "54°"]
        graph.weather.applyDemoSnapshot(
            WeatherStore.Snapshot(symbolName: "sun.max.fill", temperature: "68°", high: "74°", low: "55°", conditionText: "Mostly Clear"),
            hourly: demoTemps.enumerated().map { index, temp in
                let date = demoHour.addingTimeInterval(Double(index) * 3600)
                let hour = Calendar.current.component(.hour, from: date)
                let night = hour >= 19 || hour < 7
                return WeatherStore.HourlyItem(date: date, symbolName: night ? "moon.stars.fill" : "sun.max.fill", temperature: temp)
            }
        )

        if let appearance = seedAppearance(in: arguments) {
            graph.settings.setAppearanceMode(appearance)
        }
        // Always set explicitly (never just "when forced on") — `HubSettings`
        // persists this across launches via `UserDefaults`, so a prior test
        // that forced night mode on would otherwise leak 3 AM mode into every
        // later test in the same run that doesn't ask for it (every light/
        // dark scenario captured after a night-mode one).
        graph.settings.setNightModeSetting(nightModeForcedOn(in: arguments) ? .on : .off)

        if scenario == .appStore {
            graph.settings.setHouseholdPerson(seed.profile.adults.first.map { HouseholdPerson(adultID: $0.id) })
            graph.settings.setSupplyNudgesEnabled(true)
            graph.settings.setNapWindowNudgesEnabled(true)
            graph.settings.setStreaksEnabled(true)
            graph.settings.setMemoryPromptsEnabled(true)
            graph.settings.setFeedLiveActivityEnabled(true)
        }

        let openScreen = seedOpenScreen(in: arguments)
        let forceFreeTier = arguments.contains("-SeedForceFreeTier") || openScreen == .paywall
        graph.entitlements.setDemoEntitlements(unlocked: !forceFreeTier)

        graph.nursingTimer.cancel()
        if arguments.contains("-SeedLiveActivity"), let kidID = seed.selectedKidID {
            graph.nursingTimer.start(kidID: kidID, side: .left)
        }

        // Seeded families skip the first-run tour so Home screenshots are
        // not blocked. `-SeedOpenScreen tour` leaves the flag unset and
        // presents the tour immediately.
        if openScreen == .tour {
            // Only clear the flag here. Setting `showAppTour` during
            // `AppGraph.init` makes the fullScreenCover start already
            // presented, and SwiftUI often never shows it. RootView's
            // `presentTourIfNeeded()` on appear flips the flag after
            // the view exists.
            graph.settings.setHasSeenTour(false)
        } else {
            graph.settings.setHasSeenTour(true)
            applyOpenScreen(openScreen, to: graph)
        }

        // Apply log/growth/memory/solids/supply/meal-plan synchronously. An
        // async `save(_:)` Task would race the first UI-test screenshot, and
        // those stores' `familySync.$records` sinks would also wipe in-memory
        // entries when `applyDemoProfile` publishes the profile record. The
        // sinks now no-op while `isActive` is true, so these assignments stick.
        graph.jackNativeLog.applyDemoEntries(seed.nativeLogEntries)
        graph.jackGrowth.applyDemoEntries(seed.growthEntries)
        graph.jackMemories.applyDemoEntries(seed.memoryEntries)
        graph.jackSolids.applyDemoFoods(seed.solidFoodEntries)
        graph.formulaSupply.applyDemoStates(seed.formulaSupplyStates)
        graph.diaperSupply.applyDemoStates(seed.diaperSupplyStates)
        // `-SeedStaleKids`: Ben's real-state repro of the Kids tab gap —
        // every baby-log entry moved 19 days back (last feed ~19d ago, no
        // nap-window estimate, nothing logged today) and both supply cards
        // unset, so they show their "Tap Edit…" prompt.
        if arguments.contains("-SeedStaleKids") {
            let shift: TimeInterval = -19 * 24 * 3600
            let stale = seed.nativeLogEntries.map { entry -> NativeLogEntry in
                var copy = entry
                copy.start = entry.start.addingTimeInterval(shift)
                if var sleep = copy.sleep {
                    sleep.end = sleep.end?.addingTimeInterval(shift)
                    copy.sleep = sleep
                }
                return copy
            }
            graph.jackNativeLog.applyDemoEntries(stale)
            graph.formulaSupply.applyDemoStates([:])
            graph.diaperSupply.applyDemoStates([:])
        }
        graph.mealPlan.applyDemoWeeks(seed.mealPlanWeeks)

        if arguments.contains("-SeedEmptyLists") {
            graph.reminders.applyDemoData(
                lists: seed.lists,
                groceryItems: [],
                houseItems: [],
                taskItems: [],
                milestoneItems: seed.milestoneItems,
                pantryItems: []
            )
        }
        // Set after the first frame so SwiftUI's alert actually presents
        // (`isPresented` already true at first paint is often a no-op).
        if arguments.contains("-SeedSyncError") {
            let message = "Couldn't sync with iCloud. Check your connection and try again."
            Task { @MainActor in
                graph.familySync.errorMessage = message
            }
        }
        if arguments.contains("-SeedOffline") {
            let message = "You're offline. Changes will sync when you're back on the internet."
            Task { @MainActor in
                graph.familySync.errorMessage = message
            }
        }
    }

    @MainActor
    private static func applyDemoListMappings(_ lists: [ReminderListInfo], to settings: HubSettings) {
        for list in lists {
            switch list.id {
            case "demo-list-groceries":
                settings.setGroceriesList(id: list.id, name: list.title)
            case "demo-list-pantry":
                settings.setPantryList(id: list.id, name: list.title)
            case "demo-list-house", ReminderBucket.house.appListID:
                settings.setHouseList(id: list.id, name: list.title)
            case "demo-list-tasks", ReminderBucket.tasks.appListID:
                settings.setTasksList(id: list.id, name: list.title)
            case "demo-list-milestones":
                settings.setMilestonesList(id: list.id, name: list.title)
            default:
                break
            }
        }
    }

    private static func scenarioName(in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-SeedScenario"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static func nightModeForcedOn(in arguments: [String]) -> Bool {
        guard let index = arguments.firstIndex(of: "-SeedNightMode"), index + 1 < arguments.count else { return false }
        return arguments[index + 1] == "on"
    }

    private static func seedOpenScreen(in arguments: [String]) -> SeedOpenScreen? {
        guard let index = arguments.firstIndex(of: "-SeedOpenScreen"), index + 1 < arguments.count else { return nil }
        return SeedOpenScreen(rawValue: arguments[index + 1])
    }

    @MainActor
    private static func applyOpenScreen(_ screen: SeedOpenScreen?, to graph: AppGraph) {
        guard let screen else { return }
        switch screen {
        case .tour:
            break
        case .handoff:
            graph.navigation.tab = .kids
            graph.navigation.pendingOpenScreen = screen
        case .growth, .milestones, .memories, .logFeed, .logSleep, .logDiaper, .familyEdit, .pdfExport, .paywall:
            graph.navigation.tab = .kids
            if screen == .paywall {
                graph.entitlements.setDemoEntitlements(unlocked: false)
            } else if screen == .pdfExport {
                graph.entitlements.setDemoEntitlements(unlocked: true)
            }
            graph.navigation.pendingOpenScreen = screen
        case .settings:
            graph.navigation.tab = .home
            graph.navigation.pendingOpenScreen = screen
        }
    }

    private static func seedAppearance(in arguments: [String]) -> AppearanceMode? {
        guard let index = arguments.firstIndex(of: "-SeedAppearance"), index + 1 < arguments.count else { return nil }
        switch arguments[index + 1] {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    /// CP-27 QA hook (DEBUG only): `-SeedUpNext timed|allday`.
    /// - `timed`: adds an all-day "🏋️ Strength session • 40m - 50m" event
    ///   today plus a timed event about 40 minutes from now. Up next must
    ///   skip the all-day event and show the timed one.
    /// - `allday`: keeps only that all-day event (nothing timed today or
    ///   tomorrow) and moves every open to-do due today or earlier to later
    ///   in the week, so Up next falls back to the quiet all-day card.
    @MainActor
    private static func applyUpNextSeedIfRequested(to seed: inout DemoSeedBundle, arguments: [String], now: Date) {
        guard let i = arguments.firstIndex(of: "-SeedUpNext"), i + 1 < arguments.count else { return }
        let mode = arguments[i + 1]
        guard mode == "timed" || mode == "allday" else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let template = seed.events.first else { return }
        var allDay = CalendarEventItem(
            id: "seed-upnext-allday",
            calendarItemIdentifier: "seed-upnext-allday",
            title: template.title,
            location: "",
            notes: "",
            start: today,
            end: today,
            isAllDay: true,
            calendarID: template.calendarID,
            calendarTitle: template.calendarTitle,
            tint: template.tint,
            isRecurring: false,
            badges: template.badges
        )
        allDay.title = "🏋️ Strength session • 40m - 50m"
        allDay.start = today
        // `comingUp` keeps events with end > start of today, so use the end of the day.
        allDay.end = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: today) ?? today
        allDay.isAllDay = true
        allDay.location = ""
        if mode == "timed" {
            seed.events.append(allDay)
            // A timed event ~40 min from now (kept inside today), so the
            // timed case shows whatever time the capture runs.
            let soon = now.addingTimeInterval(40 * 60)
            let endOfToday = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: today) ?? soon
            let start = min(soon, endOfToday.addingTimeInterval(-45 * 60))
            seed.events.append(CalendarEventItem(
                id: "seed-upnext-timed",
                calendarItemIdentifier: "seed-upnext-timed",
                title: "Park walk with the stroller",
                location: "",
                notes: "",
                start: start,
                end: start.addingTimeInterval(45 * 60),
                isAllDay: false,
                calendarID: allDay.calendarID,
                calendarTitle: allDay.calendarTitle,
                tint: allDay.tint,
                isRecurring: false,
                badges: allDay.badges
            ))
            return
        }
        seed.events = [allDay] + seed.events.filter { event in
            !event.occurs(on: today, calendar: calendar)
                && !event.occurs(on: calendar.date(byAdding: .day, value: 1, to: today) ?? today, calendar: calendar)
        }
        let later = calendar.date(byAdding: .day, value: 3, to: today) ?? today
        func postpone(_ items: inout [ReminderItem]) {
            for index in items.indices {
                guard !items[index].isCompleted, let due = items[index].dueDate, due < calendar.date(byAdding: .day, value: 1, to: today) ?? today else { continue }
                items[index].dueDate = later
            }
        }
        postpone(&seed.houseItems)
        postpone(&seed.taskItems)
        postpone(&seed.groceryItems)
    }

}

#endif
