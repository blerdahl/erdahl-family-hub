import Charts
import SwiftUI

struct JackView: View {
    @Environment(JackStore.self) private var jack
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Jack")
                .navigationBarTitleDisplayMode(.large)
                .hubSettings()
        }
        .task {
            await jack.restoreIfNeeded()
            await reminders.prepare()
            await schedule.prepare()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                jack.recomputeFromCache()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if jack.isSignedIn {
            signedIn
        } else {
            signedOut
        }
    }

    private var signedOut: some View {
        Form {
            HuckleberryAccountSection()
            MilestonesSection()
        }
        .hubCanvas()
        .refreshable {
            await reminders.refresh()
        }
    }

    @ViewBuilder
    private var signedIn: some View {
        if let summary = jack.summary {
            summaryList(summary)
        } else if jack.isLoading || jack.isAuthenticating {
            LoadingState(title: "Loading Jack’s day")
        } else {
            HubEmptyState(
                systemImage: "figure.and.child.holdinghands",
                message: jack.statusMessage ?? "Couldn’t load Huckleberry.",
                actionTitle: "Try Again"
            ) {
                Task { await jack.refresh() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(HubBackground())
        }
    }

    private func summaryList(_ summary: JackSummary) -> some View {
        List {
            if let message = jack.statusMessage, jack.statusIsError {
                Section {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Showing the last update.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                LazyVGrid(columns: columns, spacing: 12) {
                    statTile(
                        symbol: "drop.fill",
                        tint: HubColor.ben,
                        value: summary.lastDiaperAgo ?? "—",
                        label: summary.lastDiaperText ?? "No diaper"
                    )
                    statTile(
                        symbol: "fork.knife",
                        tint: Color.accentColor,
                        value: summary.lastFeedAgo ?? "—",
                        label: summary.lastFeedText ?? "No feed"
                    )
                    feedTile(summary)
                    statTile(
                        symbol: "drop.circle.fill",
                        tint: HubColor.jordyn,
                        value: "\(summary.diaperCountToday)",
                        label: "diapers today"
                    )
                    if let nextFeed = summary.nextFeed {
                        statTile(
                            symbol: "clock.fill",
                            tint: HubColor.jordyn,
                            value: "~\(nextFeed.timeText)",
                            label: nextFeed.countdownText.map { "Next feed · \($0)" } ?? "Next feed"
                        )
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)

                if let bottles = summary.bottleTotalText {
                    statTile(
                        symbol: "waterbottle.fill",
                        tint: Color("HubHoney"),
                        value: bottles,
                        label: "by bottle"
                    )
                    .listRowBackground(Color.clear)
                }
                if let gap = jack.dashboard?.averageFeedIntervalText {
                    Text("Gap · \(gap)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(header(summary))
                    .textCase(nil)
            }

            LookingAheadSection()

            MilestonesSection()

            if let dashboard = jack.dashboard {
                Section {
                    feedChart(dashboard)
                        .frame(height: 160)
                } header: {
                    Text("Feeds")
                        .textCase(nil)
                }

                if dashboard.showsMilk, let unit = dashboard.milkUnit {
                    Section {
                        milkChart(dashboard, unit: unit)
                            .frame(height: 160)
                    } header: {
                        Text("Milk · \(unit.label)")
                            .textCase(nil)
                    }
                } else {
                    Section {
                        Text("No bottle amounts this week.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    diaperChart(dashboard)
                        .frame(height: 180)
                } header: {
                    Text("Diapers")
                        .textCase(nil)
                }
            }

            if !summary.recent.isEmpty {
                Section("Today") {
                    ForEach(summary.recent) { entry in
                        HStack(spacing: 12) {
                            SymbolBadge(systemName: entry.symbolName, tint: Color.accentColor, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(.body.weight(.semibold))
                                Text(entry.timeLabel)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section {
                HStack {
                    Text("Read-only")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    InfoButton(
                        title: "Huckleberry",
                        message: "Diapers and feeds are read from Huckleberry. Log the next change there."
                    )
                }
                if summary.skippedRecords > 0 {
                    Text("Some entries were skipped.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await jack.refresh()
            await reminders.refresh()
        }
        .hubCanvas()
    }

    private func header(_ summary: JackSummary) -> String {
        if let age = summary.ageText {
            return "\(summary.childName) · \(age)"
        }
        return summary.childName
    }

    private func statTile(symbol: String, tint: Color, value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SymbolBadge(systemName: symbol, tint: tint, size: 32)
            Text(value)
                .font(.title2.weight(.bold))
                .minimumScaleFactor(0.55)
                .lineLimit(1)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .hubCard(radius: 18)
        .accessibilityElement(children: .combine)
    }

    private func feedTile(_ summary: JackSummary) -> some View {
        let typical = jack.dashboard?.typicalFeedCount
        let progress = feedProgress(today: summary.feedCountToday, typical: typical)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SymbolBadge(systemName: "fork.knife", tint: Color.accentColor, size: 32)
                Spacer()
                ProgressRing(progress: progress, tint: Color.accentColor)
                    .frame(width: 36, height: 36)
            }
            Text("\(summary.feedCountToday)")
                .font(.system(size: 28, weight: .bold, design: .rounded))
            Text(feedCaption(typical: typical))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .hubCard(radius: 18)
        .accessibilityElement(children: .combine)
    }

    private func feedCaption(typical: Int?) -> String {
        if let typical {
            return "feeds · \(typical) usual"
        }
        return "feeds today"
    }

    private func feedProgress(today: Int, typical: Int?) -> Double {
        guard let typical, typical > 0 else {
            if today > 0 {
                return 1
            }
            return 0
        }
        return min(Double(today) / Double(typical), 1)
    }

    private func feedChart(_ data: JackDashboardData) -> some View {
        let maxValue = max(data.days.map(\.feedCount).max() ?? 0, 1)
        return Chart(data.days) { day in
            BarMark(
                x: .value("Day", day.start, unit: .day),
                y: .value("Feeds", day.feedCount)
            )
            .foregroundStyle(Color.accentColor)
            .cornerRadius(4)
            .annotation(position: .overlay, alignment: .top) {
                if day.feedCount > 0, Double(day.feedCount) >= Double(maxValue) * 0.2 {
                    Text("\(day.feedCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.top, 3)
                }
            }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0.0...Double(maxValue))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .accessibilityLabel("Feeds per day for the last 7 days")
    }

    private func milkChart(_ data: JackDashboardData, unit: VolumeUnit) -> some View {
        let maxValue = max(data.days.map(\.milk).max() ?? 0, 1.0)
        return Chart(data.days) { day in
            BarMark(
                x: .value("Day", day.start, unit: .day),
                y: .value(unit.label, day.milk)
            )
            .foregroundStyle(Color("HubHoney"))
            .cornerRadius(4)
            .annotation(position: .overlay, alignment: .top) {
                if day.milk > 0, day.milk >= maxValue * 0.2 {
                    Text(VolumeText.bothUnits(day.milk, unit: unit))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.top, 3)
                }
            }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0.0...maxValue)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .accessibilityLabel("Bottle milk per day in \(unit.label)")
    }

    private func diaperChart(_ data: JackDashboardData) -> some View {
        let peak = max(data.days.map { $0.wet + $0.dirty + $0.both + $0.dry }.max() ?? 0, 1)
        return Chart(data.diaperBars) { bar in
            BarMark(
                x: .value("Day", bar.start, unit: .day),
                y: .value("Diapers", bar.count)
            )
            .foregroundStyle(by: .value("Type", bar.type))
            .cornerRadius(4)
            .annotation(position: .overlay, alignment: .center) {
                if bar.count > 0, Double(bar.count) >= Double(peak) * 0.15 {
                    Text("\(bar.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .chartForegroundStyleScale([
            "Wet": Color.accentColor,
            "Dirty": Color("HubHoney"),
            "Both": Color.orange,
            "Dry": Color.secondary
        ])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartYScale(domain: 0.0...Double(peak))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .accessibilityLabel("Diapers per day by type")
    }
}

#Preview("Jack") {
    JackView()
        .hubPreview()
}
