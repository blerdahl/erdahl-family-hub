import SwiftUI
import WidgetKit

/// Home Screen/Lock Screen "Groceries" widget: how many items are left on
/// the list, written by `ReminderStore` through
/// `BrightDoorWidgetStore.writeGroceryRemainingCount`. Not kid-scoped like
/// every other widget in this target, so it uses a plain `TimelineProvider`
/// rather than `SelectChildIntent`'s per-child configuration.
struct BrightDoorGroceryEntry: TimelineEntry {
    let date: Date
    let remainingCount: Int?
}

struct BrightDoorGroceryProvider: TimelineProvider {
    func placeholder(in context: Context) -> BrightDoorGroceryEntry {
        BrightDoorGroceryEntry(date: .now, remainingCount: 3)
    }

    func getSnapshot(in context: Context, completion: @escaping (BrightDoorGroceryEntry) -> Void) {
        completion(BrightDoorGroceryEntry(date: .now, remainingCount: BrightDoorWidgetStore.readGroceryRemainingCount()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BrightDoorGroceryEntry>) -> Void) {
        let count = BrightDoorWidgetStore.readGroceryRemainingCount()
        // Same multi-entry cadence as `BrightDoorStatusProvider` — the count
        // itself only changes when `ReminderStore` reloads, but WidgetKit
        // still re-polls the app-group snapshot periodically on its own in
        // case an explicit reload was missed.
        let entries = BrightDoorTimelineSchedule.entryDates().map { BrightDoorGroceryEntry(date: $0, remainingCount: count) }
        completion(Timeline(entries: entries, policy: .after(entries.last?.date ?? Date().addingTimeInterval(15 * 60))))
    }
}

struct BrightDoorGroceryWidget: Widget {
    let kind = BrightDoorWidgetKind.groceries.rawValue

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BrightDoorGroceryProvider()) { entry in
            BrightDoorGroceryView(entry: entry)
        }
        .configurationDisplayName("Groceries and household goods")
        .description("How many items are left on the grocery list.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct BrightDoorGroceryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BrightDoorGroceryEntry

    var body: some View {
        content
            .widgetURL(BrightDoorDeepLink.groceriesURL())
            .containerBackground(for: .widget) {
                BrightDoorHearthPalette.cream
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            circularView
        case .accessoryRectangular:
            rectangularView
        default:
            smallView
        }
    }

    private var circularView: some View {
        VStack(spacing: 2) {
            Image(systemName: "cart.fill")
                .font(.caption2)
                .foregroundStyle(BrightDoorHearthPalette.amber)
            Text(countText)
                .font(.caption2)
                .minimumScaleFactor(0.6)
        }
    }

    private var rectangularView: some View {
        HStack(spacing: 4) {
            Image(systemName: "cart.fill")
                .foregroundStyle(BrightDoorHearthPalette.amber)
            Text(statusLine)
        }
        .font(.caption)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Groceries & Home")
                .font(.headline)
                .fontDesign(.serif)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
            HStack(spacing: 4) {
                Image(systemName: "cart.fill")
                    .foregroundStyle(BrightDoorHearthPalette.amber)
                Text(statusLine)
            }
            .font(.subheadline)
            .foregroundStyle(BrightDoorHearthPalette.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var countText: String {
        entry.remainingCount.map(String.init) ?? "—"
    }

    private var statusLine: String {
        guard let count = entry.remainingCount else { return "No list yet" }
        switch count {
        case 0: return "All done"
        case 1: return "1 item left"
        default: return "\(count) items left"
        }
    }
}
