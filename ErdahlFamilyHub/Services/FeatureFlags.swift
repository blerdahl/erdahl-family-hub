import Foundation

/// Build-time switches too small to warrant their own settings screen.
enum FeatureFlags {
    /// On: the App ID `com.erdahl.familyhub` has the Push Notifications
    /// capability, the main app entitlements carry `aps-environment`
    /// (`development` in Debug, `production` in Release — see
    /// `ErdahlFamilyHub.entitlements` and `ErdahlFamilyHub-Release.entitlements`),
    /// and `UIBackgroundModes` already includes `remote-notification`.
    /// `FamilyCloudAppDelegate` registers for silent CloudKit pushes, and
    /// `FamilyCloud.ensureCloudKitSubscriptions()` creates the database
    /// subscription. `RootTabView` still polls in the foreground until
    /// `FamilyCloudPushReadiness.shouldPollForeground` says registration
    /// and the subscription are confirmed.
    ///
    /// The widget and watch App IDs do not need Push; the app reloads
    /// widget timelines when a silent push arrives. CI signs Release with
    /// manual `IOS_APP_STORE` profiles (see `.github/workflows/testflight.yml`),
    /// which carry the `production` `aps-environment` value.
    static let cloudKitPushEnabled = true
}
