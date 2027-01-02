import Foundation
import UserNotifications

/// Reminds whoever’s turn it is of a routine with a time.
enum RoutineNotices: NoticeSource {
    /// The buttons under the alert. They work from the lock screen without opening the app.
    enum Action: String {
        case done = "routine.done"
        case hour = "routine.hour"
        case tomorrow = "routine.tomorrow"
        case left = "routine.left"
        case groceries = "routine.groceries"

        var title: String {
            switch self {
            case .done: String(localized: "It’s done")
            case .hour: String(localized: "In an hour")
            case .tomorrow: String(localized: "Tomorrow")
            case .left: String(localized: "Still some left")
            case .groceries: String(localized: "Add to groceries")
            }
        }
        var button: UNNotificationAction { UNNotificationAction(identifier: rawValue, title: title, options: []) }
    }

    static var categories: [UNNotificationCategory] {
        func category(_ kind: Notice.Category, _ actions: [Action]) -> UNNotificationCategory {
            UNNotificationCategory(identifier: kind.rawValue, actions: actions.map(\.button), intentIdentifiers: [], options: [])
        }
        return [category(.routine, [.done, .hour, .tomorrow]), category(.refill, [.done, .left, .groceries])]
    }

    static func plan(_ store: NestStore, now: Date) -> [Notice] {
        store.board.routines.filter { concerns($0, store) }.flatMap { routine in
            routine.reminders(at: now).map { notice(of: routine, at: $0) }
        }
    }

    static func act(_ action: String, _ category: Notice.Category, about: String, in store: NestStore) {
        guard let id = UUID(uuidString: about), let routine = store.board.routines[id: id] else { return }
        if action == UNNotificationDefaultActionIdentifier {
            store.open(AgentLog.Link(kind: .routine, id: id))
            return
        }
        // Done already, for example by the other one: counting it twice would also skip a turn.
        guard routine.isDue(), let choice = Action(rawValue: action) else { return }
        switch choice {
        case .done: store.finishRoutine(routine)
        case .hour: Notices.postpone(notice(of: routine, at: .now.addingTimeInterval(3600)))
        // The next day's is planned already, as for any that isn't done.
        case .tomorrow: return
        case .left: store.board.routines[id: id]?.wait()
        case .groceries: store.board.addToGroceries(routine.thing)
        }
        SpokenSync.send(store)
    }

    static func isOver(_ category: Notice.Category, about: String, at: Date, in store: NestStore) -> Bool {
        guard let id = UUID(uuidString: about), let routine = store.board.routines[id: id], concerns(routine, store), routine.isDue()
        else { return true }
        // Today's has come, so yesterday's goes.
        guard let remind = routine.remind, let today = Notice.moment(remind, on: .now), today <= .now else { return false }
        return at < today
    }

    /// Only whoever's turn it is gets one. What already waits on the groceries needs no reminding until it's bought.
    private static func concerns(_ routine: Routine, _ store: NestStore) -> Bool {
        guard routine.owner == store.me, routine.remind != nil, !routine.paused else { return false }
        return routine.refill != true || !store.board.isOnGroceries(routine.thing)
    }

    private static func notice(of routine: Routine, at: Date) -> Notice {
        let refill = routine.refill == true
        return Notice(
            category: refill ? .refill : .routine, about: routine.id.uuidString, title: routine.title,
            body: refill ? lastChanged(routine, at: at) : work(routine), at: at)
    }

    private static func work(_ routine: Routine) -> String {
        let steps = routine.guide?.steps ?? []
        if steps.isEmpty { return "\(routine.room) · \(String(localized: "\(routine.minutes) min"))" }
        let quick = routine.minutes > 5 && steps.contains(where: \.quick) && !steps.allSatisfy(\.quick)
        return quick
            ? String(localized: "\(routine.minutes) min, or only 5. Everything you need is listed.")
            : String(localized: "\(routine.minutes) min. Everything you need is listed.")
    }

    private static func lastChanged(_ routine: Routine, at: Date) -> String {
        guard let last = routine.lastDone else { return String(localized: "Is there still some left?") }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: at)).day ?? 0
        switch days {
        case ..<2: return String(localized: "Is there still some left?")
        case 7..<14: return String(localized: "The last one was changed a week ago.")
        case 14...: return String(localized: "The last one was changed \(days / 7) weeks ago.")
        default: return String(localized: "The last one was changed \(days) days ago.")
        }
    }
}
