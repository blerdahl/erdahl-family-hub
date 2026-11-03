import AppIntents
import SwiftUI
import WidgetKit

/// Hearth palette for the widget extension, in plain `Color` literals rather
/// than asset-catalog names: the extension has no `Assets.xcassets` of its
/// own, and this keeps it that way.
enum BrightDoorHearthPalette {
    static let cream = Color(red: 0.97, green: 0.94, blue: 0.88)
    static let terracotta = Color(red: 0.73, green: 0.38, blue: 0.27)
    static let sage = Color(red: 0.58, green: 0.64, blue: 0.52)
}

struct BrightDoorStatusEntry: TimelineEntry {
    let date: Date
    let snapshot: BrightDoorWidgetSnapshot
}

struct BrightDoorStatusProvider: AppIntentTimelineProvider {
    static let placeholderSnapshot = BrightDoorWidgetSnapshot(
        childName: "Child",
        lastFeedAt: nil,
        lastFeedAmountText: nil,
        lastDiaperAt: nil,
        lastDiaperKind: nil,
        sleepStartedAt: nil,
        updatedAt: .now
    )

    func placeholder(in context: Context) -> BrightDoorStatusEntry {
        BrightDoorStatusEntry(date: .now, snapshot: Self.placeholderSnapshot)
    }

    func snapshot(for configuration: SelectChildIntent, in context: Context) async -> BrightDoorStatusEntry {
        let snapshot = BrightDoorWidgetStore.read(childID: configuration.child?.id) ?? Self.placeholderSnapshot
        return BrightDoorStatusEntry(date: .now, snapshot: snapshot)
    }

    func timeline(for configuration: SelectChildIntent, in context: Context) async -> Timeline<BrightDoorStatusEntry> {
        let snapshot = BrightDoorWidgetStore.read(childID: configuration.child?.id) ?? Self.placeholderSnapshot
        // Multiple entries, 15 minutes apart, rather than one far-future
        // entry: the "time since" text ticks on its own either way, but
        // this makes WidgetKit re-poll the app-group snapshot every 15
        // minutes on its own in case an explicit reload was missed — see
        // `BrightDoorTimelineSchedule`.
        let entries = BrightDoorTimelineSchedule.entryDates().map { BrightDoorStatusEntry(date: $0, snapshot: snapshot) }
        return Timeline(entries: entries, policy: .after(entries.last?.date ?? Date().addingTimeInterval(15 * 60)))
    }
}

struct BrightDoorStatusWidget: Widget {
    let kind = BrightDoorWidgetKind.status.rawValue

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectChildIntent.self, provider: BrightDoorStatusProvider()) { entry in
            BrightDoorStatusView(entry: entry)
        }
        .configurationDisplayName("BrightDoor")
        .description("Time since the last feed, diaper, and sleep.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .systemSmall])
    }
}

struct BrightDoorStatusView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BrightDoorStatusEntry

    var body: some View {
        content
            .widgetURL(BrightDoorDeepLink.kidsURL(childID: entry.snapshot.childID))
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
        case .accessoryInline:
            inlineView
        default:
            smallView
        }
    }

    private var circularView: some View {
        VStack(spacing: 2) {
            Image(systemName: "fork.knife")
                .font(.caption2)
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
            if let lastFeedAt = entry.snapshot.lastFeedAt {
                Text(lastFeedAt, style: .relative)
                    .font(.caption2)
                    .minimumScaleFactor(0.6)
            } else {
                Text("—")
                    .font(.caption2)
            }
        }
    }

    private var inlineView: some View {
        Group {
            if let lastFeedAt = entry.snapshot.lastFeedAt {
                Text("Fed \(Text(lastFeedAt, style: .relative)) ago")
            } else {
                Text("No feed logged")
            }
        }
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.snapshot.childName)
                .font(.caption.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
            feedLine
            diaperLine
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.snapshot.childName)
                .font(.headline)
                .fontDesign(.serif)
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
            feedLine
            diaperLine
            sleepLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var feedLine: some View {
        HStack(spacing: 4) {
            Image(systemName: "fork.knife")
                .foregroundStyle(BrightDoorHearthPalette.sage)
            if let lastFeedAt = entry.snapshot.lastFeedAt {
                Text(lastFeedAt, style: .relative)
                if let amount = entry.snapshot.lastFeedAmountText {
                    Text("· \(amount)")
                }
            } else {
                Text("No feed yet")
            }
        }
        .font(.caption)
    }

    @ViewBuilder
    private var diaperLine: some View {
        HStack(spacing: 4) {
            Image(systemName: "drop.fill")
                .foregroundStyle(BrightDoorHearthPalette.sage)
            if let lastDiaperAt = entry.snapshot.lastDiaperAt {
                Text(lastDiaperAt, style: .relative)
                if let kind = entry.snapshot.lastDiaperKind {
                    Text("· \(kind)")
                }
            } else {
                Text("No diaper yet")
            }
        }
        .font(.caption)
    }

    @ViewBuilder
    private var sleepLine: some View {
        HStack(spacing: 4) {
            Image(systemName: entry.snapshot.sleepStartedAt == nil ? "sun.max.fill" : "moon.zzz.fill")
                .foregroundStyle(BrightDoorHearthPalette.sage)
            if let startedAt = entry.snapshot.sleepStartedAt {
                Text(startedAt, style: .timer)
            } else {
                Text("Awake")
            }
        }
        .font(.caption)
    }
}
