import SwiftUI
import WidgetKit

/// Home Screen/Lock Screen "Today" widget: events still ahead today, to-dos
/// due, the grocery count, and the selected kid's last feed. Reads
/// `BrightDoorTodaySummaryStore` (written by the app's
/// `TodayWidgetSummaryWriter`) and the kid snapshot the other widgets use.
struct BrightDoorTodayEntry: TimelineEntry {
    let date: Date
    let summary: BrightDoorTodaySummary?
    let childName: String?
    let lastFeedAt: Date?
    var kidCount: Int = 1
}

struct BrightDoorTodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> BrightDoorTodayEntry {
        let now = Date()
        let summary = BrightDoorTodaySummary(
            day: Calendar.current.startOfDay(for: now),
            timedEvents: [BrightDoorTodaySummary.Event(title: "Swim lesson", start: now.addingTimeInterval(2 * 60 * 60))],
            allDayEventCount: 0,
            todosDue: 2,
            groceryCount: 5,
            updatedAt: now
        )
        return BrightDoorTodayEntry(date: now, summary: summary, childName: nil, lastFeedAt: now.addingTimeInterval(-90 * 60))
    }

    func getSnapshot(in context: Context, completion: @escaping (BrightDoorTodayEntry) -> Void) {
        completion(entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BrightDoorTodayEntry>) -> Void) {
        let entries = BrightDoorTodaySummary.timelineDates(BrightDoorTimelineSchedule.entryDates()).map { entry(at: $0) }
        completion(Timeline(entries: entries, policy: .after(entries.last?.date ?? Date().addingTimeInterval(15 * 60))))
    }

    private func entry(at date: Date) -> BrightDoorTodayEntry {
        let kid = BrightDoorWidgetStore.read(childID: nil)
        return BrightDoorTodayEntry(
            date: date,
            summary: BrightDoorTodaySummaryStore.read(),
            childName: kid?.childName,
            lastFeedAt: kid?.lastFeedAt,
            kidCount: BrightDoorWidgetStore.readChildren().count
        )
    }
}

struct BrightDoorTodayWidget: Widget {
    let kind = BrightDoorWidgetKind.today.rawValue

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BrightDoorTodayProvider()) { entry in
            BrightDoorTodayView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("Events left today, to-dos due, groceries, and the last feed.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct BrightDoorTodayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BrightDoorTodayEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                BrightDoorHearthPalette.cream
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular:
            rectangularView
        case .systemMedium:
            mediumView
        default:
            smallView
        }
    }

    private var isCurrent: Bool {
        entry.summary?.isCurrent(at: entry.date) ?? false
    }

    private var remainingEvents: [BrightDoorTodaySummary.Event] {
        entry.summary?.remainingEvents(at: entry.date) ?? []
    }

    private var eventsLine: String {
        guard isCurrent else { return "Open BrightDoor to update" }
        let count = remainingEvents.count
        switch count {
        case 0: return "No more events"
        case 1: return "1 event left"
        default: return "\(count) events left"
        }
    }

    private var todosLine: String? {
        guard isCurrent, let todos = entry.summary?.todosDue, todos > 0 else { return nil }
        return todos == 1 ? "1 to-do due" : "\(todos) to-dos due"
    }

    private var groceriesLine: String? {
        guard let count = entry.summary?.groceryCount, count > 0 else { return nil }
        return count == 1 ? "1 grocery" : "\(count) groceries"
    }

    private var feedLine: String? {
        guard let lastFeed = entry.lastFeedAt else { return nil }
        let lead = BrightDoorTodaySummary.feedLead(childName: entry.childName, kidCount: entry.kidCount)
        return "\(lead) \(BrightDoorTimeText.short(lastFeed))"
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today")
                .font(.headline)
                .fontDesign(.serif)
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
            line(eventsLine, systemImage: "calendar", tint: BrightDoorHearthPalette.sage)
            if let todosLine {
                line(todosLine, systemImage: "checklist", tint: BrightDoorHearthPalette.amber)
            }
            if let groceriesLine {
                line(groceriesLine, systemImage: "cart.fill", tint: BrightDoorHearthPalette.amber)
            }
            if let feedLine {
                line(feedLine, systemImage: "drop.fill", tint: BrightDoorHearthPalette.sage)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mediumView: some View {
        HStack(alignment: .top, spacing: 12) {
            smallView
            VStack(alignment: .leading, spacing: 4) {
                Text("Up next")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BrightDoorHearthPalette.ink.opacity(0.7))
                if remainingEvents.isEmpty {
                    Text(isCurrent ? "Nothing else on the calendar" : "—")
                        .font(.caption)
                        .foregroundStyle(BrightDoorHearthPalette.ink)
                } else {
                    ForEach(Array(remainingEvents.prefix(3).enumerated()), id: \.offset) { _, event in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(event.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text(BrightDoorTimeText.short(event.start))
                                .font(.caption2)
                                .foregroundStyle(BrightDoorHearthPalette.ink.opacity(0.7))
                        }
                        .foregroundStyle(BrightDoorHearthPalette.ink)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(eventsLine)
                .font(.headline)
                .widgetAccentable()
            Text([todosLine, groceriesLine].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
            if let feedLine {
                Text(feedLine)
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ text: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption)
                .foregroundStyle(tint)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrightDoorHearthPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
