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
    @Environment(HubSettings.self) private var settings
    @Environment(HubNavigation.self) private var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingAsk = false

    var body: some View {
        @Bindable var hub = navigation
        ZStack(alignment: .bottomTrailing) {
            Group {
                if #available(iOS 18.0, *) {
                    TabView(selection: $hub.tab) {
                        tabs
                    }
                    .tabViewStyle(.sidebarAdaptable)
                } else {
                    TabView(selection: $hub.tab) {
                        tabs
                    }
                }
            }

            AskFloatingButton {
                showingAsk = true
            }
            .padding(.trailing, 20)
            .padding(.bottom, 68)
        }
        .sheet(isPresented: $showingAsk) {
            AskView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $hub.showWeeklyReview) {
            WeekInReviewView()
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
            await jackNativeLog.drainPendingWidgetLogs()
            await jack.restoreIfNeeded()
            jackNativeLog.refreshWidgetSnapshots()
            notifications.scheduleAppRefresh()
            await notifications.reschedule(reminders: reminders, settings: settings)
            await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
        }
        .onChange(of: reminders.revision) { _, _ in
            Task {
                await notifications.reschedule(reminders: reminders, settings: settings)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task {
                    await jackNativeLog.drainPendingWidgetLogs()
                    jackNativeLog.refreshWidgetSnapshots()
                    await reminders.refresh()
                    schedule.reloadAnchor()
                    family.refresh()
                    await jack.refreshIfSignedIn()
                    // No aps-environment entitlement, so there's no silent push
                    // to tell us the other parent changed something in the
                    // family zone; catch up here instead, each time the app
                    // comes to the foreground.
                    await milestonePhotos.fetchAll()
                    notifications.scheduleAppRefresh()
                    await notifications.rescheduleWeeklySummary(reminders: reminders, schedule: schedule, jack: jack, settings: settings)
                }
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
            default:
                break
            }
        }
        .alert("Something went wrong", isPresented: errorPresented) {
            Button("OK", role: .cancel) { clearError() }
        } message: {
            Text(activeError ?? "")
        }
    }

    @ViewBuilder
    private var tabs: some View {
        HomeView()
            .tabItem { Label("Home", systemImage: "house.fill") }
            .tag(HubTab.home)

        GroceriesView()
            .tabItem { Label("Groceries", systemImage: "cart.fill") }
            .badge(reminders.incompleteGroceryCount)
            .tag(HubTab.groceries)

        TodosView()
            .tabItem { Label("To-Dos", systemImage: "checklist") }
            .badge(reminders.overdueCount)
            .tag(HubTab.todos)

        ScheduleView()
            .tabItem { Label("Schedule", systemImage: "calendar") }
            .tag(HubTab.schedule)

        JackView()
            .tabItem { Label("Kids", systemImage: "figure.and.child.holdinghands") }
            .tag(HubTab.kids)
    }

    private var activeError: String? {
        reminders.errorMessage ?? schedule.errorMessage ?? family.errorMessage ?? wifi.errorMessage ?? milestonePhotos.errorMessage
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { activeError != nil },
            set: { if !$0 { clearError() } }
        )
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
        } else {
            milestonePhotos.errorMessage = nil
        }
    }
}
