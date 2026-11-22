import SwiftUI
import StoreKit

/// One-time nudge shown right after the tab-by-tab coach marks finish for
/// the first time (`CoachMarksOverlay.finish()`), when Premium isn't
/// already active. `HubSettings.hasShownTrialOffer` makes sure this never
/// appears again, even when the tour is replayed from Settings. Presented
/// as a sheet from `RootTabView`, same pattern as `PaywallView` elsewhere.
struct TrialOfferView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntitlementStore.self) private var entitlements
    @State private var showPaywall = false
    /// Only promise a free trial once StoreKit confirms this Apple ID can
    /// still get it (same check as `PaywallView`); a resubscriber sees
    /// plain Premium copy instead.
    @State private var isEligibleForFreeTrial = false

    private let benefits = [
        "Full history beyond 7 days",
        "Pediatrician & Baby Book PDFs",
        "Unlimited Ask"
    ]

    var body: some View {
        VStack(spacing: 20) {
            symbolBadge

            VStack(spacing: 8) {
                Text(isEligibleForFreeTrial ? "Try BrightDoor Premium free for 14 days" : "Get more with BrightDoor Premium")
                    .font(.title3.weight(.bold))
                    .fontDesign(.serif)
                    .foregroundStyle(HubColor.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(isEligibleForFreeTrial ? "No charge until the trial ends. Cancel anytime." : "Cancel anytime.")
                    .font(.subheadline)
                    .foregroundStyle(HubColor.ink.opacity(0.7))
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 12) {
                ForEach(benefits, id: \.self) { benefit in
                    benefitRow(benefit)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sageCard(radius: SageMetrics.tileRadius, fill: HubColor.amber.opacity(0.08))

            VStack(spacing: 12) {
                Button(isEligibleForFreeTrial ? "Start free trial" : "See Premium") { showPaywall = true }
                    .buttonStyle(.sagePrimary)
                    .accessibilityIdentifier("tour.trialOffer.start")
                Button("Not now") { dismiss() }
                    .buttonStyle(.sageSecondary)
                    .accessibilityIdentifier("tour.trialOffer.notNow")
            }
        }
        .padding(24)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background(HubBackground())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tour.trialOffer")
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .task {
            await entitlements.loadProducts()
            let yearly = entitlements.products.first { $0.id == Entitlements.yearlyProductID }
            isEligibleForFreeTrial = await PaywallView.isEligibleForIntroOffer(yearly)
        }
    }

    private func benefitRow(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HubColor.sage)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(HubColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var symbolBadge: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 32, weight: .semibold))
            .foregroundStyle(HubColor.amber)
            .frame(width: 80, height: 80)
            .background(HubColor.amber.opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }
}

#Preview("Trial Offer") {
    TrialOfferView()
        .hubPreview()
}
