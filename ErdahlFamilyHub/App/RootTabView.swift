import Combine
import EventKit
import SwiftUI

struct RootTabView: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(WiFiCredentialStore.self) private var wifi
    @Environment(JackStore.self) private var jack
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            GroceriesView()
                .tabItem { Label("Groceries", systemImage: "cart.fill") }
                .badge(reminders.incompleteGroceryCount)

            TodosView()
                .tabItem { Label("To-Dos", systemImage: "checklist") }
                .badge(reminders.overdueCount)

            ScheduleView()
                .tabItem { Label("Schedule", systemImage: "calendar") }

            JackView()
                .tabItem { Label("Jack", systemImage: "figure.and.child.holdinghands") }

            FamilyView()
                .tabItem { Label("Family", systemImage: "person.2.fill") }

            WiFiView()
                .tabItem { Label("Wi-Fi", systemImage: "wifi") }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            Task {
                await reminders.refresh()
                schedule.reloadAnchor()
            }
        }
        .task {
            await jack.restoreIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await reminders.refresh()
                schedule.reloadAnchor()
                family.refresh()
                await jack.refreshIfSignedIn()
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
