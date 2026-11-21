import Foundation

/// Build-time switches too small to warrant their own settings screen.
enum FeatureFlags {
    /// Off because the App ID `com.erdahl.familyhub` does not yet have the
    /// Push Notifications capability enabled in the Apple Developer portal
    /// — only IN_APP_PURCHASE, WEATHER_KIT, WEATHERKIT, ICLOUD, and
    /// APP_GROUPS are enabled today. While `false`, none of the CloudKit
    /// push registration/subscription code in `FamilyCloudAppDelegate` or
    /// `FamilyCloud.ensureCloudKitSubscriptions()` runs — `RootTabView`'s
    /// foreground polling (see its `scenePhase` handling and
    /// `FamilyCloudPushReadiness.shouldPollForeground`) is the only way a
    /// partner's edit shows up without backgrounding the app.
    ///
    /// To turn push on for real, in this order:
    /// 1. In the Apple Developer portal, enable the "Push Notifications"
    ///    capability on the App ID `com.erdahl.familyhub` (and the
    ///    `BrightDoorWidgets` extension's App ID, if it ever needs its own).
    /// 2. Only after step 1 — adding this earlier breaks signing — add the
    ///    `aps-environment` key to `ErdahlFamilyHub.entitlements`:
    ///    `development` for Debug, `production` for Release. CI (see
    ///    `codemagic.yaml`) signs with manual `IOS_APP_STORE` provisioning
    ///    profiles, which carry the `production` value, so the Release
    ///    configuration's entitlement must say `production` to match.
    /// 3. Only then flip this flag to `true`.
    /// 4. Add `remote-notification` to `UIBackgroundModes` in Info.plist
    ///    (safe to do independently of the steps above — it doesn't require
    ///    the entitlement, just declares that the app can handle a
    ///    background remote notification if one arrives). It's already
    ///    there today, ahead of the rest of this checklist.
    static let cloudKitPushEnabled = false
}
