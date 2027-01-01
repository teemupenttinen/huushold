import Foundation
import Observation
import UserNotifications

/// Keeps this iPhone's waiting notifications in step with the children and their clothes.
@MainActor @Observable
final class Reminders: NSObject {
    /// The child whose notification was tapped.
    var opened: UUID?
    private(set) var denied = false
    @ObservationIgnored private var running: Task<Void, Never>?

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    /// Updates run one after another, and one overtaken by a newer change is skipped.
    func update(_ wardrobe: Wardrobe) {
        let before = running
        before?.cancel()
        running = Task {
            await before?.value
            guard !Task.isCancelled else { return }
            await apply(Reminder.plan(wardrobe))
        }
    }

    private func apply(_ plan: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        // Ask only once there is something to remind about.
        if status == .notDetermined, !plan.isEmpty {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        denied = status == .denied

        let waiting = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Reminder.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: waiting)
        for reminder in plan {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            try? await center.add(UNNotificationRequest(
                identifier: reminder.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}

extension Reminders: @preconcurrency UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completion([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completion: @escaping () -> Void
    ) {
        opened = Reminder.child(in: response.notification.request.identifier)
        completion()
    }
}
