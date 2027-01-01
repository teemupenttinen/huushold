import Foundation
import UserNotifications

/// The morning and evening briefings, at the times chosen on this phone.
enum BriefingNotices: NoticeSource {
    static var categories: [UNNotificationCategory] { [] }
    static func plan(_ store: NestStore, now: Date) -> [Notice] { [] }
    static func act(_ action: String, _ category: Notice.Category, about: String, in store: NestStore) {}
    static func isOver(_ category: Notice.Category, about: String, at: Date, in store: NestStore) -> Bool { false }
}
