import Foundation

/// Build-time switches too small to warrant their own settings screen.
enum FeatureFlags {
    /// Off until the developer turns on the Push Notifications capability for
    /// `com.erdahl.familyhub`. While `false`, none of the CloudKit push
    /// registration/subscription code in `FamilyCloudAppDelegate` or
    /// `FamilyCloud.ensureCloudKitSubscriptions()` runs — `RootTabView`'s
    /// foreground polling (see its `scenePhase` handling) is the only way
    /// a partner's edit shows up without backgrounding the app.
    ///
    /// To turn push on for real, in this order:
    /// 1. In the Apple Developer portal, enable the "Push Notifications"
    ///    capability on the App ID `com.erdahl.familyhub` (and the
    ///    `BrightDoorWidgets` extension's App ID, if it ever needs its own).
    /// 2. Add the `aps-environment` key to `ErdahlFamilyHub.entitlements`
    ///    (`development` for debug/TestFlight builds via Xcode's automatic
    ///    signing, `production` once archived) — only after step 1, or
    ///    signing breaks.
    /// 3. Flip this flag to `true`.
    /// 4. Add `remote-notification` to `UIBackgroundModes` in Info.plist
    ///    (safe to do independently of the steps above — it doesn't require
    ///    the entitlement, just declares that the app can handle a
    ///    background remote notification if one arrives).
    static let cloudKitPushEnabled = false
}
