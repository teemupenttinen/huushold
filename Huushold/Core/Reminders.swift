import Foundation
import Observation
import UIKit
import UserNotifications

/// An alert this iPhone should show for a task.
struct TaskAlert: Equatable {
    static let prefix = "task-due-"
    var task: UUID
    var title: String
    var at: Date

    var id: String { Self.prefix + task.uuidString }

    /// The person's own open tasks with a time ahead, soonest first. iOS keeps at most
    /// 64 waiting alerts per app; later ones are added as the earlier ones pass.
    static func plan(_ tasks: [NestTask], for me: String, now: Date = .now, limit: Int = 60) -> [TaskAlert] {
        tasks.compactMap { task -> TaskAlert? in
            guard !task.personal, task.owner == me, task.completed == nil, let due = task.due else { return nil }
            let at = moment(due)
            return at > now ? TaskAlert(task: task.id, title: task.title, at: at) : nil
        }
        .sorted { ($0.at, $0.id) < ($1.at, $1.id) }
        .prefix(limit).map { $0 }
    }

    /// Midnight means a day without a time. Alert in the morning instead.
    static func moment(_ due: Date) -> Date {
        let calendar = Calendar.current
        guard due == calendar.startOfDay(for: due) else { return due }
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: due) ?? due
    }

    static func task(in identifier: String) -> UUID? {
        identifier.hasPrefix(prefix) ? UUID(uuidString: String(identifier.dropFirst(prefix.count))) : nil
    }
}

/// Alerts on this iPhone when the person's own tasks are due. Each phone schedules its
/// own from its copy of the board, so no server is involved and an alert works offline.
@MainActor @Observable
final class Reminders {
    static let shared = Reminders()

    private(set) var status = UNAuthorizationStatus.notDetermined
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }
    var allowed: Bool { [.authorized, .provisional, .ephemeral].contains(status) }

    private static let key = "reminders.enabled"
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var asking = false

    private init() {
        enabled = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
    }

    /// Match the waiting alerts to the board. Updates run one after another, and one
    /// overtaken by a newer change is skipped.
    func update(_ store: NestStore) {
        guard !store.ephemeral else { return }
        generation += 1
        let turn = generation
        let before = running
        running = Task {
            await before?.value
            guard turn == generation else { return }
            await apply(store)
        }
    }

    /// Wait until the alerts match the board, for work that iOS may suspend right after.
    func settle() async { await running?.value }

    private func apply(_ store: NestStore) async {
        let center = UNUserNotificationCenter.current()
        status = await center.notificationSettings().authorizationStatus
        let tasks = store.started ? store.board.tasks : []
        let plan = enabled ? TaskAlert.plan(tasks, for: store.me) : []
        // Ask only once there is something to remind about, and only on screen.
        if !plan.isEmpty, status == .notDetermined, !asking, UIApplication.shared.applicationState == .active {
            asking = true
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            asking = false
            status = await center.notificationSettings().authorizationStatus
        }

        let wanted = Dictionary(uniqueKeysWithValues: plan.map { ($0.id, Self.request($0)) })
        var waiting = Set<String>()
        var stale = [String]()
        for old in await center.pendingNotificationRequests() where old.identifier.hasPrefix(TaskAlert.prefix) {
            if let new = wanted[old.identifier], new.content.title == old.content.title, new.trigger == old.trigger {
                waiting.insert(old.identifier)
            } else {
                stale.append(old.identifier)
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        if allowed {
            for (id, request) in wanted where !waiting.contains(id) { try? await center.add(request) }
        }

        // An alert already shown goes away once its task is done, moved or deleted.
        let current = Set(tasks.filter { $0.completed == nil && ($0.due ?? .distantFuture) <= .now }.map(\.id))
        let shown = await center.deliveredNotifications().map(\.request.identifier)
        center.removeDeliveredNotifications(
            withIdentifiers: shown.filter { id in TaskAlert.task(in: id).map { !current.contains($0) } ?? false })
    }

    private static func request(_ alert: TaskAlert) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = String(localized: "Due now")
        content.sound = .default
        // With the time zone set, travelling doesn't move the moment.
        var parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: alert.at)
        parts.calendar = Calendar(identifier: .gregorian)
        parts.timeZone = .current
        return UNNotificationRequest(
            identifier: alert.id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }
}
