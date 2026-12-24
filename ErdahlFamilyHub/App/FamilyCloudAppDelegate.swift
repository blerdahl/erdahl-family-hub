import CloudKit
import UIKit
import WidgetKit

/// Minimal `UIApplicationDelegate` whose main job is to catch a CloudKit
/// share invite accepted outside the app (Messages, Mail, the system share
/// sheet) and hand it to `FamilyCloud`. `familyCloud` is wired up from
/// `ErdahlFamilyHubApp.init()` once the app's `AppGraph` exists, since this
/// adaptor is constructed by SwiftUI before that.
///
/// Also owns the `FeatureFlags.cloudKitPushEnabled`-gated remote-notification
/// registration and silent-push handling — see that flag's doc comment for
/// what turning it on for real requires. While it's `false` (today), none of
/// `didFinishLaunchingWithOptions`, `didRegisterForRemoteNotificationsWithDeviceToken`,
/// or `didReceiveRemoteNotification` do anything beyond their guard clause.
final class FamilyCloudAppDelegate: NSObject, UIApplicationDelegate {
    /// Set from `ErdahlFamilyHubApp.init()`. Static so the App's init never
    /// has to read the `@UIApplicationDelegateAdaptor` wrapper, which traps
    /// at launch when touched before SwiftUI installs the delegate.
    @MainActor static var sharedFamilyCloud: FamilyCloud?
    /// Also set from `ErdahlFamilyHubApp.init()`, so a share accepted here
    /// can hand the shared `FamilyProfile` straight to the store that
    /// decides onboarding — see `FamilyProfileStore.handleShareAccepted`.
    @MainActor static var sharedFamilyProfile: FamilyProfileStore?
    @MainActor static var sharedSettings: HubSettings?
    /// Set alongside the others, so a silent push landing in
    /// `didReceiveRemoteNotification` can refresh the same stores a
    /// foreground catch-up does — see `RootTabView`'s `scenePhase` handling.
    @MainActor static var sharedJackNativeLog: JackNativeLogStore?
    /// Also set alongside the others, so the same silent push refreshes
    /// milestone photos too — see `RootTabView`'s `.active` case, which
    /// fetches both on its own foreground catch-up.
    @MainActor static var sharedMilestonePhotos: MilestonePhotoStore?
    /// The running app's reminder store. Siri and Shortcuts add through this
    /// when it exists, so their writes land in the same in-memory store the
    /// screens read, instead of a second store whose disk write the app's
    /// own store could later overwrite from its older in-memory copy.
    @MainActor static var sharedReminders: ReminderStore?
    @MainActor var familyCloud: FamilyCloud? { Self.sharedFamilyCloud }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if FeatureFlags.cloudKitPushEnabled {
            application.registerForRemoteNotifications()
        }
        return true
    }

    /// BrightDoor is scene-based (SwiftUI), and for a scene-based iOS app
    /// CloudKit never calls the app delegate's
    /// `application(_:userDidAcceptCloudKitShareWith:)` — it hands the
    /// invite to the window scene's delegate instead (Apple: "Accepting
    /// Share Invitations in a SwiftUI App"). Every scene gets
    /// `FamilyCloudSceneDelegate`, which forwards here.
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = FamilyCloudSceneDelegate.self
        return configuration
    }

    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Self.handleAcceptedShare(cloudKitShareMetadata)
    }

    /// Accepts a partner's invite from whichever entry point delivered it
    /// (warm scene, cold launch, or the non-scene app delegate path). On a
    /// cold launch from the invite the stores may not be wired yet, so it
    /// waits briefly for `ErdahlFamilyHubApp.init()` to set them.
    @MainActor static func handleAcceptedShare(_ cloudKitShareMetadata: CKShare.Metadata) {
        Task { @MainActor in
            var attempts = 0
            while sharedFamilyCloud == nil || sharedFamilyProfile == nil || sharedSettings == nil, attempts < 100 {
                attempts += 1
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard let familyCloud = Self.sharedFamilyCloud,
                  let familyProfile = Self.sharedFamilyProfile,
                  let settings = Self.sharedSettings else { return }
            await familyCloud.acceptShare(metadata: cloudKitShareMetadata)
            // Accepting makes this device a participant, which switches
            // `ensureCloudKitSubscriptions()` from the owner's private
            // subscription to the shared-database one — no-ops while
            // `FeatureFlags.cloudKitPushEnabled` is off, same as everywhere
            // else it's called.
            await familyCloud.ensureCloudKitSubscriptions()
            // Invitees skip setup: the owner's shared family wins over
            // onboarding (or a local onboarding-only profile) the instant
            // the invite is accepted, never the other way around.
            await familyProfile.handleShareAccepted(settings: settings)
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        guard FeatureFlags.cloudKitPushEnabled else { return }
        Task { @MainActor in
            guard let familyCloud = Self.sharedFamilyCloud else { return }
            familyCloud.noteRemoteNotificationRegistrationSucceeded()
            await familyCloud.ensureCloudKitSubscriptions()
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        guard FeatureFlags.cloudKitPushEnabled else { return }
        Task { @MainActor in
            Self.sharedFamilyCloud?.noteRemoteNotificationRegistrationFailed()
            Self.sharedFamilyCloud?.report(error)
        }
    }

    /// A silent CloudKit push landing while the app is backgrounded (or,
    /// per iOS, sometimes foregrounded): re-pulls the family zone (through
    /// `jackNativeLog`, which also covers `familySync`) and milestone
    /// photos, then reloads every widget — the same work `RootTabView`'s
    /// foreground catch-up and 60-second polling fallback already do, just
    /// happening immediately instead of waiting for either of those.
    /// Either store being `nil` still lets the other refresh; the
    /// completion handler is always called exactly once.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard FeatureFlags.cloudKitPushEnabled else {
            completionHandler(.noData)
            return
        }
        guard CKNotification(fromRemoteNotificationDictionary: userInfo) != nil else {
            completionHandler(.noData)
            return
        }
        Task { @MainActor in
            var didRefreshAnything = false
            if let jackNativeLog = Self.sharedJackNativeLog {
                await jackNativeLog.fetchAll()
                jackNativeLog.refreshWidgetSnapshots()
                didRefreshAnything = true
            }
            if let milestonePhotos = Self.sharedMilestonePhotos {
                await milestonePhotos.fetchAll()
                didRefreshAnything = true
            }
            if didRefreshAnything {
                WidgetCenter.shared.reloadAllTimelines()
            }
            completionHandler(didRefreshAnything ? .newData : .noData)
        }
    }
}

/// The window scene delegate CloudKit actually delivers share invites to
/// in a scene-based app — see `FamilyCloudAppDelegate.application(_:configurationForConnecting:options:)`.
/// SwiftUI still builds and owns the window; this only adds the two share
/// entry points.
final class FamilyCloudSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// App already running: the user tapped the invite in Messages or Mail.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { @MainActor in FamilyCloudAppDelegate.handleAcceptedShare(cloudKitShareMetadata) }
    }

    /// App launched by tapping the invite: the metadata rides in on the
    /// first scene's connection options instead.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let metadata = connectionOptions.cloudKitShareMetadata else { return }
        Task { @MainActor in FamilyCloudAppDelegate.handleAcceptedShare(metadata) }
    }
}
