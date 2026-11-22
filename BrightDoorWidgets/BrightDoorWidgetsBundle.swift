import SwiftUI
import WidgetKit

@main
struct BrightDoorWidgetsBundle: WidgetBundle {
    var body: some Widget {
        BrightDoorStatusWidget()
        BrightDoorLiveActivityWidget()
        BrightDoorSleepWidget()
        BrightDoorFeedWidget()
        BrightDoorDiaperWidget()
        BrightDoorQuickLogWidget()
        BrightDoorGroceryWidget()
        BrightDoorTodayWidget()
        if #available(iOS 18.0, *) {
            BrightDoorLogFeedControlWidget()
            BrightDoorLogDiaperControlWidget()
            BrightDoorSleepControlWidget()
        }
    }
}
