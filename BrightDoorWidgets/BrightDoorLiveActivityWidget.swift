import ActivityKit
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
                    Text(statusText(for: context.attributes))
                        .font(.caption.weight(.semibold))
                        .fontDesign(.serif)
                }
            } compactLeading: {
                Image(systemName: symbolName(for: context.attributes.kind))
                    .foregroundStyle(BrightDoorHearthPalette.terracotta)
            } compactTrailing: {
                Text(context.state.startedAt, style: .timer)
                    .font(.caption2.monospacedDigit())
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
            Text(statusText(for: context.attributes))
                .font(.headline)
                .fontDesign(.serif)
            Spacer()
            Text(context.state.startedAt, style: .timer)
                .font(.title3.monospacedDigit())
                .foregroundStyle(BrightDoorHearthPalette.sage)
        }
        .padding()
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
