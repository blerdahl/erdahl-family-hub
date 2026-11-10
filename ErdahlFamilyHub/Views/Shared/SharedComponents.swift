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
                        SageToolbarIcon(systemName: "gearshape")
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

struct HouseholdIdentityPrompt: View {
    var adults: [FamilyAdultProfile]
    var message: String
    var choose: (HouseholdPerson) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(Array(adults.enumerated()), id: \.element.id) { index, adult in
                    if index == 0 {
                        Button("I’m \(adult.name)") {
                            choose(HouseholdPerson(adultID: adult.id))
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("I’m \(adult.name)") {
                            choose(HouseholdPerson(adultID: adult.id))
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
