import Foundation
import UserNotifications

/// Asks the other one in on the laundry at the right moment.
enum LaundryNotices: NoticeSource {
    static var categories: [UNNotificationCategory] { [] }
    static func plan(_ store: NestStore, now: Date) -> [Notice] { [] }
    static func act(_ action: String, _ category: Notice.Category, about: String, in store: NestStore) {}
    static func isOver(_ category: Notice.Category, about: String, at: Date, in store: NestStore) -> Bool { false }
}
