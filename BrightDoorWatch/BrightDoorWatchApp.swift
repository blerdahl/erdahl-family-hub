import SwiftUI

@main
struct BrightDoorWatchApp: App {
    @State private var connectivity = WatchConnectivityBridge()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(connectivity)
                .task { connectivity.activate() }
        }
    }
}
