import WidgetKit

@main
struct BrightDoorWidgetsBundle: WidgetBundle {
    var body: some Widget {
        BrightDoorStatusWidget()
        BrightDoorLiveActivityWidget()
    }
}
