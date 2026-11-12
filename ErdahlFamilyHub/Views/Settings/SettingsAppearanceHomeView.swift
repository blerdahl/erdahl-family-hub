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
            nightModeSection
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
                SageSectionHeader("Appearance")
                Spacer()
                InfoButton(
                    title: "Appearance",
                    message: "System follows the device appearance. Light and Dark stay fixed, even in daylight or at night. This stays on this phone."
                )
            }
        }
    }

    private var nightModeSection: some View {
        Section {
            Picker("3 AM mode", selection: nightModeSettingBinding) {
                ForEach(NightModeSetting.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if settings.nightModeSetting == .auto {
                Picker("Starts", selection: nightModeStartBinding) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text(Self.hourLabel(hour)).tag(hour)
                    }
                }
                Picker("Ends", selection: nightModeEndBinding) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text(Self.hourLabel(hour)).tag(hour)
                    }
                }
            }
        } header: {
            HStack {
                SageSectionHeader("3 AM Mode")
                Spacer()
                InfoButton(
                    title: "3 AM Mode",
                    message: "Dims the app to an extra-low-brightness red-amber palette for late-night feeds — easier on the eyes (and on melatonin) than the normal palette. Off by default. Auto follows the hours below, which can span overnight (10 PM to 6 AM, for example). Always On and Always Off override the schedule until you change it back."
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
                    SageLabel("Mental-load balance", systemImage: "chart.bar.fill", tint: HubColor.sage)
                }
                Toggle("Show on Home", isOn: mentalLoadHomeVisibleBinding)
            } else {
                Button {
                    showPaywall = true
                } label: {
                    SageLabel("Mental-load balance", systemImage: "lock.fill", tint: HubColor.amber)
                }
            }
        } header: {
            SageSectionHeader("Home")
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

    private var nightModeSettingBinding: Binding<NightModeSetting> {
        Binding(
            get: { settings.nightModeSetting },
            set: { settings.setNightModeSetting($0) }
        )
    }

    private var nightModeStartBinding: Binding<Int> {
        Binding(
            get: { settings.nightModeStartHour },
            set: { settings.setNightModeHours(start: $0, end: settings.nightModeEndHour) }
        )
    }

    private var nightModeEndBinding: Binding<Int> {
        Binding(
            get: { settings.nightModeEndHour },
            set: { settings.setNightModeHours(start: settings.nightModeStartHour, end: $0) }
        )
    }

    private static func hourLabel(_ hour: Int) -> String {
        var components = DateComponents()
        components.hour = hour
        components.minute = 0
        let date = Calendar.current.date(from: components) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

#Preview("Settings Appearance & Home") {
    NavigationStack {
        SettingsAppearanceHomeView()
    }
    .hubPreview()
}
