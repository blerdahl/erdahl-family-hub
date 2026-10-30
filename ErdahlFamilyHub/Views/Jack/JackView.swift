import Charts
import SwiftUI

struct JackView: View {
    @Environment(JackStore.self) private var jack
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule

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
            ContentUnavailableView {
                Label("Couldn’t Load Huckleberry", systemImage: "figure.and.child.holdinghands")
            } description: {
                Text(jack.statusMessage ?? HuckleberryError.network.localizedDescription)
            } actions: {
                Button("Try Again") {
                    Task { await jack.refresh() }
                }
                .buttonStyle(.borderedProminent)
            }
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
                summaryBlock(
                    eyebrow: "Last diaper",
                    title: diaperTitle(summary),
                    detail: countLine(summary.diaperCountToday, noun: "diaper", extra: nil)
                )
                summaryBlock(
                    eyebrow: "Last feed",
                    title: feedTitle(summary),
                    detail: countLine(summary.feedCountToday, noun: "feed", extra: summary.bottleTotalText.map { "\($0) by bottle" })
                )
                if let dashboard = jack.dashboard {
                    Text(intervalLine(dashboard))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } header: {
                if let age = summary.ageText {
                    Text("\(summary.childName) · \(age)")
                } else {
                    Text(summary.childName)
                }
            }

            MilestonesSection()

            if let dashboard = jack.dashboard {
                Section {
                    feedChart(dashboard)
                        .frame(height: 180)
                } header: {
                    Text("Feeds")
                } footer: {
                    Text("Feeds logged each day for the last 7 days.")
                }

                if dashboard.showsMilk, let unit = dashboard.milkUnit {
                    Section {
                        milkChart(dashboard, unit: unit)
                            .frame(height: 180)
                    } header: {
                        Text("Milk · \(unit.label)")
                    } footer: {
                        Text("Bottle amounts only. Nursing doesn’t include a volume, so it isn’t in this chart.")
                    }
                } else {
                    Section {
                        Text("No bottle amounts in the last 7 days, so there isn’t a milk chart.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    diaperChart(dashboard)
                        .frame(height: 200)
                } header: {
                    Text("Diapers")
                } footer: {
                    Text(dashboard.includesDry
                         ? "Each diaper is counted once. Dry is shown because Huckleberry logged it."
                         : "Each diaper is counted once, as wet, dirty, or both.")
                }
            }

            if !summary.recent.isEmpty {
                Section("Today") {
                    ForEach(summary.recent) { entry in
                        HStack(spacing: 12) {
                            Image(systemName: entry.symbolName)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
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
                Text("Read-only from Huckleberry. Log the next change in the Huckleberry app.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if summary.skippedRecords > 0 {
                    Text("Some entries were skipped because they didn’t match the expected Huckleberry format.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .refreshable {
            await jack.refresh()
            await reminders.refresh()
        }
        .hubCanvas()
    }

    private func feedChart(_ data: JackDashboardData) -> some View {
        Chart(data.days) { day in
            BarMark(
                x: .value("Day", day.start, unit: .day),
                y: .value("Feeds", day.feedCount)
            )
            .foregroundStyle(Color.accentColor)
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0.0...Double(max(data.days.map(\.feedCount).max() ?? 0, 1)))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .accessibilityLabel("Feeds per day for the last 7 days")
    }

    private func milkChart(_ data: JackDashboardData, unit: VolumeUnit) -> some View {
        Chart(data.days) { day in
            BarMark(
                x: .value("Day", day.start, unit: .day),
                y: .value(unit.label, day.milk)
            )
            .foregroundStyle(Color("HubHoney"))
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0.0...max(data.days.map(\.milk).max() ?? 0, 1.0))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .accessibilityLabel("Bottle milk per day in \(unit.label)")
    }

    private func diaperChart(_ data: JackDashboardData) -> some View {
        let peak = data.days.map { $0.wet + $0.dirty + $0.both + $0.dry }.max() ?? 0
        return Chart(data.diaperBars) { bar in
            BarMark(
                x: .value("Day", bar.start, unit: .day),
                y: .value("Diapers", bar.count)
            )
            .foregroundStyle(by: .value("Type", bar.type))
        }
        .chartForegroundStyleScale([
            "Wet": Color.accentColor,
            "Dirty": Color("HubHoney"),
            "Both": Color.orange,
            "Dry": Color.secondary
        ])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartYScale(domain: 0.0...Double(max(peak, 1)))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .accessibilityLabel("Diapers per day by type")
    }

    private func intervalLine(_ data: JackDashboardData) -> String {
        if let text = data.averageFeedIntervalText {
            return "Average gap between feeds · \(text)"
        }
        return "Log another feed in Huckleberry to see an average gap."
    }

    private func summaryBlock(eyebrow: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func diaperTitle(_ summary: JackSummary) -> String {
        guard let kind = summary.lastDiaperText, let ago = summary.lastDiaperAgo else {
            return "Nothing in the last week"
        }
        return "\(kind) · \(ago)"
    }

    private func feedTitle(_ summary: JackSummary) -> String {
        guard let kind = summary.lastFeedText, let ago = summary.lastFeedAgo else {
            return "Nothing in the last week"
        }
        return "\(kind) · \(ago)"
    }

    private func countLine(_ count: Int, noun: String, extra: String?) -> String {
        let word = count == 1 ? noun : "\(noun)s"
        var line = "\(count) \(word) today"
        if let extra {
            line += " · \(extra)"
        }
        return line
    }
}
