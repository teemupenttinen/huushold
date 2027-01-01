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
    /// Those without a time that a morning summary names (`told`) need no alert of their own.
    static func plan(_ tasks: [NestTask], for me: String, told: Set<UUID> = [], now: Date = .now, limit: Int = 60) -> [TaskAlert] {
        tasks.compactMap { task -> TaskAlert? in
            guard !task.personal, task.owner == me, task.completed == nil, let due = task.due else { return nil }
            if told.contains(task.id), due == Calendar.current.startOfDay(for: due) { return nil }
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

/// What the person has ahead of them on one day, said at 9:05 that morning.
struct MorningSummary: Equatable {
    static let prefix = "morning-"
    static let hour = 9
    static let minute = 5
    /// Made this many days ahead, since iOS shows them without opening the app.
    static let days = 14

    /// "2027-01-14"
    var day: String
    var title: String
    var body: String
    var at: Date
    /// Nothing today and nothing to prepare. It makes no sound.
    var quiet: Bool
    /// The tasks due that day that it names. Those behind "and 2 more" aren't among them.
    var told: Set<UUID>

    var id: String { Self.prefix + day }

    /// The coming mornings, each as the board and the chosen calendars know it now.
    @MainActor static func plan(_ store: NestStore, events: [DayEvent], now: Date = .now, days: Int = MorningSummary.days) -> [MorningSummary] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let all = Horizon.all(store, events: events, now: now)
        // Those a task already takes care of, or that someone said need nothing, aren't mentioned again.
        let open = all.filter { !$0.mine && !$0.skipped && !Horizon.isCovered($0, among: all, in: store) }
        return (0..<days).compactMap { offset -> MorningSummary? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                let at = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day), at > now
            else { return nil }
            return MorningSummary(
                store, on: day, at: at, events: events, dates: all.filter { !$0.mine },
                ahead: open.filter { store.ahead.isOpen($0.key, day) })
        }
    }

    /// `ahead` has the dates that still need something done.
    @MainActor private init(_ store: NestStore, on day: Date, at: Date, events: [DayEvent], dates: [Coming], ahead: [Coming]) {
        let calendar = Calendar.current
        let next = calendar.date(byAdding: .day, value: 1, to: day)!
        let week = calendar.date(byAdding: .day, value: 7, to: day)!
        func named(_ title: String, _ date: Date) -> String { "\(title) (\(date.formatted(.dateTime.weekday(.abbreviated))))" }

        let tasks = store.board.tasks.filter { !$0.personal && $0.completed == nil && $0.due != nil && $0.concerns(store.me) }
            .sorted { $0.due! < $1.due! }
        let now = tasks.filter { $0.due! < next }
        let todo = now.map { $0.due! < day ? String(localized: "\($0.title) (late)") : $0.title }
            + store.board.routines.filter { $0.owner == store.me && $0.due(on: day) }.map(\.title)

        let planned = events.filter { $0.allDay ? $0.start < next && $0.end > day : $0.start < next && $0.end > at }
            .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
            .map { $0.allDay || $0.start < day ? $0.title : "\($0.start.formatted(.dateTime.hour().minute())) \($0.title)" }
        // The saved dates and memories of the day. Those from the calendar are there already.
        let special = dates.filter { calendar.isDate($0.date, inSameDayAs: day) && !Self.isEvent($0) }.map(\.title)

        // What a date takes, once the time for it is this week. Then own tasks, then trips and other whole days.
        let wanted = ahead.filter { $0.date >= next && $0.isTime(day) }.map { AheadSuggestion($0, store: store, now: day) }
            .filter { $0.by < week }.map { named($0.task, $0.by) }
        let soon = tasks.filter { $0.due! >= next && $0.due! < week }.map { named($0.title, $0.due!) }
        let known = Set(dates.compactMap { item -> String? in if case .event(let id) = item.source { id } else { nil } })
        let away = events.filter { $0.allDay && $0.start >= next && $0.start < week && !known.contains($0.id) }
            .sorted { $0.start < $1.start }.map { named($0.title, $0.start) }
        let prepare = wanted + soon + away

        var lines: [String] = []
        if !todo.isEmpty { lines.append(Self.list(todo, 3)) }
        if !(special + planned).isEmpty { lines.append(Self.list(special + planned, 3)) }
        if !prepare.isEmpty { lines.append(String(localized: "To prepare: \(Self.list(prepare, lines.isEmpty ? 3 : 2))")) }

        self.day = Day.text(day)
        self.at = at
        quiet = lines.isEmpty
        told = Set(now.prefix(Self.shown(todo.count, 3)).filter { $0.due! >= day }.map(\.id))
        title = todo.isEmpty ? String(localized: "Nothing due today") : String(localized: "\(todo.count) to do today")
        body = quiet ? String(localized: "Nothing to prepare for the week ahead either.") : lines.joined(separator: "\n")
    }

    private static func isEvent(_ item: Coming) -> Bool { if case .event = item.source { true } else { false } }

    /// The first few, and how many more.
    private static func list(_ items: [String], _ limit: Int) -> String {
        let shown = Self.shown(items.count, limit)
        let text = items.prefix(shown).joined(separator: ", ")
        return shown == items.count ? text : String(localized: "\(text) and \(items.count - shown) more")
    }

    /// A single one more takes as much room as saying so.
    private static func shown(_ count: Int, _ limit: Int) -> Int { count > limit + 1 ? limit : count }
}

/// Alerts on this iPhone when the person's own tasks are due, and a summary every morning. Each phone schedules its
/// own from its copy of the board, so no server is involved and an alert works offline.
@MainActor @Observable
final class Reminders {
    static let shared = Reminders()

    private(set) var status = UNAuthorizationStatus.notDetermined
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }
    /// The summary at 9:05.
    var morning: Bool {
        didSet { UserDefaults.standard.set(morning, forKey: Self.morningKey) }
    }
    var allowed: Bool { [.authorized, .provisional, .ephemeral].contains(status) }

    private static let key = "reminders.enabled"
    private static let morningKey = "reminders.morning"
    /// iOS keeps 64 waiting alerts per app. A few are left for other things.
    private static let limit = 60
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var asking = false

    private init() {
        enabled = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
        morning = UserDefaults.standard.object(forKey: Self.morningKey) as? Bool ?? true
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
            // While someone is typing, one update after the last letter is enough.
            if UIApplication.shared.applicationState == .active { try? await Task.sleep(for: .milliseconds(400)) }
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
        let mornings = morning && store.started ? MorningSummary.plan(store, events: Horizon.events(store)) : []
        let plan = enabled ? TaskAlert.plan(
            tasks, for: store.me, told: mornings.reduce(into: []) { $0.formUnion($1.told) }, limit: Self.limit - mornings.count) : []
        // Ask only once there is something to remind about, and only on screen.
        if !plan.isEmpty || mornings.contains(where: { !$0.quiet }), status == .notDetermined, !asking, UIApplication.shared.applicationState == .active {
            asking = true
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            asking = false
            status = await center.notificationSettings().authorizationStatus
        }

        let requests = plan.map { Self.request($0) } + mornings.map { Self.request($0) }
        let wanted = Dictionary(uniqueKeysWithValues: requests.map { ($0.identifier, $0) })
        var waiting = Set<String>()
        var stale = [String]()
        for old in await center.pendingNotificationRequests()
        where old.identifier.hasPrefix(TaskAlert.prefix) || old.identifier.hasPrefix(MorningSummary.prefix) {
            if let new = wanted[old.identifier], new.content.title == old.content.title, new.content.body == old.content.body, new.trigger == old.trigger {
                waiting.insert(old.identifier)
            } else {
                stale.append(old.identifier)
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        if allowed {
            for (id, request) in wanted where !waiting.contains(id) { try? await center.add(request) }
        }

        // An alert already shown goes away once its task is done, moved or deleted, and a summary once its day is over.
        let current = Set(tasks.filter { $0.completed == nil && ($0.due ?? .distantFuture) <= .now }.map(\.id))
        let shown = await center.deliveredNotifications().map(\.request.identifier)
        center.removeDeliveredNotifications(
            withIdentifiers: shown.filter { id in
                TaskAlert.task(in: id).map { !current.contains($0) }
                    ?? (id.hasPrefix(MorningSummary.prefix) && id != MorningSummary.prefix + Day.text(.now))
            })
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

    private static func request(_ summary: MorningSummary) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = summary.title
        content.body = summary.body
        content.sound = summary.quiet ? nil : .default
        // Without a time zone, it's 9:05 wherever the person is.
        var parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: summary.at)
        parts.calendar = Calendar(identifier: .gregorian)
        return UNNotificationRequest(
            identifier: summary.id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }
}
