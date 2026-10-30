import Combine
import EventKit
import SwiftUI

struct RootTabView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(WiFiCredentialStore.self) private var wifi
    @Environment(JackStore.self) private var jack
    @Environment(HubSettings.self) private var settings
    @Environment(HubNavigation.self) private var navigation
    @Environment(TaskNotificationScheduler.self) private var notifications
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingAsk = false

    var body: some View {
        @Bindable var hub = navigation
        ZStack(alignment: .bottomTrailing) {
            TabView(selection: $hub.tab) {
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
                    .tabItem { Label("Jack", systemImage: "figure.and.child.holdinghands") }
                    .tag(HubTab.jack)

                FamilyView()
                    .tabItem { Label("Family", systemImage: "person.2.fill") }
                    .tag(HubTab.family)

                WiFiView()
                    .tabItem { Label("Wi-Fi", systemImage: "wifi") }
                    .tag(HubTab.wifi)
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
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            Task {
                await reminders.refresh()
                schedule.reloadAnchor()
            }
        }
        .task {
            await jack.restoreIfNeeded()
            notifications.scheduleAppRefresh()
            await notifications.reschedule(reminders: reminders, settings: settings)
        }
        .onChange(of: reminders.revision) { _, _ in
            Task {
                await notifications.reschedule(reminders: reminders, settings: settings)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await reminders.refresh()
                schedule.reloadAnchor()
                family.refresh()
                await jack.refreshIfSignedIn()
                notifications.scheduleAppRefresh()
            }
        }
        .alert("Something went wrong", isPresented: errorPresented) {
            Button("OK", role: .cancel) { clearError() }
        } message: {
            Text(activeError ?? "")
        }
    }

    private var activeError: String? {
        reminders.errorMessage ?? schedule.errorMessage ?? family.errorMessage ?? wifi.errorMessage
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
        } else {
            wifi.errorMessage = nil
        }
    }
}
