import Foundation
import UserNotifications

/// Asks the other one in on the laundry at the right moment, so its owner doesn’t have to. Nothing comes to the owner,
/// nor about a part the owner keeps or has already done.
enum LaundryNotices: NoticeSource {
    private static let take = "laundry.take"
    private static let later = "laundry.later"
    private static let pass = "laundry.pass"

    static let kinds: [Notice.Category] = [.laundryDay, .laundryReady, .laundryFold]

    static var categories: [UNNotificationCategory] {
        let hang = UNNotificationAction(identifier: take, title: String(localized: "I’ll hang it"), options: [])
        let fold = UNNotificationAction(identifier: take, title: String(localized: "I’ll fold it"), options: [])
        let wait = UNNotificationAction(identifier: later, title: String(localized: "In 30 min"), options: [])
        let no = UNNotificationAction(identifier: pass, title: String(localized: "Can’t now"), options: [])
        func category(_ kind: Notice.Category, _ actions: [UNNotificationAction]) -> UNNotificationCategory {
            UNNotificationCategory(identifier: kind.rawValue, actions: actions, intentIdentifiers: [], options: [])
        }
        return [
            category(.laundryDay, [hang, no]), category(.laundryReady, [hang, wait, no]), category(.laundryFold, [fold, wait, no]),
        ]
    }

    /// What this person wants to be reminded of, chosen on this phone.
    static func key(_ kind: Notice.Category) -> String { "laundry.tell.\(kind.rawValue)" }
    static func standard(_ kind: Notice.Category) -> Bool { kind != .laundryDay }
    private static func wants(_ kind: Notice.Category) -> Bool {
        UserDefaults.standard.object(forKey: key(kind)) as? Bool ?? standard(kind)
    }

    static func plan(_ store: NestStore, now: Date) -> [Notice] {
        store.board.laundry?.notices(for: store.me, kinds.filter { wants($0) }, now: now) ?? []
    }

    static func act(_ action: String, _ category: Notice.Category, about: String, in store: NestStore) {
        guard let laundry = store.board.laundry else { return }
        let part = Laundry.part(of: category)
        switch action {
        case take: store.board.laundry?.take(part, by: store.me)
        case pass: store.board.laundry?.giveBack(part, by: store.me)
        case later:
            if let notice = laundry.notice(category, for: store.me, at: .now.addingTimeInterval(1800)) { Notices.postpone(notice) }
        default: store.open(.laundry)
        }
    }

    static func isOver(_ category: Notice.Category, about: String, at: Date, in store: NestStore) -> Bool {
        store.board.laundry?.isOver(category, at: at, for: store.me) ?? true
    }
}

extension Laundry {
    static func part(of category: Notice.Category) -> Step.Part { category == .laundryFold ? .fold : .hang }

    /// The reminders ahead for this person: the mornings of the laundry days, when the machine is done and when it’s dry.
    func notices(for name: String, _ kinds: [Notice.Category], now: Date = .now) -> [Notice] {
        var found: [Notice] = []
        for kind in kinds {
            switch kind {
            case .laundryDay:
                // One who has taken the hanging needn’t be asked.
                guard taker(of: .hang) == nil else { continue }
                for day in 0..<7 {
                    guard let at = Notice.moment(8 * 60, on: now, after: day), at > now, days.contains(Routine.weekday(of: at)),
                        day > 0 || stage == .none
                    else { continue }
                    if let notice = self.notice(kind, for: name, at: at) { found.append(notice) }
                }
            case .laundryReady:
                if stage == .washing, let ready, let notice = self.notice(kind, for: name, at: ready) { found.append(notice) }
            case .laundryFold:
                if let dry, let notice = self.notice(kind, for: name, at: Self.awake(dry)) { found.append(notice) }
            default: continue
            }
        }
        return found.filter { $0.at > now }
    }

    /// Dry laundry can wait for the morning.
    private static func awake(_ date: Date) -> Date {
        let hour = Calendar.current.component(.hour, from: date)
        guard hour < 8 || hour >= 22 else { return date }
        return Notice.moment(8 * 60, on: date, after: hour >= 22 ? 1 : 0) ?? date
    }

    /// Nil when this person isn’t asked in on it.
    func notice(_ category: Notice.Category, for name: String, at: Date) -> Notice? {
        let part = Self.part(of: category)
        guard isOpen(part, to: name) else { return nil }
        let mine = taker(of: part) == name
        let title: String
        let body: String
        switch category {
        case .laundryDay:
            title = String(localized: "\(owner)’s laundry day")
            body = String(localized: "It will need hanging up later. Could you?")
        case .laundryReady:
            title = String(localized: "The laundry is done")
            body = mine
                ? String(localized: "You took the hanging this time.") : String(localized: "\(owner) would be glad if you hung it up.")
        case .laundryFold:
            title = String(localized: "The laundry is dry")
            body = mine
                ? String(localized: "You took the folding this time.") : String(localized: "\(owner) would be glad if you folded it.")
        default: return nil
        }
        return Notice(category: category, about: "", title: title, body: body, at: at)
    }

    /// The owner got to it first, somebody has taken it, or there is a new round.
    func isOver(_ category: Notice.Category, at: Date, for name: String, now: Date = .now) -> Bool {
        let part = Self.part(of: category)
        guard isOpen(part, to: name) else { return true }
        // Taken: one still to come is worth it, one already shown has done its work.
        if taker(of: part) == name, at <= now { return true }
        switch category {
        case .laundryDay: return stage != .none || !Calendar.current.isDate(at, inSameDayAs: now)
        case .laundryReady: return !isWashed(at: now)
        case .laundryFold: return !isDry(at: now)
        default: return true
        }
    }
}
