import SwiftUI

struct SettingsSheetModifier: ViewModifier {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(JackStore.self) private var jack
    @State private var showSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: {
                Task {
                    await reminders.refresh()
                    schedule.reloadAnchor()
                    family.refresh()
                    await jack.refreshIfSignedIn()
                }
            }) {
                NavigationStack {
                    SettingsView()
                }
                .presentationDragIndicator(.visible)
            }
    }
}

extension View {
    func hubSettings() -> some View {
        modifier(SettingsSheetModifier())
    }
}
