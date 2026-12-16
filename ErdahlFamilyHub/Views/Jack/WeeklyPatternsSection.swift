import Charts
import SwiftUI

/// "This week" feeding and sleep patterns for the Kids tab: per-day totals,
/// a 24-hour time-of-day strip per day, and a few plain-language insights
/// computed from the same feed/sleep events the other Kids charts use.
/// Free shows the current 7 days (`Entitlements.freeHistoryDays`); the
/// 4-week comparison is BrightDoor Premium. General guidance only, not
/// medical advice.
struct WeeklyPatternsSection: View {
    @Environment(JackStore.self) private var jack
    @Environment(JackNativeLogStore.self) private var nativeLog
    @Environment(FamilyProfileStore.self) private var familyProfile
    @Environment(EntitlementStore.self) private var entitlements

    @State private var showPaywall = false

    private var usesFirstKidData: Bool {
        familyProfile.isFirstKid(familyProfile.selectedKid?.id)
    }

    private var feeds: [JackFeedEvent] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return usesFirstKidData ? jack.feedEvents : nativeLog.feedEvents(forKidID: kidID)
    }

    private var sleeps: [JackSleepEvent] {
        guard let kidID = familyProfile.selectedKid?.id else { return [] }
        return usesFirstKidData ? jack.sleepEvents : nativeLog.sleepEvents(forKidID: kidID)
    }

    private var data: WeeklyPatternsData {
        WeeklyPatternsData.make(
            feeds: feeds,
            sleeps: sleeps,
            preferredUnits: nil,
            now: jack.clock(),
            calendar: jack.calendar,
            locale: jack.calendar.locale ?? .current
        )
    }

    var body: some View {
        let data = self.data
        Section {
            if data.hasData {
                perDayChart(data)
                    .frame(height: 150)
                    .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 8, trailing: 8))

                timeOfDayStrip(data.days)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))

                if !data.insights.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(data.insights, id: \.self) { insight in
                            Text("• \(insight)")
                                .font(.subheadline)
                        }
                    }
                }
            } else {
                Text("No feeds or sleep logged this week.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            compareRow
        } header: {
            HStack {
                Text("This week")
                Spacer()
                InfoButton(
                    title: "This week",
                    message: "General guidance, not medical advice. The strip below shows roughly when \(familyProfile.kidName)’s feeds and sleep happened each day, over the last \(Entitlements.freeHistoryDays) days."
                )
            }
        }
    }

    // MARK: - Per-day chart

    private struct DayBar: Identifiable {
        var id: String
        var date: Date
        var series: String
        var normalizedValue: Double
    }

    private func dayBars(_ data: WeeklyPatternsData) -> [DayBar] {
        let feedMax = max(data.days.map(\.feedCount).max() ?? 0, 1)
        let sleepMax = max(data.days.map(\.sleepHours).max() ?? 0, 1)
        var bars: [DayBar] = []
        for day in data.days {
            bars.append(DayBar(id: "\(day.date.timeIntervalSince1970)-feed", date: day.date, series: "Feeds", normalizedValue: Double(day.feedCount) / Double(feedMax)))
            bars.append(DayBar(id: "\(day.date.timeIntervalSince1970)-sleep", date: day.date, series: "Sleep", normalizedValue: day.sleepHours / sleepMax))
        }
        return bars
    }

    private func perDayChart(_ data: WeeklyPatternsData) -> some View {
        Chart(dayBars(data)) { bar in
            BarMark(
                x: .value("Day", bar.date, unit: .day),
                y: .value("Amount", bar.normalizedValue)
            )
            .foregroundStyle(by: .value("Series", bar.series))
            .position(by: .value("Series", bar.series))
            .cornerRadius(4)
        }
        .chartForegroundStyleScale([
            "Feeds": HubColor.accentFeed,
            "Sleep": HubColor.accentSleep
        ])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .accessibilityLabel("Feed count and sleep hours per day for the last \(Entitlements.freeHistoryDays) days")
    }

    // MARK: - Time-of-day strip

    private func timeOfDayStrip(_ days: [WeeklyPatternDay]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                legendDot(color: HubColor.accentFeed, label: "Feed")
                legendDot(color: HubColor.accentSleep, label: "Sleep")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            ForEach(days) { day in
                HStack(spacing: 8) {
                    Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, alignment: .leading)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.secondary.opacity(0.08))
                            ForEach(Array(day.sleepIntervals.enumerated()), id: \.offset) { _, interval in
                                sleepBar(interval, dayStart: day.date, width: geometry.size.width)
                            }
                            ForEach(Array(day.feedTimes.enumerated()), id: \.offset) { _, time in
                                feedDot(time, dayStart: day.date, width: geometry.size.width)
                            }
                        }
                    }
                    .frame(height: 16)
                    .accessibilityHidden(true)
                }
                // The strip itself is a plain visual (hidden above); one
                // combined row gives VoiceOver the same feed count/sleep
                // duration the strip draws, instead of silence.
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Self.dayAccessibilitySummary(day))
            }

            HStack {
                Text("12a")
                Spacer()
                Text("12p")
                Spacer()
                Text("12a")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.leading, 38)
            .accessibilityHidden(true)
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }

    /// "Monday: 3 feeds, 10 hr 15 min of sleep" — the VoiceOver label for one
    /// row of the time-of-day strip, which otherwise only draws plain shapes.
    private static func dayAccessibilitySummary(_ day: WeeklyPatternDay) -> String {
        let weekday = day.date.formatted(.dateTime.weekday(.wide))
        var parts: [String] = []
        if day.feedCount > 0 {
            parts.append("\(day.feedCount) feed\(day.feedCount == 1 ? "" : "s")")
        }
        if day.sleepHours > 0 {
            parts.append("\(JackDashboardData.intervalText(day.sleepHours * 3600)) of sleep")
        }
        if parts.isEmpty {
            parts.append("No feeds or sleep logged")
        }
        return "\(weekday): \(parts.joined(separator: ", "))"
    }

    /// The real end of `dayStart`'s day — 23 or 25 hours on a DST change
    /// (Mar 8 2027 / Nov 1 2026 in the US), not a fixed 86,400 seconds.
    private func endOfDay(startingAt dayStart: Date) -> Date {
        jack.calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
    }

    private func fraction(of date: Date, dayStart: Date) -> CGFloat {
        let seconds = date.timeIntervalSince(dayStart)
        let length = max(1, endOfDay(startingAt: dayStart).timeIntervalSince(dayStart))
        return CGFloat(max(0, min(1, seconds / length)))
    }

    private func sleepBar(_ interval: WeeklyPatternSleepInterval, dayStart: Date, width: CGFloat) -> some View {
        let dayEnd = endOfDay(startingAt: dayStart)
        let clippedStart = max(interval.start, dayStart)
        let clippedEnd = min(interval.end, dayEnd)
        let startX = fraction(of: clippedStart, dayStart: dayStart) * width
        let endX = fraction(of: clippedEnd, dayStart: dayStart) * width
        return RoundedRectangle(cornerRadius: 3)
            .fill(HubColor.accentSleep.opacity(0.85))
            .frame(width: max(2, endX - startX), height: 10)
            .offset(x: startX)
    }

    private func feedDot(_ time: Date, dayStart: Date, width: CGFloat) -> some View {
        let x = fraction(of: time, dayStart: dayStart) * width
        return Circle()
            .fill(HubColor.accentFeed)
            .frame(width: 6, height: 6)
            .offset(x: max(0, x - 3))
    }

    // MARK: - Compare with last 4 weeks (Premium)

    @ViewBuilder
    private var compareRow: some View {
        if entitlements.isUnlocked(.fullHistory) {
            NavigationLink {
                WeeklyPatternsTrendScreen(feeds: feeds, sleeps: sleeps)
            } label: {
                Label("Compare with last 4 weeks", systemImage: "chart.bar.xaxis")
            }
        } else {
            Button {
                showPaywall = true
            } label: {
                HStack(spacing: 12) {
                    SymbolBadge(systemName: "chart.bar.xaxis", tint: HubColor.sectionKids, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Compare with last 4 weeks")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("BrightDoor Premium")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
        }
    }
}

/// The Premium 4-week feed/sleep pace trend, computed from the same raw
/// events `WeeklyPatternsSection` already has — no separate data fetch.
private struct WeeklyPatternsTrendScreen: View {
    @Environment(JackStore.self) private var jack

    var feeds: [JackFeedEvent]
    var sleeps: [JackSleepEvent]

    private var weeks: [WeeklyPatternTrendWeek] {
        WeeklyPatternTrendWeek.trend(feeds: feeds, sleeps: sleeps, now: jack.clock(), calendar: jack.calendar)
    }

    var body: some View {
        List {
            Section("Feeds per day") {
                trendChart(
                    Self.trendPoints(weeks, value: { $0.averageFeedsPerDay }),
                    color: HubColor.accentFeed,
                    unitLabel: "feeds a day"
                )
                .frame(height: 140)
            }
            Section("Sleep hours per day") {
                trendChart(
                    Self.trendPoints(weeks, value: { $0.averageSleepHoursPerDay }),
                    color: HubColor.accentSleep,
                    unitLabel: "hours of sleep a day"
                )
                .frame(height: 140)
            }
            SageBottomSpacer()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Last 4 weeks")
        .navigationBarTitleDisplayMode(.inline)
        .hubCanvas()
    }

    /// One bar in `trendChart`, precomputed so the chart body is a flat
    /// `Chart(points) { ... }` over `Identifiable` values instead of
    /// `Array((Date, Double)).enumerated()`.
    private struct TrendPoint: Identifiable {
        let id: Date
        let value: Double
    }

    private static func trendPoints(_ weeks: [WeeklyPatternTrendWeek], value: (WeeklyPatternTrendWeek) -> Double) -> [TrendPoint] {
        var result: [TrendPoint] = []
        for week in weeks {
            result.append(TrendPoint(id: week.weekStart, value: value(week)))
        }
        return result
    }

    private func trendChart(_ points: [TrendPoint], color: Color, unitLabel: String) -> some View {
        let tickDates: [Date] = points.map(\.id)
        return Chart(points) { point in
            BarMark(
                x: .value("Week of", point.id, unit: .day),
                y: .value("Average", point.value)
            )
            .foregroundStyle(color)
            .cornerRadius(4)
        }
        .chartXAxis {
            AxisMarks(values: tickDates) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .accessibilityLabel(Self.trendAccessibilitySummary(points, unitLabel: unitLabel))
    }

    /// "Week of Oct 6: 5.2 feeds a day, …" — one VoiceOver summary for the
    /// whole bar chart rather than per-bar values, since each `BarMark` here
    /// has no `.accessibilityLabel` of its own.
    private static func trendAccessibilitySummary(_ points: [TrendPoint], unitLabel: String) -> String {
        points.map { point in
            let week = point.id.formatted(.dateTime.month(.abbreviated).day())
            let value = (point.value * 10).rounded() / 10
            return "Week of \(week): \(value.formatted()) \(unitLabel)"
        }.joined(separator: ", ")
    }
}
