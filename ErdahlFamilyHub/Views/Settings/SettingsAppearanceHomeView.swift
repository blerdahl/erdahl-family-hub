import SwiftUI

/// Settings > Appearance & Home: light/dark appearance, and the
/// mental-load balance card on Home.
struct SettingsAppearanceHomeView: View {
    @Environment(HubSettings.self) private var settings
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showPaywall = false

    var body: some View {
        Form {
            appearanceSection
            mentalLoadSection
        }
        .navigationTitle("Appearance & Home")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("Appearance", selection: appearanceModeBinding) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        } header: {
            HStack {
                Text("Appearance")
                Spacer()
                InfoButton(
                    title: "Appearance",
                    message: "System follows the device appearance. Light and Dark stay fixed, even in daylight or at night. This stays on this phone."
                )
            }
        }
    }

    private var mentalLoadSection: some View {
        Section {
            if entitlements.isUnlocked(.mentalLoadView) {
                NavigationLink {
                    MentalLoadBalanceView()
                } label: {
                    Label("Mental-load balance", systemImage: "chart.bar.fill")
                }
                Toggle("Show on Home", isOn: mentalLoadHomeVisibleBinding)
            } else {
                Button {
                    showPaywall = true
                } label: {
                    Label("Mental-load balance", systemImage: "lock.fill")
                }
            }
        } header: {
            Text("Home")
        } footer: {
            Text("Who's noticed, planned, and finished tasks over the last week or month. Private to this phone unless you turn on Home.")
        }
    }

    private var appearanceModeBinding: Binding<AppearanceMode> {
        Binding(
            get: { settings.appearanceMode },
            set: { settings.setAppearanceMode($0) }
        )
    }

    private var mentalLoadHomeVisibleBinding: Binding<Bool> {
        Binding(
            get: { settings.mentalLoadHomeVisible },
            set: { settings.setMentalLoadHomeVisible($0) }
        )
    }
}

#Preview("Settings Appearance & Home") {
    NavigationStack {
        SettingsAppearanceHomeView()
    }
    .hubPreview()
}
