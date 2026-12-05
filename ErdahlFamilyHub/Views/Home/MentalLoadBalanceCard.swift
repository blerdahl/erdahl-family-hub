import SwiftUI

/// Home card for the Mental-load balance view. Private by default: shown
/// only when `HubSettings.mentalLoadHomeVisible` is on (set from Settings),
/// on top of the `Entitlements.Feature.mentalLoadView` Premium gate so
/// turning the Home toggle on alone can't bypass the paywall. A private
/// look is always available from Settings via `MentalLoadBalanceView`.
struct MentalLoadBalanceCard: View {
    @Environment(ReminderStore.self) private var reminders
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(HubSettings.self) private var settings

    @State private var showingDetail = false

    private var adults: [FamilyAdultProfile] { familyProfile.profile?.adults ?? [] }

    var body: some View {
        if settings.mentalLoadHomeVisible && entitlements.isUnlocked(.mentalLoadView) && adults.count > 1 {
            HubSectionCard(icon: "chart.bar.fill", title: "Mental load", tint: HubColor.sectionFamily) {
                Button {
                    showingDetail = true
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HubColor.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("See mental load balance")
            } content: {
                Button {
                    showingDetail = true
                } label: {
                    MentalLoadBalanceContent(reminders: reminders, adults: adults)
                }
                .buttonStyle(.plain)
            }
            .sheet(isPresented: $showingDetail) {
                NavigationStack {
                    MentalLoadBalanceView()
                }
                .environment(\.hubSectionStyle, .card)
            }
        }
    }
}

#Preview("Mental load card") {
    MentalLoadBalanceCard()
        .padding()
        .hubPreview()
}
