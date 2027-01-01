import Foundation
import UserNotifications

/// Reminds whoever’s turn it is of a routine with a time.
enum RoutineNotices: NoticeSource {
    static var categories: [UNNotificationCategory] { [] }
    static func plan(_ store: NestStore, now: Date) -> [Notice] { [] }
    static func act(_ action: String, _ category: Notice.Category, about: String, in store: NestStore) {}
    static func isOver(_ category: Notice.Category, about: String, at: Date, in store: NestStore) -> Bool { false }
}
