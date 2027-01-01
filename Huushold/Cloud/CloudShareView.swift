import CloudKit
import SwiftUI
import UIKit

/// Shares the owner's household zone.
struct CloudShareView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    /// Somebody was invited, or the sharing changed.
    var saved: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(saved: saved) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        private let saved: () -> Void
        init(saved: @escaping () -> Void) { self.saved = saved }

        func cloudSharingControllerDidSaveShare(_ controller: UICloudSharingController) { saved() }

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

extension CKShare.Metadata {
    /// Somebody besides the owner has joined already, so this is probably a third phone: the home's display rather than
    /// a second partner. An account that opens its own invitation again isn't a new one.
    var partnerJoined: Bool {
        participantStatus == .pending && share.participants.contains { $0.role != .owner && $0.acceptanceStatus == .accepted }
    }
}
