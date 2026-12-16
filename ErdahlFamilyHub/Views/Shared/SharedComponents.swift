import SwiftUI

/// Adds the shared Settings gear as the rightmost trailing toolbar item,
/// plus the Settings sheet. Every root tab should go through `hubSettings()`
/// (or `hubSettings(isPresented:)`) rather than declaring its own gear, so
/// the button lands at the same screen position on every tab.
///
/// On iOS 26, trailing `ToolbarItem`s share one Liquid Glass capsule, so a
/// gear sitting next to "…" / Add / Share looks inset and sized differently
/// than a gear that is alone (TestFlight 27101). `ToolbarSpacer(.fixed)`
/// puts the gear in its own trailing group. iOS 17–25 have no grouping, so
/// the spacer is omitted there. The item uses a stable `id` so the system
/// does not reorder it against a tab's other trailing controls.
struct SettingsSheetModifier: ViewModifier {
    @Environment(\.hubLightToolbar) private var lightToolbar
    @State private var internalShowSettings = false
    var isPresented: Binding<Bool>? = nil

    private var showSettings: Binding<Bool> {
        isPresented ?? $internalShowSettings
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        // Branch at the View level (where `ViewBuilder` supports
        // `if #available`) rather than inside the `ToolbarContentBuilder`
        // closure, matching `sageBrandToolbar`.
        if #available(iOS 26, *) {
            content
                .toolbar {
                    if lightToolbar {
                        settingsItem
                            .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                        settingsItem
                    }
                }
                .hubSettingsSheet(isPresented: showSettings)
        } else {
            content
                .toolbar {
                    settingsItem
                }
                .hubSettingsSheet(isPresented: showSettings)
        }
    }

    @ToolbarContentBuilder
    private var settingsItem: some ToolbarContent {
        ToolbarItem(id: "hub.settings", placement: .topBarTrailing) {
            Button {
                showSettings.wrappedValue = true
            } label: {
                SageToolbarIcon(systemName: "gearshape", light: lightToolbar)
            }
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("nav-settings")
        }
    }
}

/// The Settings sheet itself (with its on-dismiss store refresh), without
/// the gear toolbar button `hubSettings()` adds — for a tab that already
/// presents Settings from its own state (deep links, empty-state buttons)
/// and just needs the sheet. Prefer `hubSettings(isPresented:)` when the
/// tab also needs the shared gear, so position stays consistent.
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

    /// Same as `hubSettings()`, but the caller owns presentation state —
    /// used by Home and Kids so deep links can still open Settings.
    func hubSettings(isPresented: Binding<Bool>) -> some View {
        modifier(SettingsSheetModifier(isPresented: isPresented))
    }

    func hubSettingsSheet(isPresented: Binding<Bool>) -> some View {
        modifier(SettingsSheetContentModifier(isPresented: isPresented))
    }
}

struct HouseholdIdentityPrompt: View {
    @Environment(\.homeWowType) private var wow
    var adults: [FamilyAdultProfile]
    var message: String
    var choose: (HouseholdPerson) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message)
                .font(wow ? .body : .subheadline)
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
