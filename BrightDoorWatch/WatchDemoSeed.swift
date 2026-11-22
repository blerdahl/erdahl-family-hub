#if DEBUG
import Foundation

/// DEBUG-only watch snapshot used when capturing App Store screenshots
/// in CI, where the phone's WatchConnectivity context never arrives.
enum WatchDemoSeed {
    private(set) static var isActive = false

    @MainActor
    static func applyIfNeeded(to connectivity: WatchConnectivityBridge, nursingTimer: WatchNursingTimerStore) {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SeedWatchDemo") else { return }
        isActive = true
        let wrenID = "demo-kid-wren"
        connectivity.applyDemoSnapshot(
            BrightDoorWatchSnapshot(
                kids: [
                    BrightDoorWatchKidStatus(
                        id: wrenID,
                        name: "Wren",
                        lastFeedText: "32 min ago",
                        lastDiaperText: "1 hr ago",
                        isAsleep: false,
                        awakeOrAsleepText: "Awake 32 min",
                        nextFeedText: "Next feed around 4:15 AM",
                        nextNapText: nil
                    ),
                    BrightDoorWatchKidStatus(
                        id: "demo-kid-theo",
                        name: "Theo",
                        lastFeedText: "3 hr ago",
                        lastDiaperText: "2 hr ago",
                        isAsleep: false,
                        awakeOrAsleepText: "Awake 3 hr",
                        nextFeedText: nil,
                        nextNapText: "Nap window 1:00–2:30 PM"
                    )
                ],
                selectedKidID: wrenID,
                isPremium: true,
                updatedAt: Date()
            )
        )
        if arguments.contains("-SeedWatchNursing") {
            nursingTimer.start(kidID: wrenID, side: .breastLeft)
        }
    }
}
#endif
