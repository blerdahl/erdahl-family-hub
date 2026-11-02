import Foundation

/// Everything StoreKit-identity-related for FamWise Premium, centralized so
/// gating decisions live in one place instead of scattered string literals.
/// Per docs/differentiation.md, the daily habit (logging, lists, groceries,
/// week/month schedule, partner sync, charts, milestones, export, basic
/// chores, the Sunday summary, and a 10/day Ask budget) is never gated —
/// only the cases in `Entitlements.Feature` below can be.
enum Entitlements {
    static let subscriptionGroupID = "FamWise Premium"
    static let monthlyProductID = "com.erdahl.familyhub.premium.monthly"
    static let yearlyProductID = "com.erdahl.familyhub.premium.yearly"

    /// Yearly first: `PaywallView` lists products in this order so the
    /// yearly plan is the default highlighted selection.
    static let productIDs: [String] = [yearlyProductID, monthlyProductID]

    static let termsURL = URL(string: "https://blerdahl.github.io/famwise/terms")!
    static let privacyURL = URL(string: "https://blerdahl.github.io/famwise/privacy")!

    /// Free-tier Ask budget. Unlimited once `.unlimitedAsk` is unlocked.
    static let freeAskDailyLimit = 10

    /// Free-tier meal idea suggestions shown at once in the Pantry tab.
    /// Unlimited (`MealIdeaSuggestions.suggestionCount`) once `.unlimitedAsk`
    /// is unlocked — the differentiation brief pairs "unlimited Ask/meal
    /// ideas" as one Premium perk, so there's no separate feature case.
    static let freeMealIdeaLimit = 3

    /// Free-tier caregiver cap. Beyond this many adults on the family
    /// profile requires `.extraCaregivers`.
    static let freeAdultLimit = 2

    /// Every feature FamWise can gate behind Premium. Anything not listed
    /// here must stay free forever.
    enum Feature: String, CaseIterable, Sendable {
        case lookingAhead
        case monthlyRecap
        case pediatricianPDF
        case tonightPlan
        case mentalLoadView
        case extraCaregivers
        case unlimitedAsk
        case themes

        var title: String {
            switch self {
            case .lookingAhead: "Looking ahead forecasts"
            case .monthlyRecap: "Monthly recaps"
            case .pediatricianPDF: "Pediatrician PDF"
            case .tonightPlan: "Tonight's auto-plan"
            case .mentalLoadView: "Mental-load balance"
            case .extraCaregivers: "Extra caregivers"
            case .unlimitedAsk: "Unlimited Ask"
            case .themes: "Themes & app icons"
            }
        }
    }
}
