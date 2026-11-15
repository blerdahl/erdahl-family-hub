import Foundation

/// One day's nap/night sleep minutes for the `Entitlements.freeHistoryDays`-day sleep chart.
struct JackSleepDay: Identifiable, Equatable, Sendable {
    var start: Date
    var napsCount: Int
    var daytimeMinutes: Double
    var nightMinutes: Double

    var id: Date { start }
}

struct JackSleepBar: Identifiable, Equatable, Sendable {
    var id: String
    var start: Date
    var type: String
    var minutes: Double
}

/// Nap and night sleep patterns for the Kids tab, computed on-device from
/// the same sleep intervals already loaded for the dashboard.
/// General guidance only, not medical advice.
struct JackSleepPatternData: Equatable, Sendable {
    var days: [JackSleepDay]
    var typicalNapsPerDay: Double?
    var typicalDaytimeMinutes: Double?
    var typicalNightMinutes: Double?
    var typicalBedtimeText: String?
    var typicalWakeTimeText: String?
    var typicalNightWakings: Double?
    /// Distinct nights with any logged sleep — used to require more than
    /// one completed night before claiming a typical "sleeps through the
    /// night" pattern from `typicalNightWakings`.
    var nightsWithDataCount: Int = 0

    var hasData: Bool {
        days.contains { $0.napsCount > 0 || $0.nightMinutes > 0 }
    }

    var sleepBars: [JackSleepBar] {
        days.flatMap { day in
            [
                JackSleepBar(id: "\(day.start.timeIntervalSince1970)-day", start: day.start, type: "Day", minutes: day.daytimeMinutes),
                JackSleepBar(id: "\(day.start.timeIntervalSince1970)-night", start: day.start, type: "Night", minutes: day.nightMinutes)
            ]
        }
    }

    var typicalNapsPerDayText: String? {
        typicalNapsPerDay.map { String(format: "%.1f", $0) }
    }

    var typicalDaytimeText: String? {
        typicalDaytimeMinutes.map { JackDashboardData.intervalText($0 * 60) }
    }

    var typicalNightText: String? {
        typicalNightMinutes.map { JackDashboardData.intervalText($0 * 60) }
    }

    var typicalNightWakingsText: String? {
        typicalNightWakings.map { String(Int($0.rounded())) }
    }

    /// A sleep session counts as night sleep when it starts in the evening
    /// (18:00–23:59) or overnight (00:00–05:59); everything else counts as
    /// a nap. A simple clock-time split, not a clinical definition.
    private static let nightStartHour = 18
    private static let nightEndHour = 6

    static func make(sleeps: [JackSleepEvent], now: Date, calendar: Calendar) -> JackSleepPatternData {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -(Entitlements.freeHistoryDays - 1), to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(24 * 60 * 60)
        let window = DateInterval(start: first, end: tomorrow)
        let weekSleeps = sleeps.filter { window.contains($0.start) }.sorted { $0.start < $1.start }

        var naps: [JackSleepEvent] = []
        var nightsByAnchor: [Date: [JackSleepEvent]] = [:]
        for sleep in weekSleeps {
            if isNightStart(sleep.start, calendar: calendar) {
                nightsByAnchor[nightAnchor(for: sleep.start, calendar: calendar), default: []].append(sleep)
            } else {
                naps.append(sleep)
            }
        }

        var days: [JackSleepDay] = []
        for offset in 0..<Entitlements.freeHistoryDays {
            guard let start = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            let dayNaps = naps.filter { calendar.isDate($0.start, inSameDayAs: start) }
            let nightSessions = nightsByAnchor[start] ?? []
            days.append(
                JackSleepDay(
                    start: start,
                    napsCount: dayNaps.count,
                    daytimeMinutes: dayNaps.reduce(0.0) { $0 + $1.durationSeconds / 60 },
                    nightMinutes: nightSessions.reduce(0.0) { $0 + $1.durationSeconds / 60 }
                )
            )
        }

        let napDays = days.filter { $0.napsCount > 0 }
        let bedtimes = nightsByAnchor.values.compactMap { $0.map(\.start).min() }
        let wakeTimes = nightsByAnchor.values.compactMap { $0.map(\.end).max() }
        let wakings = nightsByAnchor.values.map { Double(max(0, $0.count - 1)) }

        return JackSleepPatternData(
            days: days,
            typicalNapsPerDay: average(napDays.map { Double($0.napsCount) }),
            typicalDaytimeMinutes: average(days.map(\.daytimeMinutes).filter { $0 > 0 }),
            typicalNightMinutes: average(days.map(\.nightMinutes).filter { $0 > 0 }),
            typicalBedtimeText: typicalTimeText(times: bedtimes, calendar: calendar, now: now, lateNightRollover: true),
            typicalWakeTimeText: typicalTimeText(times: wakeTimes, calendar: calendar, now: now, lateNightRollover: false),
            typicalNightWakings: average(wakings),
            nightsWithDataCount: nightsByAnchor.count
        )
    }

    private static func isNightStart(_ date: Date, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= nightStartHour || hour < nightEndHour
    }

    /// The evening a given night-sleep session belongs to: a session just
    /// after midnight is grouped with the evening before, so one overnight
    /// sleep (with wakings) stays a single "night" when counting wakings
    /// and finding bedtime/wake time.
    private static func nightAnchor(for date: Date, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: date)
        let day = calendar.startOfDay(for: date)
        if hour < nightEndHour {
            return calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return day
    }

    private static func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// Median minute-of-day across `times`. For bedtimes, hours after
    /// midnight are rolled forward by 24h first so a run of 11pm/1am
    /// bedtimes doesn't average out to local noon.
    private static func typicalTimeText(
        times: [Date],
        calendar: Calendar,
        now: Date,
        lateNightRollover: Bool
    ) -> String? {
        guard !times.isEmpty else { return nil }
        let minutes = times.map { date -> Int in
            let hour = calendar.component(.hour, from: date)
            let minute = calendar.component(.minute, from: date)
            var total = hour * 60 + minute
            if lateNightRollover, hour < nightEndHour {
                total += 24 * 60
            }
            return total
        }.sorted()
        let mid = minutes.count / 2
        let median = minutes.count % 2 == 0 ? (minutes[mid - 1] + minutes[mid]) / 2 : minutes[mid]
        let normalized = ((median % (24 * 60)) + 24 * 60) % (24 * 60)
        guard let date = calendar.date(byAdding: .minute, value: normalized, to: calendar.startOfDay(for: now)) else {
            return nil
        }
        return JackSummary.timeLabel(date, calendar: calendar)
    }
}
