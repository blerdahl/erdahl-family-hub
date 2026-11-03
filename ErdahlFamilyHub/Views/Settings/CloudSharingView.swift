import CloudKit
import UIKit

/// Presents `UICloudSharingController` by reaching for the app's real
/// top-most `UIViewController` and calling `present(_:animated:)` on it,
/// rather than hosting it as the content of a SwiftUI `.sheet`.
///
/// `FamilyProfileEditView` is pushed inside a `NavigationStack` that
/// Settings itself presents as a sheet, so a `.sheet` on that view would be
/// a sheet nested inside a sheet, hosting a `UIViewControllerRepresentable`
/// that wraps a controller which expects to manage its own modal
/// presentation. That combination is known to intermittently fail to
/// appear (or appear blank) for `UICloudSharingController` specifically.
/// Presenting it imperatively from the real top-most view controller
/// sidesteps SwiftUI's sheet machinery entirely, so it works regardless of
/// how many sheets/forms the caller is nested in.
enum CloudSharingPresenter {
    /// `UICloudSharingController.delegate` is weak, so the coordinator has
    /// to be kept alive by something else for the life of the presentation.
    @MainActor private static var activeCoordinator: Coordinator?

    @MainActor
    static func present(share: CKShare, container: CKContainer, onFailure: @escaping (Error) -> Void) {
        guard let presenter = topMostViewController() else {
            onFailure(PresentationError.noPresenter)
            return
        }
        let controller = UICloudSharingController(share: share, container: container)
        // Named, read-write invites only: no public link, no read-only guests.
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        let coordinator = Coordinator(onFailure: onFailure)
        activeCoordinator = coordinator
        controller.delegate = coordinator
        presenter.present(controller, animated: true)
    }

    @MainActor
    private static func topMostViewController() -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    enum PresentationError: Error, LocalizedError {
        case noPresenter

        var errorDescription: String? {
            "Couldn't find a screen to present the invite sheet from."
        }
    }

    @MainActor
    private final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        private let onFailure: (Error) -> Void

        init(onFailure: @escaping (Error) -> Void) {
            self.onFailure = onFailure
        }

        func itemTitle(for csc: UICloudSharingController) -> String? {
            "Family"
        }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            onFailure(error)
            CloudSharingPresenter.activeCoordinator = nil
        }

        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
            CloudSharingPresenter.activeCoordinator = nil
        }

        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            CloudSharingPresenter.activeCoordinator = nil
        }
    }
}
