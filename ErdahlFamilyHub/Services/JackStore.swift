import Foundation
import Observation

/// Jack's per-kid summary, dashboard, insights, and sleep pattern — computed
/// purely from BrightDoor's own native log for one designated kid (the
/// family's first kid; see `FamilyProfileStore.isFirstKid`). Every other
/// kid's Kids tab, Ask, and Looking ahead read `JackNativeLogStore` (or
/// recompute the same pure functions inline) instead.
///
/// This store only ever reads the native providers below; there is no
/// remote account or sign-in state to track.
@MainActor
@Observable
final class JackStore {
    /// Selected kid's name from `FamilyProfile`, applied to summaries.
    @ObservationIgnored var childNameProvider: (() -> String?)?
    /// Selected kid's birthday from `FamilyProfile`.
    @ObservationIgnored var childBirthdayProvider: (() -> Date?)?
    /// Native feed log for the tracked kid (see `JackNativeLogStore`).
    @ObservationIgnored var nativeFeedsProvider: (() -> [JackFeedEvent])?
    /// Native sleep log for the tracked kid (see `JackNativeLogStore`).
    @ObservationIgnored var nativeSleepsProvider: (() -> [JackSleepEvent])?
    /// Native diaper log for the tracked kid (see `JackNativeLogStore`).
    @ObservationIgnored var nativeDiapersProvider: (() -> [JackDiaperEvent])?
    /// Start of the tracked kid's ongoing sleep, if any (see
    /// `JackNativeLogStore.activeSleep`) — lets `nextNapEstimate` know to
    /// stay quiet while the kid is already asleep.
    @ObservationIgnored var activeSleepStartProvider: (() -> Date?)?
    /// Called every time `recomputeFromCache()` runs, so `JackNativeLogStore`
    /// can refresh widget snapshots after a native log write.
    @ObservationIgnored var onDataChanged: (() -> Void)?

    var calendar: Calendar
    var clock: () -> Date

    private(set) var summary: JackSummary?
    private(set) var dashboard: JackDashboardData?
    private(set) var insights: JackInsightsData?
    private(set) var sleepPattern: JackSleepPatternData?
    private(set) var birthdate: Date?
    /// Merged feeds/sleeps/diapers backing `summary` and `dashboard`, kept
    /// around (rather than discarded after each recompute) so `HandoffBuilder`
    /// can look back an arbitrary number of hours instead of just "today".
    private(set) var feedEvents: [JackFeedEvent] = []
    private(set) var sleepEvents: [JackSleepEvent] = []
    private(set) var diaperEvents: [JackDiaperEvent] = []

    init(calendar: Calendar = .current, clock: @escaping () -> Date = Date.init) {
        self.calendar = calendar
        self.clock = clock
    }

    /// `async` only so call sites that await a refresh after a store write
    /// keep compiling unchanged; the recompute itself is synchronous.
    func restoreIfNeeded() async {
        recomputeFromCache()
    }

    func refresh() async {
        recomputeFromCache()
    }

    func refreshIfSignedIn() async {
        recomputeFromCache()
    }

    /// Rebuilds the summary/dashboard/insights/sleep pattern from the native
    /// providers. Synchronous — there's no network fetch anymore — but kept
    /// as the one recompute entry point every native log write already calls.
    func recomputeFromCache() {
        let now = clock()
        let profileName = childNameProvider?()?.nilIfBlank
        let name = profileName ?? "Child"
        let birthday = childBirthdayProvider?()
        birthdate = birthday
        let feeds = nativeFeedsProvider?() ?? []
        let sleeps = nativeSleepsProvider?() ?? []
        let diapers = nativeDiapersProvider?() ?? []
        feedEvents = feeds
        sleepEvents = sleeps
        diaperEvents = diapers
        dashboard = JackDashboardData.make(
            feeds: feeds,
            diapers: diapers,
            sleeps: sleeps,
            preferredUnits: nil,
            now: now,
            calendar: calendar,
            locale: calendar.locale ?? .current
        )
        insights = dashboard.map {
            JackInsightsData.make(birthdate: birthday, dashboard: $0, feeds: feeds, now: now, calendar: calendar)
        }
        sleepPattern = JackSleepPatternData.make(sleeps: sleeps, now: now, calendar: calendar)
        summary = JackSummary.make(
            childName: name,
            birthdate: birthday,
            preferredUnits: nil,
            feeds: feeds,
            diapers: diapers,
            pumps: [],
            sleeps: sleeps,
            activeSleepStart: activeSleepStartProvider?(),
            skippedRecords: 0,
            now: now,
            calendar: calendar,
            locale: calendar.locale ?? .current
        )
        onDataChanged?()
    }

    /// A feed/diaper/sleep/pump log for an arbitrary window, independent of
    /// `dashboard`'s 7-day window — used for the Sunday digest's week-over-
    /// week feeding/sleep averages.
    func nativeLog(for window: DateInterval) -> JackPeriodLog {
        let feeds = (nativeFeedsProvider?() ?? []).filter { window.contains($0.start) }
        let diapers = (nativeDiapersProvider?() ?? []).filter { window.contains($0.start) }
        let sleeps = (nativeSleepsProvider?() ?? []).filter { window.contains($0.start) }
        return JackPeriodLog(feeds: feeds, diapers: diapers, pumps: [], sleeps: sleeps, skippedRecords: 0)
    }
}
