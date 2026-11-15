import AppIntents
import SwiftUI
import WidgetKit

/// Control Center controls for the three most common one-tap kid logs —
/// Feed, Diaper, and Sleep — running the exact same `AppIntent`s the Lock
/// Screen widgets already do (`BrightDoorFeedWidget`/`BrightDoorQuickLogWidget`),
/// so a Control Center tap queues through the identical app-group pending-log
/// path. iOS 18 only; `BrightDoorWidgetsBundle` adds these behind
/// `#available(iOS 18.0, *)` since the deployment target is iOS 17.
///
/// Each uses `StaticControlConfiguration` rather than an
/// `AppIntentControlConfiguration` — there is nothing to configure per
/// control, since (like the Lock Screen widgets) each intent falls back to
/// the app's default child when left unconfigured.
@available(iOS 18.0, *)
struct BrightDoorLogFeedControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.erdahl.familyhub.control.logFeed") {
            ControlWidgetButton(action: LogFeedIntent()) {
                Label("Log Feed", systemImage: "fork.knife")
                    .tint(BrightDoorHearthPalette.sage)
            }
        }
        .displayName("Log Feed")
        .description("Logs a feed for your default child, repeating the last amount and type.")
    }
}

@available(iOS 18.0, *)
struct BrightDoorLogDiaperControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.erdahl.familyhub.control.logDiaper") {
            ControlWidgetButton(action: LogDiaperIntent()) {
                Label("Log Diaper", systemImage: "drop.fill")
                    .tint(BrightDoorHearthPalette.sage)
            }
        }
        .displayName("Log Diaper")
        .description("Logs a wet diaper for your default child.")
    }
}

@available(iOS 18.0, *)
struct BrightDoorSleepControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.erdahl.familyhub.control.sleep") {
            ControlWidgetButton(action: StartStopSleepIntent()) {
                Label("Start/Stop Sleep", systemImage: "moon.zzz.fill")
                    .tint(BrightDoorHearthPalette.sage)
            }
        }
        .displayName("Sleep")
        .description("Starts or stops sleep for your default child.")
    }
}
