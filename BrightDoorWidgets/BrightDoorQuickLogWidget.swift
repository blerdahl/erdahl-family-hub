import AppIntents
import SwiftUI
import WidgetKit

/// Home Screen "Quick Log" widget: Feed, Sleep, Wet, and Dirty buttons so a
/// feed, sleep toggle, or diaper can be logged without opening BrightDoor.
/// Shows the snapshot's `confirmationText` right after a tap ("Logged a 4 oz
/// bottle for the child at 6:12 PM"); otherwise shows the same status lines
/// `BrightDoorStatusWidget` does.
struct BrightDoorQuickLogWidget: Widget {
    let kind = BrightDoorWidgetKind.quickLog.rawValue

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectChildIntent.self, provider: BrightDoorSnapshotProvider()) { entry in
            BrightDoorQuickLogView(entry: entry)
        }
        .configurationDisplayName("Quick Log")
        .description("Log a feed, sleep, or diaper without opening BrightDoor.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BrightDoorQuickLogView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BrightDoorSnapshotEntry

    /// The kid this entry's snapshot was resolved for — already picked by
    /// `SelectChildIntent`'s configuration (or the app's default), so each
    /// log intent just repeats it rather than re-resolving.
    private var child: ChildEntity? {
        entry.snapshot.childID.map { ChildEntity(id: $0, name: entry.snapshot.childName) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            buttons
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .containerBackground(for: .widget) {
            BrightDoorHearthPalette.cream
        }
    }

    @ViewBuilder
    private var header: some View {
        if let confirmation = entry.snapshot.confirmationText {
            Text(confirmation)
                .font(.caption.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        } else {
            Text(entry.snapshot.childName)
                .font(.headline)
                .fontDesign(.serif)
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        let asleep = entry.snapshot.sleepStartedAt != nil
        let sleepImage = asleep ? "moon.zzz.fill" : "sun.max.fill"
        let sleepLabel = asleep ? "Wake" : "Sleep"
        if family == .systemSmall {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    quickButton(intent: LogFeedIntent(child: child), systemImage: "fork.knife", label: "Feed")
                    quickButton(intent: StartStopSleepIntent(child: child), systemImage: sleepImage, label: sleepLabel)
                }
                HStack(spacing: 6) {
                    quickButton(intent: LogDiaperIntent(kind: .wet, child: child), systemImage: "drop.fill", label: "Wet")
                    quickButton(intent: LogDiaperIntent(kind: .dirty, child: child), systemImage: "drop.fill", label: "Dirty")
                }
            }
        } else {
            HStack(spacing: 6) {
                quickButton(intent: LogFeedIntent(child: child), systemImage: "fork.knife", label: "Feed")
                quickButton(intent: StartStopSleepIntent(child: child), systemImage: sleepImage, label: sleepLabel)
                quickButton(intent: LogDiaperIntent(kind: .wet, child: child), systemImage: "drop.fill", label: "Wet")
                quickButton(intent: LogDiaperIntent(kind: .dirty, child: child), systemImage: "drop.fill", label: "Dirty")
            }
        }
    }

    private func quickButton<I: AppIntent>(intent: I, systemImage: String, label: String) -> some View {
        Button(intent: intent) {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                Text(label)
                    .font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.bordered)
        .tint(BrightDoorHearthPalette.sage)
    }
}
