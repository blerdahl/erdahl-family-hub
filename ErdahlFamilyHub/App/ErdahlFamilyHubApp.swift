import EventKit
import SwiftUI

/// One EventKit store for the whole app. Apple expects a single `EKEventStore`
/// so Reminders and Calendar stay consistent.
@MainActor
final class AppGraph {
    let settings: HubSettings
    let reminders: ReminderStore
    let schedule: CalendarStore
    let family: FamilyStore
    let wifi: WiFiCredentialStore
    let jack: JackStore

    init(defaults: UserDefaults = .standard) {
        let eventStore = EKEventStore()
        settings = HubSettings(defaults: defaults)
        reminders = ReminderStore(eventStore: eventStore, settings: settings)
        schedule = CalendarStore(eventStore: eventStore, settings: settings)
        family = FamilyStore(settings: settings)
        wifi = WiFiCredentialStore()
        jack = JackStore(client: HuckleberryFirebaseClient(), credentials: HuckleberryCredentialStore())
    }
}

@main
struct ErdahlFamilyHubApp: App {
    @State private var graph: AppGraph

    init() {
        _graph = State(initialValue: AppGraph())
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
        RootTabView()
            .environment(graph.settings)
            .environment(graph.reminders)
            .environment(graph.schedule)
            .environment(graph.family)
            .environment(graph.wifi)
            .environment(graph.jack)
            .tint(.accentColor)
            .fontDesign(.rounded)
    }
}

#Preview {
    RootView(graph: AppGraph(defaults: UserDefaults(suiteName: "ErdahlFamilyHubPreview") ?? .standard))
}
