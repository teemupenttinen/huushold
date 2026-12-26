import CloudKit
import SwiftUI
import UIKit

/// Shares only the owner's household zone. The private zone has no share.
struct CloudShareView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        func itemTitle(for controller: UICloudSharingController) -> String? { String(localized: "Our household in Huushold") }

        func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: any Error)
        {
            let alert = UIAlertController(
                title: String(localized: "Unable to share household"), message: error.localizedDescription, preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            controller.present(alert, animated: true)
        }
    }
}
