import Charts
import SwiftUI

struct JackView: View {
    @Environment(JackStore.self) private var jack
    @Environment(ReminderStore.self) private var reminders
    @Environment(CalendarStore.self) private var schedule
    @Environment(FamilyProfileStore.self) private var familyProfile

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    @State private var showingHandoff = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(familyProfile.kidName)
                .navigationBarTitleDisplayMode(.large)
                .hubSettings()
                .toolbar {
                    if (familyProfile.profile?.kids.count ?? 0) > 1 {
                        ToolbarItem(placement: .topBarLeading) {
                            Picker("Child", selection: kidSelection) {
                                ForEach(familyProfile.profile?.kids ?? []) { kid in
                                    Text(kid.name.nilIfBlank ?? "Child").tag(kid.id)
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingHandoff = true
                        } label: {
                            Image(systemName: "arrow.left.arrow.right.circle")
                        }
                        .accessibilityLabel("Hand off")
                    }
                }
                .sheet(isPresented: $showingHandoff) {
                    HandoffView()
                }
                .onChange(of: familyProfile.selectedKidID) { _, _ in
                    Task { await jack.refresh() }
                }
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
            KidsSectionTilesSection()
            MonthlyRecapSection()
        }
        .hubCanvas()
        .hubReadableWidth()
        .refreshable {
            await reminders.refresh()
        }
    }

    @ViewBuilder
    private var signedIn: some View {
        if let summary = jack.summary {
            summaryList(summary)
        } else if jack.isLoading || jack.isAuthenticating {
            LoadingState(title: "Loading \(familyProfile.kidName)’s day")
        } else {
            HubEmptyState(
                systemImage: "figure.and.child.holdinghands",
                message: jack.statusMessage ?? "Couldn’t load Huckleberry.",
                actionTitle: "Try Again",
                tint: HubColor.sectionKids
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
                        tint: HubColor.sectionKids,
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

            FeedLogSection()

            LookingAheadSection()

            MilestonesSection()

            KidsSectionTilesSection()

            MonthlyRecapSection()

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

            DiaperLogSection()

            SleepLogSection()

            SleepSection()

            if !summary.recent.isEmpty {
                let rows = timelineRows(for: summary.recent, now: Date())
                Section("Today") {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        JackTimelineRow(
                            row: row,
                            isFirst: index == 0,
                            isLast: index == rows.count - 1
                        )
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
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
        .hubReadableWidth()
    }

    private func timelineRows(for entries: [JackTimelineEntry], now: Date) -> [JackTimelineRowKind] {
        var rows: [JackTimelineRowKind] = []
        var didInsertNow = false
        for entry in entries {
            if !didInsertNow, entry.start <= now {
                rows.append(.now(now))
                didInsertNow = true
            }
            rows.append(.entry(entry))
        }
        if !didInsertNow {
            rows.append(.now(now))
        }
        return rows
    }

    private var kidSelection: Binding<String> {
        Binding(
            get: { familyProfile.selectedKid?.id ?? "" },
            set: { familyProfile.selectKid($0) }
        )
    }

    private func header(_ summary: JackSummary) -> String {
        let name = familyProfile.kidName
        let birthday = familyProfile.kidBirthday ?? jack.birthdate
        if let birthday, let age = JackSummary.ageText(birthdate: birthday, now: jack.clock(), calendar: jack.calendar) {
            return "\(name) · \(age)"
        }
        if let age = summary.ageText {
            return "\(name) · \(age)"
        }
        return name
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
                SymbolBadge(systemName: "fork.knife", tint: HubColor.sectionKids, size: 32)
                Spacer()
                ProgressRing(progress: progress, tint: HubColor.sectionKids)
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
            .foregroundStyle(HubColor.sectionKids)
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
            "Wet": HubColor.sectionKids,
            "Dirty": Color("HubHoney"),
            "Both": HubColor.clay,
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

private enum JackTimelineRowKind: Identifiable {
    case now(Date)
    case entry(JackTimelineEntry)

    var id: String {
        switch self {
        case .now: "now-marker"
        case .entry(let entry): entry.id
        }
    }
}

extension JackTimelineKind {
    var tint: Color {
        switch self {
        case .feed: HubColor.sectionKids
        case .diaper: HubColor.jordyn
        case .pump: Color("HubHoney")
        case .sleep: HubColor.dustyBlue
        }
    }
}

/// One row of the Today timeline: a fixed-width time column, a connecting
/// line with a colored node, and the event details to the right.
private struct JackTimelineRow: View {
    var row: JackTimelineRowKind
    var isFirst: Bool
    var isLast: Bool

    private static let timeColumnWidth: CGFloat = 60
    private static let nodeSize: CGFloat = 28

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(timeText)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: Self.timeColumnWidth, alignment: .trailing)
                .padding(.top, 6)

            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : Color.secondary.opacity(0.22))
                    .frame(width: 2)
                    .frame(minHeight: 4)
                node
                    .accessibilityHidden(true)
                Rectangle()
                    .fill(isLast ? Color.clear : Color.secondary.opacity(0.22))
                    .frame(width: 2)
                    .frame(minHeight: 4)
            }

            details
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var node: some View {
        switch row {
        case .now:
            Circle()
                .fill(HubColor.sectionKids)
                .frame(width: 10, height: 10)
                .frame(width: Self.nodeSize, height: Self.nodeSize)
        case .entry(let entry):
            ZStack {
                Circle()
                    .fill(entry.kind.tint.opacity(0.18))
                Image(systemName: entry.symbolName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(entry.kind.tint)
            }
            .frame(width: Self.nodeSize, height: Self.nodeSize)
        }
    }

    @ViewBuilder
    private var details: some View {
        switch row {
        case .now:
            Text("Now")
                .font(.footnote.weight(.bold))
                .foregroundStyle(HubColor.sectionKids)
                .padding(.top, 2)
        case .entry(let entry):
            Text(entry.title)
                .font(.body.weight(.semibold))
        }
    }

    private var timeText: String {
        switch row {
        case .now(let date): date.formatted(date: .omitted, time: .shortened)
        case .entry(let entry): entry.timeLabel
        }
    }
}

#Preview("Jack") {
    JackView()
        .hubPreview()
}
