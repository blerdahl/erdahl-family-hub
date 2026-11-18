import Charts
import SwiftUI

/// The rich visual answer shown under an Ask reply: stat tiles plus a small
/// 7-day chart (feed/sleep) or a short list preview (groceries/to-dos/
/// schedule), wrapped in the same stitched Hearth card every other section
/// uses.
struct AskAnswerCardView: View {
    var card: AskAnswerCard

    var body: some View {
        HubSectionCard(icon: icon, title: title, tint: tint) {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch card {
        case .feed(let stats, let chart):
            VStack(alignment: .leading, spacing: 12) {
                statRow(stats)
                barChart(chart, color: tint)
            }
        case .sleep(let stats, let chart):
            VStack(alignment: .leading, spacing: 12) {
                statRow(stats)
                sleepChart(chart)
            }
        case .diaper(let stats):
            statRow(stats)
        case .groceries(let stats, let rows), .todos(let stats, let rows), .schedule(let stats, let rows):
            VStack(alignment: .leading, spacing: 12) {
                statRow(stats)
                listPreview(rows)
            }
        }
    }

    private func statRow(_ stats: [AskStatTile]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(stats, id: \.label) { statTile($0) }
            }
        }
        .scrollClipDisabled()
    }

    private func statTile(_ tile: AskStatTile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SymbolBadge(systemName: tile.systemImage, tint: tint, size: 30)
            Text(tile.value)
                .font(.title3.weight(.bold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(tile.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(12)
        .frame(minWidth: 96, alignment: .topLeading)
        .hubCard(radius: 16)
        .accessibilityElement(children: .combine)
    }

    private func barChart(_ points: [AskChartPoint], color: Color) -> some View {
        Chart(points) { point in
            BarMark(
                x: .value("Day", point.date, unit: .day),
                y: .value("Count", point.value)
            )
            .foregroundStyle(color)
            .cornerRadius(4)
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 110)
        .accessibilityLabel("Feeds per day for the last 7 days")
    }

    private func sleepChart(_ points: [AskChartPoint]) -> some View {
        Chart(points) { point in
            BarMark(
                x: .value("Day", point.date, unit: .day),
                y: .value("Minutes", point.value)
            )
            .foregroundStyle(by: .value("Type", point.series))
            .cornerRadius(4)
        }
        .chartForegroundStyleScale([
            "Day": Color("HubHoney"),
            "Night": HubColor.dustyBlue
        ])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 110)
        .accessibilityLabel("Daytime and night sleep minutes per day for the last 7 days")
    }

    private func listPreview(_ rows: [AskListRow]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { row in
                HStack(spacing: 8) {
                    Circle()
                        .fill(tint)
                        .frame(width: 5, height: 5)
                    Text(row.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let subtitle = row.subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private var icon: String {
        switch card {
        case .feed: return "fork.knife"
        case .sleep: return "moon.zzz.fill"
        case .diaper: return "drop.fill"
        case .groceries: return "cart.fill"
        case .todos: return "checklist"
        case .schedule: return "calendar"
        }
    }

    private var title: String {
        switch card {
        case .feed: return "Feeds this week"
        case .sleep: return "Sleep this week"
        case .diaper: return "Diapers today"
        case .groceries: return "Grocery list"
        case .todos: return "To-dos"
        case .schedule: return "This week"
        }
    }

    private var tint: Color {
        switch card {
        case .feed, .sleep, .diaper: return HubColor.sectionKids
        case .groceries: return HubColor.sectionGroceries
        case .todos: return HubColor.sectionTodos
        case .schedule: return HubColor.sectionSchedule
        }
    }
}

/// Buttons under a rich Ask answer: logging actions for feed/sleep/diaper
/// topics reuse the same full logging sheets the Kids tab uses (so entries
/// land in the same native log, scoped to whichever kid is selected), and
/// every topic gets an "Open <tab>" action that switches `HubNavigation`'s
/// tab and dismisses the Ask sheet, the same way Home's cards do.
struct AskQuickActionsView: View {
    @Environment(HubNavigation.self) private var navigation

    var card: AskAnswerCard
    var dismissAsk: () -> Void

    @State private var showingFeedSheet = false
    @State private var showingDiaperSheet = false
    @State private var showingSleepSheet = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(actions.indices, id: \.self) { index in
                    let action = actions[index]
                    Button(action: action.perform) {
                        Label(action.title, systemImage: action.systemImage)
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(AskPillButtonStyle(tint: tint))
                }
            }
        }
        .scrollClipDisabled()
        .sheet(isPresented: $showingFeedSheet) { FeedLogEditorSheet() }
        .sheet(isPresented: $showingDiaperSheet) { DiaperLogEditorSheet(startDetailsExpanded: true) }
        .sheet(isPresented: $showingSleepSheet) { SleepLogEditorSheet() }
    }

    private struct QuickAction {
        var title: String
        var systemImage: String
        var perform: () -> Void
    }

    private var tint: Color {
        switch card {
        case .feed, .sleep, .diaper: return HubColor.sectionKids
        case .groceries: return HubColor.sectionGroceries
        case .todos: return HubColor.sectionTodos
        case .schedule: return HubColor.sectionSchedule
        }
    }

    private var actions: [QuickAction] {
        switch card {
        case .feed, .sleep, .diaper:
            return [
                QuickAction(title: "Log a Feed", systemImage: "fork.knife") { showingFeedSheet = true },
                QuickAction(title: "Log a Diaper", systemImage: "drop.fill") { showingDiaperSheet = true },
                QuickAction(title: "Log Sleep", systemImage: "moon.zzz.fill") { showingSleepSheet = true },
                QuickAction(title: "Open Kids Tab", systemImage: "arrow.up.right") {
                    navigation.tab = .kids
                    dismissAsk()
                }
            ]
        case .groceries:
            return [
                QuickAction(title: "Open Groceries", systemImage: "arrow.up.right") {
                    navigation.tab = .groceries
                    dismissAsk()
                }
            ]
        case .todos:
            return [
                QuickAction(title: "Open To-Dos", systemImage: "arrow.up.right") {
                    navigation.tab = .todos
                    dismissAsk()
                }
            ]
        case .schedule:
            return [
                QuickAction(title: "Open Schedule", systemImage: "arrow.up.right") {
                    navigation.tab = .schedule
                    dismissAsk()
                }
            ]
        }
    }
}

struct AskPillButtonStyle: ButtonStyle {
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .overlay {
                Capsule().strokeBorder(tint, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
