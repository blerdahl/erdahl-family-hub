import SwiftUI

struct SettingsSheetModifier: ViewModifier {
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
                    .accessibilityIdentifier("nav-settings")
                }
            }
            .hubSettingsSheet(isPresented: $showSettings)
    }
}

/// The Settings sheet itself (with its on-dismiss store refresh), without
/// the gear toolbar button `hubSettings()` adds — for a tab that instead
/// folds "Settings" into its own overflow `Menu` to keep its trailing
/// toolbar at 2 visible items (a 3rd+ item gets collapsed by the system
/// into a plain "…" that renders blank for custom `Label` icons like
/// `SageToolbarIcon`, TestFlight 8301 item 6). The caller owns the
/// `isPresented` binding and sets it from its own Menu button.
struct SettingsSheetContentModifier: ViewModifier {
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyStore.self) private var family
    @Environment(JackStore.self) private var jack
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: {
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

    func hubSettingsSheet(isPresented: Binding<Bool>) -> some View {
        modifier(SettingsSheetContentModifier(isPresented: isPresented))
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
