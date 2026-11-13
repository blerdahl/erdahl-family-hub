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

    /// Called once from `AppGraph.init`, after every store exists but
    /// before `FamilyProfileStore.prepareForLaunch` — seeding the profile
    /// first means `prepareForLaunch` sees a non-nil profile and skips its
    /// own onboarding/seeding entirely, so a demo scenario launches directly
    /// into `RootTabView`, including `emptyFamily`'s zero-kid state.
    @MainActor
    static func applyIfNeeded(to graph: AppGraph) {
        let arguments = ProcessInfo.processInfo.arguments
        guard let name = scenarioName(in: arguments), let scenario = DemoScenario(rawValue: name) else { return }
        isActive = true

        let now = Date()
        let seed = DemoSeedBuilder.build(scenario: scenario, now: now)

        graph.familyProfile.applyDemoProfile(seed.profile, selectedKidID: seed.selectedKidID)
        graph.reminders.applyDemoData(
            lists: seed.lists,
            groceryItems: seed.groceryItems,
            houseItems: seed.houseItems,
            taskItems: seed.taskItems,
            milestoneItems: seed.milestoneItems
        )
        graph.schedule.applyDemoEvents(seed.events)

        if let appearance = seedAppearance(in: arguments) {
            graph.settings.setAppearanceMode(appearance)
        }
        // Always set explicitly (never just "when forced on") — `HubSettings`
        // persists this across launches via `UserDefaults`, so a prior test
        // that forced night mode on would otherwise leak 3 AM mode into every
        // later test in the same run that doesn't ask for it (every light/
        // dark scenario captured after a night-mode one).
        graph.settings.setNightModeSetting(nightModeForcedOn(in: arguments) ? .on : .off)

        // Apply log/growth/memory/solids synchronously. An async `save(_:)`
        // Task would race the first UI-test screenshot, and those stores'
        // `familySync.$records` sinks would also wipe in-memory entries when
        // `applyDemoProfile` publishes the profile record. The sinks now
        // no-op while `isActive` is true, so these assignments stick.
        graph.jackNativeLog.applyDemoEntries(seed.nativeLogEntries)
        graph.jackGrowth.applyDemoEntries(seed.growthEntries)
        graph.jackMemories.applyDemoEntries(seed.memoryEntries)
        graph.jackSolids.applyDemoFoods(seed.solidFoodEntries)
    }

    private static func scenarioName(in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: "-SeedScenario"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static func nightModeForcedOn(in arguments: [String]) -> Bool {
        guard let index = arguments.firstIndex(of: "-SeedNightMode"), index + 1 < arguments.count else { return false }
        return arguments[index + 1] == "on"
    }

    private static func seedAppearance(in arguments: [String]) -> AppearanceMode? {
        guard let index = arguments.firstIndex(of: "-SeedAppearance"), index + 1 < arguments.count else { return nil }
        switch arguments[index + 1] {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
}
#endif
