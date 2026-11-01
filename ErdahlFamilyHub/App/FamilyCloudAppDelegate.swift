import CloudKit
import UIKit

/// Minimal `UIApplicationDelegate` whose only job is to catch a CloudKit
/// share invite accepted outside the app (Messages, Mail, the system share
/// sheet) and hand it to `FamilyCloud`. `familyCloud` is wired up from
/// `ErdahlFamilyHubApp.init()` once the app's `AppGraph` exists, since this
/// adaptor is constructed by SwiftUI before that.
final class FamilyCloudAppDelegate: NSObject, UIApplicationDelegate {
    var familyCloud: FamilyCloud?

    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        guard let familyCloud else { return }
        Task { await familyCloud.acceptShare(metadata: cloudKitShareMetadata) }
    }
}
