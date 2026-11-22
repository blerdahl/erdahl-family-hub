import StoreKit
import SwiftUI

/// BrightDoor Premium paywall. Lists the yearly and monthly plans through
/// StoreKit's own `SubscriptionStoreView` (iOS 17); yearly is first in
/// `Entitlements.subscriptionProductIDs` so it's the plan shown pre-selected.
/// The lifetime product is a non-consumable, not a subscription, so it
/// can't go in that same picker — it shows as its own row underneath,
/// bought directly through `EntitlementStore.purchase(_:)`. Restore and the
/// Terms/Privacy footer links are StoreKit's built-in UI — nothing here
/// talks to a server. The Free/Premium comparison above the product picker
/// is plain `Text`, so it still reads correctly even before
/// `EntitlementStore.products` has loaded (sandbox, offline, or ASC
/// subscriptions not configured yet).
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showManageSubscriptions = false
    @State private var isPurchasingLifetime = false
    /// Whether the signed-in Apple ID is actually eligible for the yearly
    /// plan's introductory offer — `false` (no trial copy shown) until the
    /// async StoreKit check below resolves, since showing "free trial" to a
    /// resubscriber who no longer qualifies is misleading and a plausible
    /// App Store review flag.
    @State private var isEligibleForFreeTrial = false

    var body: some View {
        NavigationStack {
            SubscriptionStoreView(productIDs: Entitlements.subscriptionProductIDs) {
                PaywallMarketingContent(
                    yearlyPriceText: yearlyPriceText,
                    monthlyPriceText: monthlyPriceText,
                    showsFreeTrial: isEligibleForFreeTrial
                )
            }
            .subscriptionStoreControlStyle(.prominentPicker)
            .storeButton(.visible, for: .restorePurchases)
            // Hide StoreKit's own round X; the toolbar "Close" is the one
            // close control (UI tests tap it via "paywall-close").
            .storeButton(.hidden, for: .cancellation)
            .subscriptionStorePolicyDestination(url: LegalLinks.termsOfServiceURL, for: .termsOfService)
            .subscriptionStorePolicyDestination(url: LegalLinks.privacyPolicyURL, for: .privacyPolicy)
            .safeAreaInset(edge: .bottom) {
                if let lifetimeProduct {
                    lifetimeRow(lifetimeProduct)
                }
            }
            .navigationTitle("BrightDoor Premium")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("paywall-close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Manage") { showManageSubscriptions = true }
                }
            }
            .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
        }
        .alert("Couldn't complete purchase", isPresented: purchaseErrorPresented) {
            Button("OK", role: .cancel) { entitlements.clearPurchaseError() }
        } message: {
            Text(entitlements.purchaseError ?? "")
        }
        .alert("Waiting for approval", isPresented: purchaseNoticePresented) {
            Button("OK", role: .cancel) { entitlements.clearPurchaseNotice() }
        } message: {
            Text(entitlements.purchaseNotice ?? "")
        }
        .task {
            await entitlements.loadProducts()
            isEligibleForFreeTrial = await Self.isEligibleForIntroOffer(yearlyProduct)
        }
    }

    private func lifetimeRow(_ product: Product) -> some View {
        Button {
            Task {
                isPurchasingLifetime = true
                await entitlements.purchase(product)
                isPurchasingLifetime = false
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lifetime — one-time purchase")
                        .font(.subheadline.weight(.semibold))
                    Text("Pay once, Premium forever. No subscription.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if isPurchasingLifetime {
                    ProgressView()
                } else {
                    Text(product.displayPrice)
                        .font(.subheadline.weight(.bold))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(.thinMaterial)
        }
        .buttonStyle(.plain)
        .disabled(isPurchasingLifetime)
        .accessibilityIdentifier("paywall-lifetime")
    }

    private var purchaseNoticePresented: Binding<Bool> {
        Binding(
            get: { entitlements.purchaseNotice != nil },
            set: { if !$0 { entitlements.clearPurchaseNotice() } }
        )
    }

    private var purchaseErrorPresented: Binding<Bool> {
        Binding(
            get: { entitlements.purchaseError != nil },
            set: { if !$0 { entitlements.clearPurchaseError() } }
        )
    }

    private var yearlyProduct: Product? {
        entitlements.products.first { $0.id == Entitlements.yearlyProductID }
    }

    private var monthlyProduct: Product? {
        entitlements.products.first { $0.id == Entitlements.monthlyProductID }
    }

    private var lifetimeProduct: Product? {
        entitlements.products.first { $0.id == Entitlements.lifetimeProductID }
    }

    /// `true` only when `product` both carries an introductory offer (per
    /// `Products.storekit`, only the yearly plan has one: a 14-day free
    /// trial) and the current Apple ID hasn't already used it — the one
    /// signal StoreKit exposes for "already used this subscription group's
    /// trial".
    static func isEligibleForIntroOffer(_ product: Product?) async -> Bool {
        guard let subscription = product?.subscription, subscription.introductoryOffer != nil else {
            return false
        }
        return await subscription.isEligibleForIntroOffer
    }

    private var yearlyPriceText: String {
        yearlyProduct.map { "\($0.displayPrice)/year" } ?? "$49.99/year"
    }

    private var monthlyPriceText: String {
        monthlyProduct?.displayPrice ?? "Monthly"
    }
}

private struct PaywallMarketingContent: View {
    var yearlyPriceText: String
    var monthlyPriceText: String
    var showsFreeTrial: Bool

    private let freeItems = [
        "All logging — feeds, diapers, sleep, and more",
        "Groceries, to-dos, and chores",
        "Schedule and partner sync for 2 parents",
        "Night mode and calendar smart-add",
        "7 days of history and charts",
        "3 Ask questions a day"
    ]

    private let premiumItems = [
        "Full history beyond 7 days",
        "Looking ahead, Tonight's plan, mental-load balance, monthly recap",
        "Pediatrician and Baby Book PDFs",
        "Unlimited Ask and on-device AI features",
        "Smart grocery & pantry suggestions",
        "Caregivers beyond 2",
        "Apple Watch logging"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(showsFreeTrial ? "Start your 14-day free trial" : "BrightDoor Premium")
                    .font(.title3.weight(.bold))
                    .fontDesign(.serif)
                Text(showsFreeTrial
                    ? "Free for 14 days, then \(yearlyPriceText). Cancel anytime. If you don't subscribe, BrightDoor stays free."
                    : "\(yearlyPriceText). Cancel anytime. If you don't subscribe, BrightDoor stays free.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 12) {
                comparisonColumn(title: "Free", items: freeItems, tint: HubColor.muted)
                comparisonColumn(title: "Premium", items: premiumItems, tint: HubColor.amber)
            }

            Text("Yearly (\(yearlyPriceText)) is the best value. Monthly is \(monthlyPriceText).")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func comparisonColumn(title: String, items: [String], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sageCard(radius: SageMetrics.tileRadius, fill: tint.opacity(0.08))
    }
}

#Preview("Paywall") {
    PaywallView()
        .hubPreview()
}
