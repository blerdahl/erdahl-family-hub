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
/// Premium ($39.99/year or a monthly price, 14-day free trial): full history
/// beyond `freeHistoryDays`, insights and predictions (Looking ahead,
/// Tonight's plan, mental-load balance, monthly recap), the pediatrician and
/// Baby Book PDFs, unlimited Ask and the rest of the on-device AI features,
/// smart grocery/pantry suggestions, caregivers beyond `freeAdultLimit`, and
/// minor extras (themes, app icons). Only the cases in `Entitlements.Feature`
/// below can be gated; everything else stays free forever.
enum Entitlements {
    static let subscriptionGroupID = "BrightDoor"
    static let monthlyProductID = "com.erdahl.familyhub.premium.monthly"
    static let yearlyProductID = "com.erdahl.familyhub.premium.yearly"

    /// Yearly first: `PaywallView` lists products in this order so the
    /// yearly plan is the default highlighted selection.
    static let productIDs: [String] = [yearlyProductID, monthlyProductID]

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
}
