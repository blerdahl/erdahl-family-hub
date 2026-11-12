import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Hearth palette for the widget extension, in plain `Color` literals rather
/// than asset-catalog names: the extension has no `Assets.xcassets` of its
/// own, and this keeps it that way. Each token is light/dark adaptive via
/// `Color(light:dark:)` below, since `containerBackground` otherwise always
/// painted the light-mode cream even in system dark mode.
enum BrightDoorHearthPalette {
    static let cream = Color(light: Color(red: 0.97, green: 0.94, blue: 0.88), dark: Color(red: 0.12, green: 0.11, blue: 0.11))
    static let terracotta = Color(light: Color(red: 0.73, green: 0.38, blue: 0.27), dark: Color(red: 0.85, green: 0.52, blue: 0.40))
    static let sage = Color(light: Color(red: 0.58, green: 0.64, blue: 0.52), dark: Color(red: 0.69, green: 0.75, blue: 0.63))
    /// Body/caption text — slate in light mode, warm cream in dark, same
    /// pairing `HubColor.ink` uses in the app target.
    static let ink = Color(light: Color(red: 0.24, green: 0.29, blue: 0.32), dark: Color(red: 0.92, green: 0.89, blue: 0.84))
    /// "Needs attention" accent — grocery counts, low-stock style callouts.
    static let amber = Color(light: Color(red: 0.87, green: 0.61, blue: 0.30), dark: Color(red: 0.93, green: 0.70, blue: 0.42))
}

private extension Color {
    /// A `Color` that resolves to `light` or `dark` based on the system
    /// appearance, without needing an asset-catalog color — the widget
    /// extension has none of its own (see `BrightDoorHearthPalette` above).
    init(light: Color, dark: Color) {
        self = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .systemSmall, .systemMedium])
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
        case .systemMedium:
            mediumView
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

    /// Denser layout than `smallView`: the same feed/diaper/sleep lines on
    /// the leading side, plus a "Today" column of counts that doesn't fit
    /// in the small size.
    private var mediumView: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.snapshot.childName)
                    .font(.headline)
                    .fontDesign(.serif)
                    .foregroundStyle(BrightDoorHearthPalette.terracotta)
                feedLine
                diaperLine
                sleepStatusLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            todayCountsColumn
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Unlike `sleepLine`'s running timer, this names the absolute time the
    /// current state started — denser, and reads better next to the
    /// "Today" counts column than a ticking duration would.
    @ViewBuilder
    private var sleepStatusLine: some View {
        HStack(spacing: 4) {
            Image(systemName: entry.snapshot.sleepStartedAt == nil ? "sun.max.fill" : "moon.zzz.fill")
                .foregroundStyle(BrightDoorHearthPalette.sage)
            if let startedAt = entry.snapshot.sleepStartedAt {
                Text("Asleep since \(Text(startedAt, style: .time))")
            } else if let endedAt = entry.snapshot.lastSleepEndAt {
                Text("Awake since \(Text(endedAt, style: .time))")
            } else {
                Text("Awake")
            }
        }
        .font(.caption)
    }

    private var todayCountsColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(BrightDoorHearthPalette.ink)
            countRow(systemImage: "fork.knife", value: entry.snapshot.todayFeedCount, label: "feeds")
            countRow(systemImage: "drop.fill", value: entry.snapshot.todayDiaperCount, label: "diapers")
            if entry.snapshot.todaySleepSeconds > 0 {
                Text("\(Self.sleepDurationText(entry.snapshot.todaySleepSeconds)) sleep")
                    .font(.caption2)
                    .foregroundStyle(BrightDoorHearthPalette.ink.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func countRow(systemImage: String, value: Int, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .foregroundStyle(BrightDoorHearthPalette.sage)
            Text("\(value) \(label)")
        }
        .font(.caption2)
        .foregroundStyle(BrightDoorHearthPalette.ink)
    }

    private static func sleepDurationText(_ seconds: Double) -> String {
        let totalMinutes = Int(seconds / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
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
