import Foundation
import UserNotifications

/// The morning and evening briefings, at the times chosen on this phone.
enum BriefingNotices: NoticeSource {
    private static let read = "briefing.read"
    private static let listen = "briefing.listen"
    /// How many days are planned at a time. The rest follow when the app is next open.
    static let days = 5

    static var categories: [UNNotificationCategory] {
        let actions = [
            UNNotificationAction(identifier: read, title: String(localized: "Read"), options: [.foreground]),
            UNNotificationAction(identifier: listen, title: String(localized: "Listen"), options: [.foreground]),
        ]
        return [Notice.Category.morning, .evening].map {
            UNNotificationCategory(identifier: $0.rawValue, actions: actions, intentIdentifiers: [])
        }
    }

    static func plan(_ store: NestStore, now: Date) -> [Notice] { plan(store, now: now, defaults: .standard) }

    static func plan(_ store: NestStore, now: Date, defaults: UserDefaults) -> [Notice] {
        Briefing.allCases.filter { $0.isOn(defaults) }.flatMap { part in
            (0..<days).compactMap { ahead -> Notice? in
                guard let at = Notice.moment(part.time(defaults), on: now, after: ahead), at > now else { return nil }
                return Notice(
                    category: part == .morning ? .morning : .evening, about: "",
                    title: part == .morning
                        ? String(localized: "Good morning. One minute for the day?") : String(localized: "Good evening. A look at tomorrow?"),
                    body: body(part, store, at), at: at)
            }
        }
    }

    private static func body(_ part: Briefing, _ store: NestStore, _ at: Date) -> String {
        let events = BriefingLines.events(on: BriefingLines.day(of: part, now: at), in: store)
        return BriefingLines(part: part, board: store.board, me: store.me, partner: store.partner, events: events, now: at).notice
    }

    static func act(_ action: String, _ category: Notice.Category, about: String, in store: NestStore) {
        guard [read, listen, UNNotificationDefaultActionIdentifier].contains(action) else { return }
        let part: Briefing = category == .evening ? .evening : .morning
        BriefingSpeaker.shared.wanted = action == listen ? part : nil
        store.open(.briefing(part))
    }

    /// The day has moved on, so it has nothing new to say.
    static func isOver(_ category: Notice.Category, about: String, at: Date, in store: NestStore) -> Bool {
        Date.now.timeIntervalSince(at) > 10 * 3600
    }
}
