import StoreKit
import SwiftUI

/// BrightDoor Premium paywall. Lists the yearly and monthly plans through
/// StoreKit's own `SubscriptionStoreView` (iOS 17); yearly is first in
/// `Entitlements.productIDs` so it's the plan shown pre-selected. Restore
/// and the Terms/Privacy footer links are StoreKit's built-in UI — nothing
/// here talks to a server.
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var showManageSubscriptions = false

    var body: some View {
        NavigationStack {
            SubscriptionStoreView(productIDs: Entitlements.productIDs) {
                PaywallMarketingContent()
            }
            .subscriptionStoreControlStyle(.prominentPicker)
            .storeButton(.visible, for: .restorePurchases)
            .subscriptionStorePolicyDestination(url: LegalLinks.termsOfServiceURL, for: .termsOfService)
            .subscriptionStorePolicyDestination(url: LegalLinks.privacyPolicyURL, for: .privacyPolicy)
            .navigationTitle("BrightDoor Premium")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Manage") { showManageSubscriptions = true }
                }
            }
            .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
        }
    }
}

private struct PaywallMarketingContent: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Looking ahead, the Tonight plan, pediatrician PDFs, monthly recaps, extra caregivers, unlimited Ask, and themes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Logging, lists, groceries, and the calendar stay free, always.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }
}

#Preview("Paywall") {
    PaywallView()
        .hubPreview()
}
