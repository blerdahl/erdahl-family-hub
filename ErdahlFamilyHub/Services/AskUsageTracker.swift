import Foundation
import Observation

/// Tracks how many on-device *model* questions the free tier has sent today,
/// resetting at local midnight. Instant local answers (parsed commands and
/// `AskInstantAnswers`) do not count — `AskView` only calls
/// `recordMessage(isPremium:)` on the model path. It skips this check
/// entirely once `.unlimitedAsk` is unlocked; this tracker only enforces
/// the free `Entitlements.freeAskDailyLimit` budget.
@MainActor
@Observable
final class AskUsageTracker {
    private(set) var countToday: Int

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let now: () -> Date

    private enum Key {
        static let count = "askUsage.count"
        static let day = "askUsage.day"
    }

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        countToday = 0
        countToday = currentCount()
    }

    /// `countToday`, but rolled over to 0 when the stored day no longer
    /// matches today — `countToday` itself only refreshes on the next
    /// `recordMessage(isPremium:)` call, so a day boundary crossed while the
    /// app stayed open (no new message sent yet) would otherwise leave
    /// `remaining`/`hasReachedFreeLimit` reporting yesterday's count past
    /// midnight. Reads `countToday` (not just the stored defaults) so
    /// `@Observable` still tracks this as depending on it.
    private var effectiveCountToday: Int {
        defaults.string(forKey: Key.day) == dayKey(for: now()) ? countToday : 0
    }

    var remaining: Int {
        max(0, Entitlements.freeAskDailyLimit - effectiveCountToday)
    }

    var hasReachedFreeLimit: Bool {
        effectiveCountToday >= Entitlements.freeAskDailyLimit
    }

    /// Call once per on-device model question. Instant local answers must
    /// not call this. Returns whether this question is allowed under the
    /// free limit; always `true` once Premium is unlocked.
    func recordMessage(isPremium: Bool) -> Bool {
        countToday = currentCount()
        if isPremium { return true }
        guard countToday < Entitlements.freeAskDailyLimit else { return false }
        countToday += 1
        defaults.set(countToday, forKey: Key.count)
        defaults.set(dayKey(for: now()), forKey: Key.day)
        return true
    }

    /// Reads today's count, rolling over to 0 if the stored day has passed.
    private func currentCount() -> Int {
        guard defaults.string(forKey: Key.day) == dayKey(for: now()) else { return 0 }
        return defaults.integer(forKey: Key.count)
    }

    private func dayKey(for date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }
}
