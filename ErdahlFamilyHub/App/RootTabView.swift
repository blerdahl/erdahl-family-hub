import Combine
import EventKit
import SwiftUI

struct RootTabView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(WiFiCredentialStore.self) private var wifi
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var jackNativeLog
    @Environment(MilestonePhotoStore.self) private var milestonePhotos
    @Environment(FamilyCloud.self) private var familyCloud
    @EnvironmentObject private var familySync: FamilySyncStore
    @Environment(HubSettings.self) private var settings
    @Environment(HubNavigation.self) private var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(NursingTimerStore.self) private var nursingTimer
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingAsk = false
    @State private var activeSheet: RootSheet?
    /// True between a sheet starting to close and its `onDismiss`, so a
    /// queued request waits for the close animation instead of colliding.
    @State private var sheetIsClosing = false
    /// Foreground fallback while silent push is not yet confirmed working
    /// — see `startForegroundSyncPollingIfNeeded()`.
    @State private var foregroundPollTask: Task<Void, Never>?
    /// Full-width iPad: a sidebar replaces the floating bottom tab bar.
    @Environment(\.hubIPadWide) private var iPadWide

    var body: some View {
        @Bindable var hub = navigation
        Group {
            if iPadWide {
                iPadSidebarLayout
            } else if #available(iOS 18.0, *) {
                TabView(selection: $hub.tab) {
                    tabs
                }
                // The custom SageTabBar replaces the system bar.
                // `.sidebarAdaptable` also opens a sidebar in iPad landscape,
                // so both navigators appeared at once (QA, Dec 2).
                .tabViewStyle(.tabBarOnly)
            } else {
                TabView(selection: $hub.tab) {
                    tabs
                }
            }
        }
        // One item-driven sheet for Ask, Week in Review, Sunday reset, and
        // the trial offer. Several `.sheet(isPresented:)` on one view can
        // fight when two fire together (e.g. a Sunday notification tap and
        // the trial offer); here the extra request waits and opens after
        // the current sheet closes.
        .sheet(item: activeSheetBinding, onDismiss: { presentNextSheetIfNeeded() }) { sheet in
            switch sheet {
            case .ask:
                // `AskView` owns its own `.presentationDetents` and background
                // — it opens at `.medium` and expands to `.large` on swipe-up
                // or when typing.
                AskView()
            case .weeklyReview:
                WeekInReviewView()
            case .sundayReset:
                SundayResetView()
            case .trialOffer:
                TrialOfferView()
            }
        }
        .onChange(of: sheetRequests, initial: true) { _, _ in
            syncActiveSheet()
        }
        // Home's mic button: open Ask (it starts listening on its own).
        .onChange(of: navigation.requestAskListening) { _, requested in
            if requested { showingAsk = true }
        }
        .onChange(of: navigation.showAsk) { _, requested in
            if requested {
                navigation.showAsk = false
                showingAsk = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            // Travel with the app open: "today", ages, and counts follow the
            // phone's new time zone right away.
            adoptCurrentTimeZoneIfChanged()
            jack.recomputeFromCache()
            schedule.reloadAnchor()
            // Date-only due dates are held as noon on their day in the
            // phone's zone, so re-read the lists in the new zone.
            Task { await reminders.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            Task {
                await reminders.refresh()
                schedule.reloadAnchor()
            }
        }
        .task {
            // Covers cold launch: `onChange(of: scenePhase)` below only
            // fires on a later transition into `.active`, not the initial
            // value a fresh launch already has.
            consumePendingSharedRecipe()
            await jackNativeLog.drainPendingWidgetLogs()
            await jack.restoreIfNeeded()
            jackNativeLog.refreshWidgetSnapshots()
            notifications.scheduleAppRefresh()
            await notifications.reschedule(reminders: reminders, settings: settings)
            await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
            await notifications.rescheduleMorningBrief(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
            await notifications.rescheduleSundayReset(settings: settings)
            TodayWidgetSummaryWriter.write(reminders: reminders, schedule: schedule)
            syncFeedLiveActivity()
            PartnerHeadsUpMonitor.shared.start(familySync: familySync, settings: settings, familyProfile: familyProfile)
            PartnerHeadsUpMonitor.shared.remindersChanged(reminders.todos + reminders.groceryItems, hasLoaded: reminders.hasLoaded)
            startForegroundSyncPollingIfNeeded()
        }
        .onChange(of: nursingSessionKey) { _, _ in
            syncFeedLiveActivity()
        }
        .onChange(of: settings.feedLiveActivityEnabled) { _, _ in
            syncFeedLiveActivity()
        }
        .onChange(of: schedule.events.count) { _, _ in
            TodayWidgetSummaryWriter.write(reminders: reminders, schedule: schedule)
        }
        .onChange(of: reminders.revision) { _, _ in
            PartnerHeadsUpMonitor.shared.remindersChanged(reminders.todos + reminders.groceryItems, hasLoaded: reminders.hasLoaded)
            Task {
                await notifications.reschedule(reminders: reminders, settings: settings)
                await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                await notifications.rescheduleMorningBrief(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                await notifications.rescheduleSundayReset(settings: settings)
                TodayWidgetSummaryWriter.write(reminders: reminders, schedule: schedule)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                consumePendingSharedRecipe()
                Task {
                    await jackNativeLog.drainPendingWidgetLogs()
                    jackNativeLog.refreshWidgetSnapshots()
                    // Reset the zone before re-reading lists, so date-only due
                    // dates are placed on their day in the phone's new zone.
                    adoptCurrentTimeZoneIfChanged()
                    await reminders.refresh()
                    schedule.reloadAnchor()
                    family.refresh()
                    await jack.refreshIfSignedIn()
                    await entitlements.refreshOnForeground()
                    // Still catch up on foreground: a silent push can be
                    // delayed or missed, and reminders / calendar are not
                    // delivered that way.
                    await milestonePhotos.fetchAll()
                    // Lets a registration or subscription-save failure
                    // retry each time the app comes forward, instead of
                    // only on the next cold launch. No-ops while
                    // `FeatureFlags.cloudKitPushEnabled` is off, same as
                    // everywhere else this is called.
                    await familyCloud.ensureCloudKitSubscriptions()
                    notifications.scheduleAppRefresh()
                    await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                    await notifications.rescheduleMorningBrief(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                    await notifications.rescheduleSundayReset(settings: settings)
                    TodayWidgetSummaryWriter.write(reminders: reminders, schedule: schedule)
                }
                startForegroundSyncPollingIfNeeded()
            case .background:
                // Lock Screen widgets read the app-group snapshot directly;
                // make sure it reflects whatever this session last touched
                // before iOS suspends the app and the widget starts relying
                // on its own 15-minute timeline cadence to notice anything
                // new (see `BrightDoorTimelineSchedule`).
                Task {
                    await jackNativeLog.drainPendingWidgetLogs()
                    jackNativeLog.refreshWidgetSnapshots()
                }
                foregroundPollTask?.cancel()
                foregroundPollTask = nil
            default:
                break
            }
        }
        .alert("Something went wrong", isPresented: errorPresented) {
            // The binding's setter already clears the shown error when the
            // alert closes; clearing here too would also dismiss the next,
            // never-shown error from another store.
            Button("OK", role: .cancel) {}
        } message: {
            Text(activeError ?? "")
        }
        .overlay {
            if navigation.coachStep != nil {
                CoachMarksOverlay()
            }
        }
    }

    @ViewBuilder
    private var tabs: some View {
        HomeView()
            .modifier(SageTabBarInset(onAsk: { showingAsk = true }))
            .toolbar(.hidden, for: .tabBar)
            .tabItem { Label("Home", systemImage: "house.fill") }
            .tag(HubTab.home)

        GroceriesView()
            .modifier(SageTabBarInset(onAsk: { showingAsk = true }))
            .toolbar(.hidden, for: .tabBar)
            .tabItem { Label("Groceries+", systemImage: "cart.fill") }
            .badge(reminders.incompleteGroceryCount)
            .tag(HubTab.groceries)

        TodosView()
            .modifier(SageTabBarInset(onAsk: { showingAsk = true }))
            .toolbar(.hidden, for: .tabBar)
            .tabItem { Label("To-Dos", systemImage: "checklist") }
            .badge(reminders.overdueCount)
            .tag(HubTab.todos)

        ScheduleView()
            .modifier(SageTabBarInset(onAsk: { showingAsk = true }))
            .toolbar(.hidden, for: .tabBar)
            .tabItem { Label("Schedule", systemImage: "calendar") }
            .tag(HubTab.schedule)

        JackView()
            .modifier(SageTabBarInset(onAsk: { showingAsk = true }))
            .toolbar(.hidden, for: .tabBar)
            .tabItem { Label("Kids", systemImage: "figure.and.child.holdinghands") }
            .tag(HubTab.kids)
    }

    private var activeError: String? {
        reminders.errorMessage ?? schedule.errorMessage ?? family.errorMessage ?? wifi.errorMessage ?? milestonePhotos.errorMessage
            ?? familyCloud.errorMessage ?? familySync.errorMessage
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { activeError != nil },
            set: { if !$0 { clearError() } }
        )
    }

    /// Fallback for the "no silent push" gap called out where `.active`
    /// catches up above: nothing tells this device a partner changed the
    /// family zone until the app backgrounds and re-foregrounds unless
    /// push is both enabled *and* actually working on this device. Polling
    /// `familySync` every 60 seconds while the app stays open closes most
    /// of that gap cheaply — one loop, cancelled the instant the scene
    /// backgrounds (see the `.background` case above), never left running
    /// twice over. Keeps running (even with the flag on) until
    /// `FamilyCloudPushReadiness.shouldPollForeground` says push is fully
    /// working — registration succeeded *and* the subscription this device
    /// needs is confirmed saved — so a failed registration or subscription
    /// save doesn't leave a silent gap with nothing covering it.
    /// Identifies the running nursing session (nil when none), so a start
    /// or stop flips the feed Live Activity.
    private var nursingSessionKey: String? {
        guard let session = nursingTimer.session else { return nil }
        return "\(session.kidID)-\(session.startedAt.timeIntervalSince1970)"
    }

    /// Settings > Notifications > Engagement "Feed timer Live Activity":
    /// mirrors the phone's nursing timer on the Lock Screen / Dynamic Island.
    private func syncFeedLiveActivity() {
        guard settings.feedLiveActivityEnabled, let session = nursingTimer.session else {
            LiveActivityManager.shared.endFeedActivities()
            return
        }
        let kid = familyProfile.profile?.kids.first { $0.id == session.kidID }
        let rawName = kid?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        LiveActivityManager.shared.startFeed(
            childName: rawName.isEmpty ? "Baby" : rawName,
            childID: session.kidID,
            startedAt: session.startedAt
        )
    }

    private func consumePendingSharedRecipe() {
        guard let pending = BrightDoorSharedRecipeStore.consume() else { return }
        navigation.pendingSharedRecipe = pending
        navigation.tab = .groceries
    }

    private func startForegroundSyncPollingIfNeeded() {
        guard FamilyCloudPushReadiness.shouldPollForeground(
            pushFlagEnabled: FeatureFlags.cloudKitPushEnabled,
            registrationSucceeded: familyCloud.hasRegisteredForRemoteNotifications,
            subscriptionReady: familyCloud.isPushSubscriptionReady
        ), foregroundPollTask == nil else { return }
        foregroundPollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                await familySync.fetchAll()
            }
        }
    }

    private func clearError() {
        if reminders.errorMessage != nil {
            reminders.errorMessage = nil
        } else if schedule.errorMessage != nil {
            schedule.errorMessage = nil
        } else if family.errorMessage != nil {
            family.errorMessage = nil
        } else if wifi.errorMessage != nil {
            wifi.errorMessage = nil
        } else if milestonePhotos.errorMessage != nil {
            milestonePhotos.errorMessage = nil
        } else if familyCloud.errorMessage != nil {
            familyCloud.errorMessage = nil
        } else {
            familySync.errorMessage = nil
        }
    }
}

/// Attaches the floating `SageTabBar` as a bottom overlay on each tab,
/// outside that tab's `NavigationStack`. A `safeAreaInset` on the `TabView`
/// or on the stack itself does not reliably shrink the inner `List` /
/// `ScrollView` (UIKit hosts those controllers), which is why Accessibility
/// XL first-paint still drew Home/Kids tiles under the bar after a
/// constant inset on those scroll views (ui10). Instead the bar is
/// overlaid, its rendered height (pill + 4pt gap)
/// is measured, and the tab content is physically padded by that amount
/// so the stack — and every pushed screen — ends above the bar.
private struct SageTabBarInset: ViewModifier {
    @Environment(ReminderStore.self) private var reminders
    @Environment(HubNavigation.self) private var navigation
    var onAsk: () -> Void
    @State private var barHeight: CGFloat = SageMetrics.tabBarClearance

    func body(content: Content) -> some View {
        @Bindable var hub = navigation
        content
            .environment(\.sageTabBarHeight, barHeight)
            .padding(.bottom, barHeight)
            .overlay(alignment: .bottom) {
                SageTabBar(
                    selection: $hub.tab,
                    groceryBadge: reminders.incompleteGroceryCount,
                    todosBadge: reminders.overdueCount,
                    onAsk: onAsk
                )
                // The overlay already sits inside the bottom safe area, so
                // adding .safeAreaPadding(.bottom) here double-counted the
                // home-indicator inset and left a large empty gap below the bar.
                .padding(.bottom, 4)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: SageTabBarHeightKey.self, value: geo.size.height)
                    }
                }
            }
            .onPreferenceChange(SageTabBarHeightKey.self) { height in
                guard height > 1, abs(height - barHeight) > 0.5 else { return }
                Task { @MainActor in
                    barHeight = height
                }
            }
    }
}

/// The Nordic Sage floating tab bar: a frosted, rounded pill that replaces
/// the system tab bar (hidden per-tab via `.toolbar(.hidden, for: .tabBar)`
/// above) while keeping the exact same tabs, order, and badges — plus the
/// Ask (sparkle) button docked at its trailing end instead of floating
/// separately over tab content.
private struct SageTabBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: HubTab
    var groceryBadge: Int
    var todosBadge: Int
    var onAsk: () -> Void

    private struct Item {
        let tab: HubTab
        let title: String
        let systemImage: String
        let identifier: String
        /// Spoken label when the short bar title abbreviates the full name.
        var accessibilityTitle: String? = nil
    }

    private let items: [Item] = [
        Item(tab: .home, title: "Home", systemImage: "house.fill", identifier: "tab-home"),
        Item(tab: .groceries, title: "Groceries+", systemImage: "cart.fill", identifier: "tab-groceries", accessibilityTitle: "Groceries and household goods"),
        Item(tab: .todos, title: "To-Dos", systemImage: "checklist", identifier: "tab-todos"),
        Item(tab: .schedule, title: "Schedule", systemImage: "calendar", identifier: "tab-schedule"),
        Item(tab: .kids, title: "Kids", systemImage: "figure.and.child.holdinghands", identifier: "tab-kids")
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.tab) { item in
                tabButton(item)
            }
            askButton
        }
        .padding(6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay {
            // No heavy border at night (item 2) — the frosted material
            // already separates the bar from whatever's scrolled underneath
            // it on the dark canvas without a bright white hairline.
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.04 : 0.18), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.04 : 0.16), radius: 16, y: 6)
        .padding(.horizontal, 14)
        // On iPad (and a wide Split View) the pill used to stretch edge to
        // edge, with six huge tap targets a thumb-width apart. Cap it to a
        // phone-like width and center it; on an iPhone it never reaches the cap.
        .frame(maxWidth: 560)
    }

    /// Docked in the tab bar's own row instead of floating over tab
    /// content — a separately floating Ask button used to drift over the
    /// Kids "Today" chart/pills mid-scroll with no reliable way to keep it
    /// clear of content; living in the bar means it never overlaps anything.
    private var askButton: some View {
        Button(action: onAsk) {
            Image(systemName: "sparkles")
                .font(.system(size: 17, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(
                    // Was an amber circle — TestFlight 8301 called it out
                    // as not matching the rest of the app; sage is the
                    // app's one consistent brand accent (and already the
                    // selected-tab tint right next to this button), so
                    // this matches it instead of standing apart in orange.
                    LinearGradient(
                        colors: [HubColor.sage, HubColor.sage.opacity(0.82)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Circle()
                )
                .shadow(color: HubColor.sage.opacity(0.35), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask")
        .accessibilityIdentifier("tab-ask")
        .accessibilityShowsLargeContentViewer {
            Label("Ask", systemImage: "sparkles")
        }
        .coachAnchor("global.ask")
    }

    private func tabButton(_ item: Item) -> some View {
        let isSelected = selection == item.tab
        let badge = badgeCount(for: item.tab)
        return Button {
            selection = item.tab
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: item.systemImage)
                        .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                    if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            // Dark mode only — see `SagePrimaryButtonStyle`'s
                            // doc comment in `SageKit.swift`.
                            .background(colorScheme == .dark ? HubColor.terracotta.deepened(by: 0.2, scheme: .dark) : HubColor.terracotta, in: Capsule())
                            .offset(x: 11, y: -6)
                    }
                }
                Text(item.title)
                    .font(.system(size: 10.5, weight: isSelected ? .bold : .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(isSelected ? HubColor.ink : HubColor.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(HubColor.sage.opacity(0.22))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.accessibilityTitle ?? item.title)
        .accessibilityValue(badge > 0 ? "\(badge)" : "")
        .accessibilityIdentifier(item.identifier)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // The bar's text is fixed-size like the system tab bar, so at the
        // accessibility text sizes a long press shows the large version.
        .accessibilityShowsLargeContentViewer {
            Label(item.title, systemImage: item.systemImage)
        }
    }

    private func badgeCount(for tab: HubTab) -> Int {
        switch tab {
        case .groceries: groceryBadge
        case .todos: todosBadge
        case .home, .schedule, .kids: 0
        }
    }
}

// MARK: - Root sheet

/// The sheets `RootTabView` presents, in the order they're offered when
/// more than one is requested at once.
enum RootSheet: String, Identifiable, CaseIterable {
    case ask
    case sundayReset
    case weeklyReview
    case trialOffer

    var id: String { rawValue }

    /// The first requested sheet in priority order, or nil.
    static func next(requests: [RootSheet: Bool]) -> RootSheet? {
        allCases.first { requests[$0] == true }
    }
}

extension RootTabView {
    /// Every sheet flag, so one `onChange` notices any new request.
    fileprivate var sheetRequests: [Bool] {
        RootSheet.allCases.map { isRequested($0) }
    }

    fileprivate func isRequested(_ sheet: RootSheet) -> Bool {
        switch sheet {
        case .ask: return showingAsk
        case .sundayReset: return navigation.showSundayReset
        case .weeklyReview: return navigation.showWeeklyReview
        case .trialOffer: return navigation.showTrialOffer
        }
    }

    fileprivate func clearRequest(_ sheet: RootSheet) {
        switch sheet {
        case .ask: showingAsk = false
        case .sundayReset: navigation.showSundayReset = false
        case .weeklyReview: navigation.showWeeklyReview = false
        case .trialOffer: navigation.showTrialOffer = false
        }
    }

    fileprivate var activeSheetBinding: Binding<RootSheet?> {
        Binding(
            get: { activeSheet },
            set: { newValue in
                if newValue == nil, let current = activeSheet {
                    beginClosing()
                    clearRequest(current)
                }
                activeSheet = newValue
            }
        )
    }

    /// Opens the first requested sheet when nothing is showing, and closes
    /// the showing one if its flag was cleared from elsewhere.
    fileprivate func syncActiveSheet() {
        if let current = activeSheet {
            if !isRequested(current) {
                beginClosing()
                activeSheet = nil
            }
            return
        }
        guard !sheetIsClosing else { return }
        activeSheet = RootSheet.next(requests: Dictionary(uniqueKeysWithValues: RootSheet.allCases.map { ($0, isRequested($0)) }))
    }

    /// Marks a sheet as closing, with a fallback in case `onDismiss` never
    /// arrives (e.g. a sheet cleared before it finished presenting), so a
    /// stuck flag can never block Ask or the other sheets.
    fileprivate func beginClosing() {
        sheetIsClosing = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if sheetIsClosing {
                presentNextSheetIfNeeded()
            }
        }
    }

    /// `JackStore` is built once at launch with a snapshot of
    /// `Calendar.current`; after a time-zone change (travel), swap in the
    /// phone's current calendar so day boundaries match local midnight.
    fileprivate func adoptCurrentTimeZoneIfChanged() {
        NSTimeZone.resetSystemTimeZone()
        let current = Calendar.current
        if jack.calendar.timeZone.identifier != current.timeZone.identifier {
            jack.calendar = current
        }
    }

    fileprivate func presentNextSheetIfNeeded() {
        sheetIsClosing = false
        guard activeSheet == nil else { return }
        syncActiveSheet()
    }
}


// MARK: - iPad sidebar

extension RootTabView {
    /// iPad (regular width): a persistent sidebar on the left with the five
    /// sections and the assistant button, and the selected section beside
    /// it. Replaces the floating bottom tab bar, which is an iPhone pattern.
    var iPadSidebarLayout: some View {
        HStack(spacing: 0) {
            IPadSidebar(onAsk: { showingAsk = true })
                .frame(width: 248)
            Divider()
            iPadDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(HubBackground())
    }

    @ViewBuilder
    private var iPadDetail: some View {
        switch navigation.tab {
        case .home: HomeView()
        case .groceries: GroceriesView()
        case .todos: TodosView()
        case .schedule: ScheduleView()
        case .kids: JackView()
        }
    }
}

/// Left sidebar for the iPad layout. Uses the same `tab-*` accessibility
/// identifiers as the iPhone tab bar so navigation works the same way.
private struct IPadSidebar: View {
    @Environment(HubNavigation.self) private var navigation
    @Environment(ReminderStore.self) private var reminders
    @Environment(\.colorScheme) private var colorScheme
    var onAsk: () -> Void

    private struct Item {
        let tab: HubTab
        let title: String
        let systemImage: String
        let identifier: String
        /// Spoken label when the short title abbreviates the full name.
        var accessibilityTitle: String? = nil
    }

    private let items: [Item] = [
        Item(tab: .home, title: "Home", systemImage: "house.fill", identifier: "tab-home"),
        Item(tab: .groceries, title: "Groceries+", systemImage: "cart.fill", identifier: "tab-groceries", accessibilityTitle: "Groceries and household goods"),
        Item(tab: .todos, title: "To-Dos", systemImage: "checklist", identifier: "tab-todos"),
        Item(tab: .schedule, title: "Schedule", systemImage: "calendar", identifier: "tab-schedule"),
        Item(tab: .kids, title: "Kids", systemImage: "figure.and.child.holdinghands", identifier: "tab-kids")
    ]

    private func badge(for tab: HubTab) -> Int {
        switch tab {
        case .groceries: return reminders.incompleteGroceryCount
        case .todos: return reminders.overdueCount
        default: return 0
        }
    }

    var body: some View {
        @Bindable var hub = navigation
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image("BrightDoorLogo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                Text("BrightDoor")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(HubColor.ink)
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 18)

            ForEach(items, id: \.tab) { item in
                sidebarRow(item, selection: $hub.tab)
            }

            Spacer(minLength: 12)

            Button(action: onAsk) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(HubColor.sage, in: Circle())
                    Text("Ask BrightDoor")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(HubColor.ink)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(HubColor.sage.opacity(colorScheme == .dark ? 0.22 : 0.12))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tab-ask")
            .accessibilityLabel("Ask BrightDoor")
            .padding(.horizontal, 12)
            .padding(.bottom, 18)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(HubColor.sage.opacity(colorScheme == .dark ? 0.10 : 0.07))
    }

    private func sidebarRow(_ item: Item, selection: Binding<HubTab>) -> some View {
        let selected = selection.wrappedValue == item.tab
        let count = badge(for: item.tab)
        return Button {
            selection.wrappedValue = item.tab
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.systemImage)
                    .font(.body.weight(.semibold))
                    .frame(width: 28)
                Text(item.title)
                    .font(.body.weight(selected ? .semibold : .medium))
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(selected ? HubColor.sage : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(selected ? Color.white : HubColor.sage))
                }
            }
            .foregroundStyle(selected ? Color.white : HubColor.ink)
            .padding(.horizontal, 12)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? HubColor.sage : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .accessibilityLabel(item.accessibilityTitle ?? item.title)
        .accessibilityValue(count > 0 ? "\(count)" : "")
        .accessibilityIdentifier(item.identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
