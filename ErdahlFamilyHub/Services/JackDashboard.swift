import Foundation

struct JackChartDay: Identifiable, Equatable {
    var start: Date
    var feedCount: Int
    var milk: Double
    var wet: Int
    var dirty: Int
    var both: Int
    var dry: Int
    var sleepMinutes: Double

    var id: Date { start }

    var diaperCount: Int { wet + dirty + both }
}

struct JackDiaperBar: Identifiable, Equatable {
    var id: String
    var start: Date
    var type: String
    var count: Int
}

/// `Entitlements.freeHistoryDays` local days ending today. Bottle `amount`
/// is the only milk volume. Nursing duration is not turned into ounces.
struct JackDashboardData: Equatable {
    var days: [JackChartDay]
    var showsMilk: Bool
    var milkUnit: VolumeUnit?
    var averageFeedInterval: TimeInterval?

    var includesDry: Bool {
        days.contains { $0.dry > 0 }
    }

    var diaperBars: [JackDiaperBar] {
        var bars: [JackDiaperBar] = []
        for day in days {
            var pairs: [(String, Int)] = [
                ("Wet", day.wet),
                ("Dirty", day.dirty),
                ("Both", day.both)
            ]
            if includesDry {
                pairs.append(("Dry", day.dry))
            }
            for pair in pairs {
                bars.append(
                    JackDiaperBar(
                        id: "\(day.start.timeIntervalSince1970)-\(pair.0)",
                        start: day.start,
                        type: pair.0,
                        count: pair.1
                    )
                )
            }
        }
        return bars
    }

    var averageFeedIntervalText: String? {
        averageFeedInterval.map(Self.intervalText)
    }

    /// Mean feed count on earlier days that had at least one feed.
    var typicalFeedCount: Int? {
        guard days.count >= 2 else { return nil }
        let prior = days.dropLast().map(\.feedCount).filter { $0 > 0 }
        guard !prior.isEmpty else { return nil }
        let average = Double(prior.reduce(0, +)) / Double(prior.count)
        let rounded = Int(average.rounded())
        guard rounded > 0 else { return nil }
        return rounded
    }

    static func make(
        feeds: [JackFeedEvent],
        diapers: [JackDiaperEvent],
        sleeps: [JackSleepEvent] = [],
        preferredUnits: String?,
        now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> JackDashboardData {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -(Entitlements.freeHistoryDays - 1), to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(24 * 60 * 60)
        let window = DateInterval(start: first, end: tomorrow)

        let weekFeeds = feeds.filter { window.contains($0.start) }.sorted { $0.start < $1.start }
        let weekDiapers = diapers.filter { window.contains($0.start) }
        let weekSleeps = sleeps.filter { window.contains($0.start) }
        let unit = displayUnit(preferredUnits: preferredUnits, feeds: weekFeeds, locale: locale)
        let showsMilk = weekFeeds.contains { measurableBottle($0) != nil }

        var days: [JackChartDay] = []
        for offset in 0..<Entitlements.freeHistoryDays {
            guard let start = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            let dayFeeds = weekFeeds.filter { calendar.isDate($0.start, inSameDayAs: start) }
            let dayDiapers = weekDiapers.filter { calendar.isDate($0.start, inSameDayAs: start) }
            let daySleeps = weekSleeps.filter { calendar.isDate($0.start, inSameDayAs: start) }
            var milk = 0.0
            for feed in dayFeeds {
                guard let measured = measurableBottle(feed) else { continue }
                milk += unit.amount(measured.amount, convertedFrom: measured.unit)
            }
            days.append(
                JackChartDay(
                    start: start,
                    feedCount: dayFeeds.filter(\.countsTowardFeedTally).count,
                    milk: milk,
                    wet: dayDiapers.filter { $0.kind == .pee }.count,
                    dirty: dayDiapers.filter { $0.kind == .poo }.count,
                    both: dayDiapers.filter { $0.kind == .both }.count,
                    dry: dayDiapers.filter { $0.kind == .dry }.count,
                    sleepMinutes: daySleeps.reduce(0) { $0 + $1.durationSeconds / 60 }
                )
            )
        }

        return JackDashboardData(
            days: days,
            showsMilk: showsMilk,
            milkUnit: showsMilk ? unit : nil,
            averageFeedInterval: averageInterval(between: weekFeeds.filter(\.countsTowardFeedTally))
        )
    }

    static func intervalText(_ interval: TimeInterval) -> String {
        if interval < 60 { return "under 1 min" }
        let minutes = Int((interval / 60).rounded())
        if minutes < 60 {
            return minutes == 1 ? "1 min" : "\(minutes) min"
        }
        let hours = minutes / 60
        let remain = minutes % 60
        let hourPart = hours == 1 ? "1 hr" : "\(hours) hr"
        if remain == 0 { return hourPart }
        return "\(hourPart) \(remain) min"
    }

    private static func averageInterval(between feeds: [JackFeedEvent]) -> TimeInterval? {
        guard feeds.count >= 2 else { return nil }
        var total = 0.0
        var gaps = 0
        for index in 1..<feeds.count {
            let gap = feeds[index].start.timeIntervalSince(feeds[index - 1].start)
            guard gap > 0 else { continue }
            total += gap
            gaps += 1
        }
        guard gaps > 0 else { return nil }
        return total / Double(gaps)
    }

    private static func measurableBottle(_ feed: JackFeedEvent) -> (amount: Double, unit: VolumeUnit)? {
        guard feed.kind == .bottle, let amount = feed.bottleAmount, let unit = feed.bottleUnit else { return nil }
        guard amount.isFinite, amount >= 0 else { return nil }
        return (amount, unit)
    }

    private static func displayUnit(
        preferredUnits: String?,
        feeds: [JackFeedEvent],
        locale: Locale
    ) -> VolumeUnit {
        if let parsed = VolumeUnit.parse(preferredUnits) {
            return parsed
        }
        if let latest = feeds.reversed().compactMap(\.bottleUnit).first {
            return latest
        }
        if locale.measurementSystem == .us {
            return .oz
        }
        return .ml
    }
}
