import CloudKit
import UIKit

/// Minimal `UIApplicationDelegate` whose only job is to catch a CloudKit
/// share invite accepted outside the app (Messages, Mail, the system share
/// sheet) and hand it to `FamilyCloud`. `familyCloud` is wired up from
/// `ErdahlFamilyHubApp.init()` once the app's `AppGraph` exists, since this
/// adaptor is constructed by SwiftUI before that.
final class FamilyCloudAppDelegate: NSObject, UIApplicationDelegate {
    /// Set from `ErdahlFamilyHubApp.init()`. Static so the App's init never
    /// has to read the `@UIApplicationDelegateAdaptor` wrapper, which traps
    /// at launch when touched before SwiftUI installs the delegate.
    @MainActor static var sharedFamilyCloud: FamilyCloud?
    @MainActor var familyCloud: FamilyCloud? { Self.sharedFamilyCloud }

    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { @MainActor in
            guard let familyCloud = Self.sharedFamilyCloud else { return }
            await familyCloud.acceptShare(metadata: cloudKitShareMetadata)
        }
    }
}
