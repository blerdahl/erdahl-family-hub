import SwiftUI

/// One-time nudge shown right after the tab-by-tab coach marks finish for
/// the first time (`CoachMarksOverlay.finish()`), when Premium isn't
/// already active. `HubSettings.hasShownTrialOffer` makes sure this never
/// appears again, even when the tour is replayed from Settings. Presented
/// as a sheet from `RootTabView`, same pattern as `PaywallView` elsewhere.
struct TrialOfferView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showPaywall = false

    private let benefits = [
        "Full history beyond 7 days",
        "Pediatrician & Baby Book PDFs",
        "Unlimited Ask"
    ]

    var body: some View {
        VStack(spacing: 20) {
            symbolBadge

            VStack(spacing: 8) {
                Text("Try BrightDoor Premium free for 14 days")
                    .font(.title3.weight(.bold))
                    .fontDesign(.serif)
                    .foregroundStyle(HubColor.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("No charge until the trial ends. Cancel anytime.")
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
                Button("Start free trial") { showPaywall = true }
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
