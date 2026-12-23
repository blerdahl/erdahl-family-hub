import Foundation

/// Everything StoreKit-identity-related for BrightDoor Premium, centralized so
/// gating decisions live in one place instead of scattered string literals.
///
/// Two tiers only — Free and Premium, no "Plus" tier:
///
/// Free, always available and never gated: all logging (feeds, diapers,
/// sleep, growth, milestones, etc.), lists (groceries, to-dos, chores), the
/// schedule, partner sync for up to `freeAdultLimit` adults, night mode,
/// calendar smart-add, `freeHistoryDays` days of history and charts, and
/// `freeAskDailyLimit` Ask questions a day.
///
/// Premium ($49.99/year with a 14-day free trial, $7.99/month, or a one-time
/// $119.99 lifetime purchase): full history beyond `freeHistoryDays`,
/// insights and predictions (Looking ahead, Tonight's plan, mental-load
/// balance, monthly recap), the pediatrician and Baby Book PDFs, unlimited
/// Ask and the rest of the on-device AI features, smart grocery/pantry
/// suggestions, and caregivers beyond `freeAdultLimit`. Only the cases in
/// `Entitlements.Feature` below can be gated; everything else stays free
/// forever.
enum Entitlements {
    static let subscriptionGroupID = "BrightDoor"
    static let monthlyProductID = "com.erdahl.familyhub.premium.monthly"
    static let yearlyProductID = "com.erdahl.familyhub.premium.yearly"
    /// One-time, non-renewing purchase — "Premium, forever" — recognized
    /// by `EntitlementStore.refreshEntitlements` exactly like a
    /// subscription (StoreKit never gives a non-consumable an
    /// `expirationDate`, so it stays active until revoked).
    static let lifetimeProductID = "com.erdahl.familyhub.premium.lifetime"

    /// Every product StoreKit should load and `EntitlementStore.refreshEntitlements`
    /// should recognize as Premium. Yearly first: `PaywallView` lists the
    /// two subscriptions in this order so yearly is the default highlighted
    /// selection; lifetime last since it's the one-time alternative.
    static let productIDs: [String] = [yearlyProductID, monthlyProductID, lifetimeProductID]

    /// The two auto-renewable subscriptions only, in `subscriptionGroupID`
    /// — what `SubscriptionStoreView` expects. The lifetime product is a
    /// non-consumable and can't be mixed into that same picker; `PaywallView`
    /// shows it as a separate row below the subscription picker instead.
    static let subscriptionProductIDs: [String] = [yearlyProductID, monthlyProductID]

    /// Free-tier Ask budget. Unlimited once `.unlimitedAsk` is unlocked.
    static let freeAskDailyLimit = 3

    /// Free-tier caregiver cap. Beyond this many adults on the family
    /// profile requires `.extraCaregivers`.
    static let freeAdultLimit = 2

    /// Free-tier window, in days, for history and charts (feeds, diapers,
    /// sleep). `JackDashboardData` and `JackSleepPatternData` build their
    /// 7-day charts from this constant.
    static let freeHistoryDays = 7

    /// Every feature BrightDoor can gate behind Premium. Anything not listed
    /// here must stay free forever.
    enum Feature: String, CaseIterable, Sendable {
        case lookingAhead
        case monthlyRecap
        case pediatricianPDF
        case babyBookPDF
        case tonightPlan
        case mentalLoadView
        case extraCaregivers
        case unlimitedAsk
        case smartSuggestions
        case themes
        case predictions
        case fullHistory

        var title: String {
            switch self {
            case .lookingAhead: "Looking ahead forecasts"
            case .monthlyRecap: "Monthly recaps"
            case .pediatricianPDF: "Pediatrician PDF"
            case .babyBookPDF: "Baby Book PDF"
            case .tonightPlan: "Tonight's auto-plan"
            case .mentalLoadView: "Mental-load balance"
            case .extraCaregivers: "Extra caregivers"
            case .unlimitedAsk: "Unlimited Ask"
            case .smartSuggestions: "Smart grocery & pantry suggestions"
            case .themes: "Themes & app icons"
            case .predictions: "Next feed & nap predictions"
            case .fullHistory: "Full history"
            }
        }
    }

    /// Earliest date a Premium-gated activity-log list shows on the free
    /// tier — `freeHistoryDays` calendar days back from today, inclusive.
    /// Data from before this date is never deleted, only hidden from the
    /// list until `.fullHistory` unlocks.
    static func freeHistoryCutoff(calendar: Calendar = .current, now: Date = Date()) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(freeHistoryDays - 1), to: today) ?? today
    }

    /// True while a household member's verified Premium purchase, synced
    /// through `FamilySyncStore`'s `householdPremium` record (see
    /// `EntitlementStore.observeHouseholdPremium`), still covers this
    /// device — `until` set and still in the future. `until == nil` (no
    /// shared Premium yet, or a record from before this field existed)
    /// reads as not active rather than crashing or assuming coverage.
    /// This device's own Premium, re-checked against the clock: StoreKit is
    /// only re-read on launch, foreground, and transaction updates, so a
    /// subscription that runs out while the app stays open would otherwise
    /// keep Premium unlocked until the next refresh.
    static func ownPremiumActive(isPremium: Bool, until: Date?, now: Date = Date()) -> Bool {
        guard isPremium else { return false }
        guard let until else { return true }
        return until > now
    }

    static func householdPremiumActive(until: Date?, now: Date = Date()) -> Bool {
        guard let until else { return false }
        return until > now
    }
}

/// Whether `TrialOfferView` should be offered right now. Shared by both
/// exit paths from the first-run "Why BrightDoor" tour —
/// `CoachMarksOverlay.finish()` (after "Show me around") and `AppTourView`'s
/// own "Skip" button (wired in `ErdahlFamilyHubApp`) — so skipping the tour
/// up front doesn't silently skip the trial offer for the life of the
/// install.
enum TrialOfferPolicy {
    static func shouldOffer(hasShownTrialOffer: Bool, isPremiumActive: Bool, isDemoActive: Bool) -> Bool {
        guard !hasShownTrialOffer else { return false }
        guard !isPremiumActive else { return false }
        guard !isDemoActive else { return false }
        return true
    }
}
