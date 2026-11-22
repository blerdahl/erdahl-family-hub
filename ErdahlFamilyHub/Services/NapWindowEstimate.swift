import Foundation

/// Pure logic behind the Kids tab's nap-window nudge: when the next nap
/// window is likely to open, based on how long this kid has typically
/// stayed awake between sleeps over the trailing week. This is deliberately
/// separate from the Premium "next nap" prediction (`JackSummary.nextNap`,
/// age-blended and limited to the family's first kid) — this is the free,
/// always-on, per-kid estimate behind `HubSettings.napWindowNudgesEnabled`.
/// No I/O here — `NapWindowCard`/`NapWindowNotifier` own the UI and the
/// local notification.
enum NapWindowEstimate {
    /// Below this, a sleep-to-sleep gap is a brief nighttime waking that
    /// settled back to sleep in a few minutes, not real awake time.
    static let minimumWakeWindowMinutes: Double = 20
    /// Above this, a gap more likely reflects a missed log than a same-day
    /// wake window, and would otherwise skew the median toward hours no
    /// real wake window reaches.
    static let maximumWakeWindowMinutes: Double = 360

    /// Minutes awake between each sleep's end and the next sleep's start,
    /// over the trailing `windowDays` ending at `now`, clamped to
    /// `minimumWakeWindowMinutes...maximumWakeWindowMinutes`. `sleeps`
    /// needn't be sorted.
    static func wakeWindowsMinutes(
        sleeps: [JackSleepEvent],
        now: Date,
        windowDays: Int = 7,
        calendar: Calendar = .current
    ) -> [Double] {
        guard let windowStart = calendar.date(byAdding: .day, value: -windowDays, to: now) else { return [] }
        let recent = sleeps
            .filter { $0.end > windowStart && $0.start <= now }
            .sorted { $0.start < $1.start }
        guard recent.count > 1 else { return [] }
        var windows: [Double] = []
        for index in 1..<recent.count {
            let gapMinutes = recent[index].start.timeIntervalSince(recent[index - 1].end) / 60
            if gapMinutes >= minimumWakeWindowMinutes, gapMinutes <= maximumWakeWindowMinutes {
                windows.append(gapMinutes)
            }
        }
        return windows
    }

    /// Median of `values`, or nil when empty.
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    /// The end of the most recently completed sleep at or before `now`, or
    /// nil if nothing's been logged yet.
    static func lastWake(sleeps: [JackSleepEvent], now: Date) -> Date? {
        sleeps.filter { $0.end <= now }.map(\.end).max()
    }

    /// `lastWake` plus the typical wake-window length — when the next nap
    /// window is likely to open. Nil without both a last wake time and a
    /// typical window to add to it, or once the estimate has drifted more
    /// than `maximumWakeWindowMinutes` into the past — by then the kid has
    /// almost certainly napped since, just not reflected here yet.
    static func nextWindow(lastWake: Date?, typicalWakeWindowMinutes: Double?, now: Date) -> Date? {
        guard let lastWake, let typicalWakeWindowMinutes else { return nil }
        let candidate = lastWake.addingTimeInterval(typicalWakeWindowMinutes * 60)
        guard candidate.timeIntervalSince(now) > -(maximumWakeWindowMinutes * 60) else { return nil }
        return candidate
    }
}
