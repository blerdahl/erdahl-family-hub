import AppIntents
import SwiftUI
import WidgetKit

/// Shared by every widget in this file (and `BrightDoorQuickLogWidget`) —
/// each just needs the latest snapshot, the same way `BrightDoorStatusWidget`
/// already does, so one provider covers all of them.
struct BrightDoorSnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: BrightDoorWidgetSnapshot
}

struct BrightDoorSnapshotProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BrightDoorSnapshotEntry {
        BrightDoorSnapshotEntry(date: .now, snapshot: BrightDoorStatusProvider.placeholderSnapshot)
    }

    func snapshot(for configuration: SelectChildIntent, in context: Context) async -> BrightDoorSnapshotEntry {
        let snapshot = BrightDoorWidgetStore.read(childID: configuration.child?.id) ?? BrightDoorStatusProvider.placeholderSnapshot
        return BrightDoorSnapshotEntry(date: .now, snapshot: snapshot)
    }

    func timeline(for configuration: SelectChildIntent, in context: Context) async -> Timeline<BrightDoorSnapshotEntry> {
        let snapshot = BrightDoorWidgetStore.read(childID: configuration.child?.id) ?? BrightDoorStatusProvider.placeholderSnapshot
        // See `BrightDoorStatusProvider.timeline` — same multi-entry cadence.
        let entries = BrightDoorTimelineSchedule.entryDates().map { BrightDoorSnapshotEntry(date: $0, snapshot: snapshot) }
        return Timeline(entries: entries, policy: .after(entries.last?.date ?? Date().addingTimeInterval(15 * 60)))
    }
}

/// Lock Screen Sleep widget: one tap starts or ends sleep for the selected
/// child. Its own widget kind (separate from `BrightDoorFeedWidget` and
/// `BrightDoorDiaperWidget`) so Ben and Jordyn can each pin just the one
/// they want.
struct BrightDoorSleepWidget: Widget {
    let kind = BrightDoorWidgetKind.sleep.rawValue

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectChildIntent.self, provider: BrightDoorSnapshotProvider()) { entry in
            BrightDoorSleepCircularView(entry: entry)
        }
        .configurationDisplayName("Sleep")
        .description("Start or stop sleep with one tap.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct BrightDoorSleepCircularView: View {
    let entry: BrightDoorSnapshotEntry

    /// The kid this entry's snapshot was resolved for — already picked by
    /// `SelectChildIntent`'s configuration (or the app's default), so the
    /// log intent just repeats it rather than re-resolving.
    private var child: ChildEntity? {
        entry.snapshot.childID.map { ChildEntity(id: $0, name: entry.snapshot.childName) }
    }

    var body: some View {
        Button(intent: StartStopSleepIntent(child: child)) {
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
    let kind = BrightDoorWidgetKind.feed.rawValue

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectChildIntent.self, provider: BrightDoorSnapshotProvider()) { entry in
            BrightDoorFeedCircularView(entry: entry)
        }
        .configurationDisplayName("Feed")
        .description("Log a feed with one tap, repeating the last amount and type.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct BrightDoorFeedCircularView: View {
    let entry: BrightDoorSnapshotEntry

    private var child: ChildEntity? {
        entry.snapshot.childID.map { ChildEntity(id: $0, name: entry.snapshot.childName) }
    }

    var body: some View {
        Button(intent: LogFeedIntent(child: child)) {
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
    let kind = BrightDoorWidgetKind.diaper.rawValue

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectChildIntent.self, provider: BrightDoorSnapshotProvider()) { entry in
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
