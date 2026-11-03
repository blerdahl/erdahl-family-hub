import SwiftUI
import WidgetKit

/// Shared by every widget in this file (and `BrightDoorQuickLogWidget`) —
/// each just needs the latest snapshot, the same way `BrightDoorStatusWidget`
/// already does, so one provider covers all of them.
struct BrightDoorSnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: BrightDoorWidgetSnapshot
}

struct BrightDoorSnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> BrightDoorSnapshotEntry {
        BrightDoorSnapshotEntry(date: .now, snapshot: BrightDoorStatusProvider.placeholderSnapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (BrightDoorSnapshotEntry) -> Void) {
        let snapshot = BrightDoorWidgetStore.read() ?? BrightDoorStatusProvider.placeholderSnapshot
        completion(BrightDoorSnapshotEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BrightDoorSnapshotEntry>) -> Void) {
        let snapshot = BrightDoorWidgetStore.read() ?? BrightDoorStatusProvider.placeholderSnapshot
        let entry = BrightDoorSnapshotEntry(date: .now, snapshot: snapshot)
        let nextRefresh = Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

/// Lock Screen Sleep widget: one tap starts or ends sleep for the selected
/// child. Its own widget kind (separate from `BrightDoorFeedWidget` and
/// `BrightDoorDiaperWidget`) so Ben and Jordyn can each pin just the one
/// they want.
struct BrightDoorSleepWidget: Widget {
    let kind = "BrightDoorSleepWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BrightDoorSnapshotProvider()) { entry in
            BrightDoorSleepCircularView(entry: entry)
        }
        .configurationDisplayName("Sleep")
        .description("Start or stop sleep with one tap.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct BrightDoorSleepCircularView: View {
    let entry: BrightDoorSnapshotEntry

    var body: some View {
        Button(intent: StartStopSleepIntent()) {
            VStack(spacing: 2) {
                Image(systemName: entry.snapshot.sleepStartedAt == nil ? "sun.max.fill" : "moon.zzz.fill")
                    .font(.caption)
                if let startedAt = entry.snapshot.sleepStartedAt {
                    Text(startedAt, style: .timer)
                        .font(.caption2)
                        .minimumScaleFactor(0.6)
                } else {
                    Text("Sleep")
                        .font(.caption2)
                }
            }
        }
        .buttonStyle(.plain)
        .tint(BrightDoorHearthPalette.terracotta)
        .containerBackground(for: .widget) {
            BrightDoorHearthPalette.cream
        }
    }
}

/// Lock Screen Feed widget: one tap logs a feed using the last amount and
/// type logged (see `LogFeedIntent`).
struct BrightDoorFeedWidget: Widget {
    let kind = "BrightDoorFeedWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BrightDoorSnapshotProvider()) { entry in
            BrightDoorFeedCircularView(entry: entry)
        }
        .configurationDisplayName("Feed")
        .description("Log a feed with one tap, repeating the last amount and type.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct BrightDoorFeedCircularView: View {
    let entry: BrightDoorSnapshotEntry

    var body: some View {
        Button(intent: LogFeedIntent()) {
            VStack(spacing: 2) {
                Image(systemName: "fork.knife")
                    .font(.caption)
                if let lastFeedAt = entry.snapshot.lastFeedAt {
                    Text(lastFeedAt, style: .relative)
                        .font(.caption2)
                        .minimumScaleFactor(0.6)
                } else {
                    Text("Feed")
                        .font(.caption2)
                }
            }
        }
        .buttonStyle(.plain)
        .tint(BrightDoorHearthPalette.terracotta)
        .containerBackground(for: .widget) {
            BrightDoorHearthPalette.cream
        }
    }
}

/// Lock Screen Diaper widget. A circle is too small to offer a Wet/Dirty
/// choice, so this one just opens the Kids tab's quick diaper picker via
/// `brightdoor://diaper` instead of running an intent directly.
struct BrightDoorDiaperWidget: Widget {
    let kind = "BrightDoorDiaperWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BrightDoorSnapshotProvider()) { entry in
            BrightDoorDiaperCircularView(entry: entry)
        }
        .configurationDisplayName("Diaper")
        .description("Opens the quick diaper picker.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct BrightDoorDiaperCircularView: View {
    let entry: BrightDoorSnapshotEntry

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "drop.fill")
                .font(.caption)
            if let lastDiaperAt = entry.snapshot.lastDiaperAt {
                Text(lastDiaperAt, style: .relative)
                    .font(.caption2)
                    .minimumScaleFactor(0.6)
            } else {
                Text("Diaper")
                    .font(.caption2)
            }
        }
        .widgetURL(BrightDoorDeepLink.diaperPickerURL(childID: entry.snapshot.childID))
        .containerBackground(for: .widget) {
            BrightDoorHearthPalette.cream
        }
    }
}
