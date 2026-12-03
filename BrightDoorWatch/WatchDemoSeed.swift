#if DEBUG
import Foundation

/// DEBUG-only watch snapshot used when capturing screenshots in CI, where
/// the phone's WatchConnectivity context never arrives.
///
/// Flags (all optional, combine freely with `-SeedWatchDemo`):
/// - `-SeedWatchNursing`: a running nursing timer (left side)
/// - `-SeedWatchTwoKids`: two kids, so the Kid picker row shows
/// - `-SeedWatchAsleep`: the first kid is asleep ("End sleep" button)
/// - `-SeedWatchFree`: not Premium, so the upsell shows
/// - `-SeedWatchNoKids`: Premium but no kids, so the empty state shows
/// - `-SeedWatchLongText`: very long name and status strings (clipping check)
/// - `-SeedWatchScrollEnd`: scroll the quick-log screen to the bottom
enum WatchDemoSeed {
    private(set) static var isActive = false

    static var scrollsToEnd: Bool {
        ProcessInfo.processInfo.arguments.contains("-SeedWatchScrollEnd")
    }

    @MainActor
    static func applyIfNeeded(to connectivity: WatchConnectivityBridge, nursingTimer: WatchNursingTimerStore) {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SeedWatchDemo") else { return }
        isActive = true
        let longText = arguments.contains("-SeedWatchLongText")
        let asleep = arguments.contains("-SeedWatchAsleep")
        let wrenID = "demo-kid-wren"
        let wrenName = longText ? "Bartholomew-Alexander" : "Wren"
        // A single kid hides the picker and leaves room for the feed,
        // diaper, and sleep buttons on the first screen.
        var kids = [
            BrightDoorWatchKidStatus(
                id: wrenID,
                name: wrenName,
                lastFeedText: longText ? "4 oz bottle, 32 min ago at the grandparents" : "32 min ago",
                lastDiaperText: longText ? "Wet and dirty, 1 hr 20 min ago" : "1 hr ago",
                isAsleep: asleep,
                awakeOrAsleepText: asleep ? "Asleep 48 min" : (longText ? "Awake 2 hr 45 min, nap window open" : "Awake 32 min"),
                nextFeedText: longText ? "Next feed around 4:15 AM, maybe sooner" : "Next feed around 4:15 AM",
                nextNapText: longText ? "Next nap around 5:30 PM today" : nil
            )
        ]
        if arguments.contains("-SeedWatchTwoKids") {
            kids.append(
                BrightDoorWatchKidStatus(
                    id: "demo-kid-theo",
                    name: "Theo",
                    lastFeedText: "2 hr ago",
                    lastDiaperText: "40 min ago",
                    isAsleep: false,
                    awakeOrAsleepText: "Awake 1 hr",
                    nextFeedText: nil,
                    nextNapText: nil
                )
            )
        }
        if arguments.contains("-SeedWatchNoKids") {
            kids = []
        }
        connectivity.applyDemoSnapshot(
            BrightDoorWatchSnapshot(
                kids: kids,
                selectedKidID: kids.first?.id,
                isPremium: !arguments.contains("-SeedWatchFree"),
                updatedAt: Date()
            )
        )
        if arguments.contains("-SeedWatchNursing") {
            nursingTimer.start(kidID: wrenID, side: .breastLeft)
        } else {
            // A session persists in UserDefaults across launches; without
            // this a previous capture's timer would hide every other screen.
            nursingTimer.cancel()
        }
    }
}
#endif
