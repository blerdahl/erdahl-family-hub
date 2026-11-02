import Foundation
import Observation

/// Tracks how many Ask messages the free tier has sent today, resetting at
/// local midnight. `AskView` skips this check entirely once `.unlimitedAsk`
/// is unlocked; this tracker only enforces the free `Entitlements
/// .freeAskDailyLimit` budget.
@MainActor
@Observable
final class AskUsageTracker {
    private(set) var countToday: Int

    private let defaults: UserDefaults
    private let calendar: Calendar

    private enum Key {
        static let count = "askUsage.count"
        static let day = "askUsage.day"
    }

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
        countToday = 0
        countToday = currentCount()
    }

    var remaining: Int {
        max(0, Entitlements.freeAskDailyLimit - countToday)
    }

    var hasReachedFreeLimit: Bool {
        countToday >= Entitlements.freeAskDailyLimit
    }

    /// Call once per user-sent message. Returns whether this message is
    /// allowed under the free limit; always `true` once Premium is unlocked.
    func recordMessage(isPremium: Bool) -> Bool {
        countToday = currentCount()
        if isPremium { return true }
        guard countToday < Entitlements.freeAskDailyLimit else { return false }
        countToday += 1
        defaults.set(countToday, forKey: Key.count)
        defaults.set(dayKey(for: Date()), forKey: Key.day)
        return true
    }

    /// Reads today's count, rolling over to 0 if the stored day has passed.
    private func currentCount() -> Int {
        guard defaults.string(forKey: Key.day) == dayKey(for: Date()) else { return 0 }
        return defaults.integer(forKey: Key.count)
    }

    private func dayKey(for date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }
}
