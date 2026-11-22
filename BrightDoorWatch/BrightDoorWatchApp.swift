import SwiftUI

@main
struct BrightDoorWatchApp: App {
    @State private var connectivity = WatchConnectivityBridge()
    @State private var nursingTimer = WatchNursingTimerStore()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(connectivity)
                .environment(nursingTimer)
                .task {
                    connectivity.activate()
                    #if DEBUG
                    WatchDemoSeed.applyIfNeeded(to: connectivity, nursingTimer: nursingTimer)
                    #endif
                }
        }
    }
}
