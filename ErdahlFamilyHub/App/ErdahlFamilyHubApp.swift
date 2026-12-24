import AppIntents
import EventKit
import SwiftUI

/// One EventKit store for the whole app. Apple expects a single `EKEventStore`
/// so Reminders and Calendar stay consistent.
@MainActor
final class AppGraph {
    let settings: HubSettings
    let familySync: FamilySyncStore
    let reminders: ReminderStore
    let schedule: CalendarStore
    let family: FamilyStore
    let wifi: WiFiCredentialStore
    let jack: JackStore
    let navigation: HubNavigation
    let notifications: TaskNotificationScheduler
    let weather: WeatherStore
    let milestonePhotos: MilestonePhotoStore
    let jackGrowth: JackGrowthStore
    let jackSolids: JackSolidsStore
    let jackNativeLog: JackNativeLogStore
    let jackVaccines: JackVaccineStore
    let jackHealth: JackHealthStore
    let jackTeeth: JackTeethStore
    let jackMemories: JackMemoryStore
    let jackSectionOrder: JackSectionOrderStore
    let familyProfile: FamilyProfileStore
    let familyCloud: FamilyCloud
    let entitlements: EntitlementStore
    let askUsage: AskUsageTracker
    let onDutyShift: OnDutyShiftStore
    let formulaSupply: FormulaSupplyStore
    let diaperSupply: DiaperSupplyStore
    let mealPlan: MealPlanStore
    let choreStars: ChoreStarsStore
    let watchSync: PhoneWatchSessionManager
    let nursingTimer: NursingTimerStore

    init(defaults: UserDefaults = .standard) {
        KeychainStore.cleanupHuckleberryCredentialIfNeeded(defaults: defaults)
        let eventStore = EKEventStore()
        settings = HubSettings(defaults: defaults)
        familyCloud = FamilyCloud(defaults: defaults)
        familySync = FamilySyncStore(familyCloud: familyCloud)
        familyProfile = FamilyProfileStore(familySync: familySync, familyCloud: familyCloud)
        reminders = ReminderStore(eventStore: eventStore, settings: settings, familySync: familySync, familyProfile: familyProfile)
        schedule = CalendarStore(eventStore: eventStore, settings: settings)
        family = FamilyStore(settings: settings)
        wifi = WiFiCredentialStore()
        jack = JackStore()
        navigation = HubNavigation()
        notifications = TaskNotificationScheduler()
        weather = WeatherStore()
        // Kick off location + WeatherKit immediately at launch, rather than
        // waiting for Home to appear, so its ~10s worst case overlaps with
        // onboarding/splash instead of blocking the first Home paint.
        weather.start()
        milestonePhotos = MilestonePhotoStore(familyCloud: familyCloud)
        jackGrowth = JackGrowthStore(familySync: familySync, familyProfile: familyProfile)
        jackSolids = JackSolidsStore(familySync: familySync, familyProfile: familyProfile)
        onDutyShift = OnDutyShiftStore(familySync: familySync)
        formulaSupply = FormulaSupplyStore(familySync: familySync)
        diaperSupply = DiaperSupplyStore(familySync: familySync)
        mealPlan = MealPlanStore(familySync: familySync)
        choreStars = ChoreStarsStore(familySync: familySync)
        jackNativeLog = JackNativeLogStore(familySync: familySync, familyProfile: familyProfile, onDutyShift: onDutyShift)
        jackVaccines = JackVaccineStore(familySync: familySync, familyProfile: familyProfile)
        jackHealth = JackHealthStore(familySync: familySync, familyProfile: familyProfile)
        jackTeeth = JackTeethStore(familySync: familySync, familyProfile: familyProfile)
        jackMemories = JackMemoryStore(familySync: familySync, familyProfile: familyProfile)
        jackSectionOrder = JackSectionOrderStore(familySync: familySync)
        entitlements = EntitlementStore(defaults: defaults)
        askUsage = AskUsageTracker(defaults: defaults)
        nursingTimer = NursingTimerStore(defaults: defaults)
        watchSync = PhoneWatchSessionManager(jackNativeLog: jackNativeLog, familyProfile: familyProfile, entitlements: entitlements, jack: jack)
        jackNativeLog.afterSnapshotRefresh = { [watchSync] in
            watchSync.refreshSnapshot()
        }
        familyCloud.startObservingiCloudIdentity(familySync: familySync)
        #if DEBUG
        DemoSeed.applyIfNeeded(to: self)
        #endif
        familyProfile.prepareForLaunch(settings: settings)
        let activeKidIDs = Set(jackNativeLog.entries.filter { $0.kind == .sleep && $0.sleep?.end == nil }.map(\.kidID))
        let activeFeed = nursingTimer.session.map { (childID: $0.kidID, startedAt: $0.startedAt) }
        LiveActivityManager.shared.endStaleActivities(activeKidIDs: activeKidIDs, activeFeed: activeFeed)
        let profile = familyProfile
        let nativeLog = jackNativeLog
        let householdSettings = settings
        // Lets a partner's verified Premium purchase cover this device too
        // (and this device's own purchase cover theirs), synced through
        // `familySync`'s generic key/value record rather than a new
        // CloudKit record type — see `EntitlementStore.observeHouseholdPremium`.
        entitlements.observeHouseholdPremium(familySync: familySync) {
            guard let personID = householdSettings.householdPerson?.rawValue else { return nil }
            return profile.profile?.adults.first(where: { $0.id == personID })?.name
        }
        // `jack`'s providers are pinned to the family's first kid (see
        // `FamilyProfileStore.firstKidID`) rather than whichever kid the
        // Kids tab currently has selected. Every other kid's Kids tab, Ask,
        // and Looking ahead read `jackNativeLog.*(forKidID:)` directly
        // instead — see `FamilyProfileStore.isFirstKid`.
        jack.childNameProvider = {
            profile.firstKid?.name
        }
        jack.childBirthdayProvider = {
            profile.firstKid?.birthday
        }
        jack.nativeFeedsProvider = {
            guard let kidID = profile.firstKidID else { return [] }
            return nativeLog.feedEvents(forKidID: kidID)
        }
        jack.nativeSleepsProvider = {
            guard let kidID = profile.firstKidID else { return [] }
            return nativeLog.sleepEvents(forKidID: kidID)
        }
        jack.nativeDiapersProvider = {
            guard let kidID = profile.firstKidID else { return [] }
            return nativeLog.diaperEvents(forKidID: kidID)
        }
        jack.activeSleepStartProvider = {
            guard let kidID = profile.firstKidID else { return nil }
            return nativeLog.activeSleep(forKidID: kidID)?.start
        }
        jack.onDataChanged = {
            nativeLog.scheduleWidgetSnapshotRefresh()
        }
        let jackStore = jack
        nativeLog.onEntriesChanged = { [weak jackStore] in
            jackStore?.recomputeFromCache()
        }
    }
}

@main
struct ErdahlFamilyHubApp: App {
    @UIApplicationDelegateAdaptor(FamilyCloudAppDelegate.self) private var appDelegate
    @State private var graph: AppGraph

    init() {
        HubAppearance.install()
        // Remember the zone older date-only due dates were written in, before
        // any list is read (see `DateOnlyDue`).
        _ = DateOnlyDue.legacyTimeZone()
        let graph = AppGraph()
        _graph = State(initialValue: graph)
        FamilyCloudAppDelegate.sharedFamilyCloud = graph.familyCloud
        FamilyCloudAppDelegate.sharedFamilyProfile = graph.familyProfile
        FamilyCloudAppDelegate.sharedSettings = graph.settings
        FamilyCloudAppDelegate.sharedJackNativeLog = graph.jackNativeLog
        FamilyCloudAppDelegate.sharedMilestonePhotos = graph.milestonePhotos
        FamilyCloudAppDelegate.sharedReminders = graph.reminders
        graph.watchSync.activate()
        graph.notifications.start(
            reminders: graph.reminders,
            settings: graph.settings,
            navigation: graph.navigation,
            familyProfile: graph.familyProfile,
            jackNativeLog: graph.jackNativeLog
        )
        ErdahlShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            RootView(graph: graph)
        }
    }
}

struct RootView: View {
    let graph: AppGraph

    var body: some View {
        NightModeHost {
            RootTabView()
        }
        .modifier(SplitViewSimulation())
        // After the narrow-window simulation so a simulated Split View
        // column (compact) is treated like a phone, as before.
        .modifier(HubIPadWideReader())
        .onOpenURL { url in
            // SwiftUI also delivers the launch URL here on a cold start.
            if let requested = BrightDoorDeepLink.parseKids(url) {
                selectKid(requested, in: graph)
                graph.navigation.tab = .kids
            } else if let requested = BrightDoorDeepLink.parseDiaperPicker(url) {
                selectKid(requested, in: graph)
                graph.navigation.tab = .kids
                graph.navigation.openDiaperPicker = true
            } else if BrightDoorDeepLink.parseGroceries(url) {
                graph.navigation.tab = .groceries
            } else if let sharedURL = BrightDoorDeepLink.parseImportRecipe(url) {
                if let sharedURL, !sharedURL.isEmpty {
                    graph.navigation.pendingSharedRecipe = PendingSharedRecipe(
                        kind: .url,
                        value: sharedURL,
                        createdAt: Date()
                    )
                } else if let pending = BrightDoorSharedRecipeStore.consume() {
                    graph.navigation.pendingSharedRecipe = pending
                }
                graph.navigation.tab = .groceries
            }
        }
        // Must sit ABOVE the .environment modifiers so OnboardingView
        // inherits every store; otherwise a fresh install crashes on launch.
        .fullScreenCover(isPresented: Binding(
            get: { graph.familyProfile.needsOnboarding || graph.familyProfile.isJoiningFamily },
            set: { _ in }
        )) {
            // An invitee never sets up their own family: while a partner's
            // shared profile is still being fetched, this replaces
            // onboarding rather than showing it (even briefly) underneath.
            if graph.familyProfile.isJoiningFamily {
                LoadingState(title: "Joining your family…")
            } else {
                OnboardingView()
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { graph.navigation.showAppTour },
            set: { graph.navigation.showAppTour = $0 }
        )) {
            AppTourView(
                onSkip: {
                    let wasFirstRun = !graph.settings.hasSeenTour
                    graph.settings.setHasSeenTour(true)
                    graph.navigation.showAppTour = false
                    var isDemoActive = false
                    #if DEBUG
                    isDemoActive = DemoSeed.isActive
                    #endif
                    guard wasFirstRun, TrialOfferPolicy.shouldOffer(
                        hasShownTrialOffer: graph.settings.hasShownTrialOffer,
                        isPremiumActive: graph.entitlements.isPremiumActive,
                        isDemoActive: isDemoActive
                    ) else { return }
                    graph.settings.setHasShownTrialOffer(true)
                    // Wait for the app-tour cover to finish dismissing so the
                    // trial-offer sheet isn't fighting it for the same
                    // presentation slot (same reasoning as the onboarding →
                    // tour transition above).
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        graph.navigation.showTrialOffer = true
                    }
                },
                onShowMeAround: {
                    graph.navigation.showAppTour = false
                    graph.navigation.startCoachMarks()
                }
            )
        }
        .onAppear {
            presentTourIfNeeded()
        }
        .onChange(of: graph.familyProfile.needsOnboarding) { _, needs in
            // Wait for the onboarding cover to finish dismissing so the
            // tour isn't fighting it for the same presentation slot.
            if !needs {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    presentTourIfNeeded()
                }
            }
        }
        .environment(graph.settings)
        .environment(graph.reminders)
        .environment(graph.schedule)
        .environment(graph.family)
        .environment(graph.wifi)
        .environment(graph.jack)
        .environment(graph.navigation)
        .environment(graph.notifications)
        .environment(graph.weather)
        .environment(graph.milestonePhotos)
        .environment(graph.jackGrowth)
        .environment(graph.jackSolids)
        .environment(graph.jackNativeLog)
        .environment(graph.jackVaccines)
        .environment(graph.jackHealth)
        .environment(graph.jackTeeth)
        .environment(graph.jackMemories)
        .environment(graph.jackSectionOrder)
        .environment(graph.familyProfile)
        .environment(graph.familyCloud)
        .environment(graph.entitlements)
        .environment(graph.askUsage)
        .environment(graph.onDutyShift)
        .environment(graph.formulaSupply)
        .environment(graph.diaperSupply)
        .environment(graph.mealPlan)
        .environment(graph.choreStars)
        .environment(graph.nursingTimer)
        .environmentObject(graph.familySync)
        // Was `.terracotta` — the single biggest source of "red tones"
        // throughout the app (every default-tinted toggle, link, toolbar
        // button, and outline button). Was then `HubColor.sageHeroStart` —
        // a deep enough sage to clear ~4.5:1 against the cream canvas in
        // light mode, but `sageHeroStart` is tuned to carry *white* text on
        // its own hero gradient, so its dark-mode variant gets darker
        // rather than lighter; as the app-wide tint it leaked straight into
        // system-drawn controls that color their own text from this
        // environment value — `confirmationDialog`/`Menu` button labels
        // most visibly (TestFlight 8401: the diaper "Wet/Dirty/Both" dialog
        // read as near-invisible dark sage on dark glass). `AccentColor` in
        // the asset catalog already carries the right pair for this exact
        // purpose — same light value as `sageHeroStart`, but a *lighter*
        // sage in dark mode — so using it directly keeps the light-mode
        // look identical while fixing every system control that reads the
        // ambient tint in dark mode.
        .tint(Color.accentColor)
        .fontDesign(.rounded)
        .task {
            await graph.entitlements.startIfNeeded()
        }
    }

    /// Selects `requested` if it's one of the family's kids, otherwise falls
    /// back to the first kid — shared by both `BrightDoorDeepLink` cases.
    /// Shows the how-to tour once, after onboarding (or a later launch of
    /// an existing family that hasn't seen it yet). Seeded screenshot
    /// launches set `hasSeenTour` themselves so Home is visible.
    private func presentTourIfNeeded() {
        guard !graph.familyProfile.needsOnboarding else { return }
        guard !graph.familyProfile.isJoiningFamily else { return }
        guard !graph.settings.hasSeenTour else { return }
        graph.navigation.showAppTour = true
    }

    private func selectKid(_ requested: String?, in graph: AppGraph) {
        let kids = graph.familyProfile.profile?.kids ?? []
        if let requested, kids.contains(where: { $0.id == requested }) {
            graph.familyProfile.selectKid(requested)
        } else if let first = kids.first {
            graph.familyProfile.selectKid(first.id)
        }
    }
}

/// Dims the whole app to an extra-dim red-amber palette when "3 AM mode"
/// (`HubSettings.nightModeSetting`, labeled "3 AM mode" in Settings and the
/// Kids ⋯ menu) is active — easier on the eyes, and on melatonin, for a
/// real night feed than the normal palette, red/amber light being the
/// least likely to suppress it. Off by default; driven by the configured
/// Auto hour window (`SettingsAppearanceHomeView`) when set to Auto. The
/// hour check re-runs every minute so an Auto window turns on and off
/// without reopening the app.
private struct NightModeHost<Content: View>: View {
    @Environment(HubSettings.self) private var settings
    @State private var now = Date()
    @ViewBuilder var content: () -> Content

    private let minuteTick = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        content()
            // Softened from (1, 0.48, 0.4) / 0.32 / -0.3 — that combination
            // crushed `HubColor.ink`/`.muted` (and `.sage`/`.amber`/`.plum`)
            // down to a dark rust-brown barely a step above `canvas`'s own
            // near-black (TestFlight screenshot run
            // 6af66827bcee0892d66ca335: "rust/brown text on near-black,
            // almost unreadable"). `.brightness` in particular subtracts a
            // flat amount from every channel, so no token value — however
            // bright — could survive a -0.3 on top of the saturation pass
            // without still landing well under WCAG AA. This keeps the same
            // red-shifted, dimmed character (still clearly darker/warmer
            // than plain dark mode) while leaving enough headroom for
            // `ink`/`muted` to land around 6:1/3.8:1 against the still
            // near-black canvas instead of ~2.6:1/1.8:1.
            .colorMultiply(isNightModeActive ? Color(red: 1, green: 0.6, blue: 0.52) : .white)
            .saturation(isNightModeActive ? 0.6 : 1)
            .brightness(isNightModeActive ? -0.1 : 0)
            .preferredColorScheme(isNightModeActive ? .dark : settings.appearanceMode.colorScheme)
            .animation(.easeInOut(duration: 0.4), value: isNightModeActive)
            .onReceive(minuteTick) { now = $0 }
    }

    private var isNightModeActive: Bool {
        NightModeSchedule.isActive(
            setting: settings.nightModeSetting,
            now: now,
            startHour: settings.nightModeStartHour,
            endHour: settings.nightModeEndHour
        )
    }
}

#Preview {
    RootView(graph: AppGraph(defaults: UserDefaults(suiteName: "ErdahlFamilyHubPreview") ?? .standard))
}

/// DEBUG-only: `-SeedNarrowWidth 320` squeezes the main UI into a column of
/// that width with a compact horizontal size class, to approximate a narrow
/// iPad Split View / Slide Over window (the simulator cannot script a real
/// split). Compiled to a no-op in Release / TestFlight.
struct SplitViewSimulation: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if DEBUG
        if let width = Self.requestedWidth {
            content
                .environment(\.horizontalSizeClass, .compact)
                .frame(width: width)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
        } else {
            content
        }
        #else
        content
        #endif
    }

    #if DEBUG
    private static var requestedWidth: CGFloat? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-SeedNarrowWidth"), index + 1 < arguments.count,
              let value = Double(arguments[index + 1]), value >= 280, value <= 1200 else { return nil }
        return CGFloat(value)
    }
    #endif
}
