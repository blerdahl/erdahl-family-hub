import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct BrightDoorLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BrightDoorTimerAttributes.self) { context in
            lockScreenView(context: context)
                .widgetURL(BrightDoorDeepLink.kidsURL(childID: context.attributes.childID))
                .activityBackgroundTint(BrightDoorHearthPalette.cream)
                .activitySystemActionForegroundColor(BrightDoorHearthPalette.terracotta)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: symbolName(for: context.attributes.kind))
                        .foregroundStyle(BrightDoorHearthPalette.terracotta)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.startedAt, style: .timer)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(BrightDoorHearthPalette.sage)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(statusText(for: context.attributes))
                            .font(.caption.weight(.semibold))
                            .fontDesign(.serif)
                            .foregroundStyle(.white)
                        if context.attributes.kind == .sleep {
                            stopButton(for: context.attributes)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: symbolName(for: context.attributes.kind))
                    .foregroundStyle(BrightDoorHearthPalette.terracotta)
            } compactTrailing: {
                Text(context.state.startedAt, style: .timer)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 44)
            } minimal: {
                Image(systemName: symbolName(for: context.attributes.kind))
                    .foregroundStyle(BrightDoorHearthPalette.terracotta)
            }
            .widgetURL(BrightDoorDeepLink.kidsURL(childID: context.attributes.childID))
        }
    }

    private func lockScreenView(context: ActivityViewContext<BrightDoorTimerAttributes>) -> some View {
        HStack {
            Image(systemName: symbolName(for: context.attributes.kind))
                .foregroundStyle(BrightDoorHearthPalette.terracotta)
            // Explicit ink on the cream background (both resolve light or
            // dark together). Left at the default, the Lock Screen drew this
            // text white on the light cream pill, nearly invisible.
            Text(statusText(for: context.attributes))
                .font(.headline)
                .fontDesign(.serif)
                .foregroundStyle(BrightDoorHearthPalette.ink)
            Spacer()
            Text(context.state.startedAt, style: .timer)
                .font(.title3.monospacedDigit())
                .foregroundStyle(BrightDoorHearthPalette.ink)
                .multilineTextAlignment(.trailing)
            if context.attributes.kind == .sleep {
                stopButton(for: context.attributes)
            }
        }
        .padding()
    }

    /// Ends the sleep this Live Activity is tracking. Reuses
    /// `StartStopSleepIntent`'s toggle, passing this activity's own child so
    /// it ends the right one when more than one kid's sleep is running.
    private func stopButton(for attributes: BrightDoorTimerAttributes) -> some View {
        let child = attributes.childID.map { ChildEntity(id: $0, name: attributes.childName) }
        return Button(intent: StartStopSleepIntent(child: child)) {
            Text("Stop")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(BrightDoorHearthPalette.terracotta)
    }

    private func statusText(for attributes: BrightDoorTimerAttributes) -> String {
        switch attributes.kind {
        case .sleep:
            return "\(attributes.childName) is asleep"
        case .feed:
            return "\(attributes.childName) is feeding"
        }
    }

    private func symbolName(for kind: BrightDoorTimerAttributes.Kind) -> String {
        switch kind {
        case .sleep:
            return "moon.zzz.fill"
        case .feed:
            return "fork.knife"
        }
    }
}
