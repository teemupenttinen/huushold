import Foundation
import UserNotifications

/// An alert this iPhone should show for something other than a task: a routine, the laundry or a briefing.
/// Like `TaskAlert`, it's planned from this phone's own copy of the board.
struct Notice: Codable, Equatable {
    static let prefix = "notice-"
    /// What its buttons are. Each belongs to one source.
    enum Category: String, Codable, CaseIterable { case routine, refill, laundryDay, laundryReady, laundryFold, morning, evening }

    var category: Category
    /// What it's about, such as a routine's id. Empty when there is only one such thing.
    var about: String
    var title: String
    var body: String
    var at: Date

    /// The moment is part of it, so the next round is a new alert.
    var id: String { "\(Self.prefix)\(category.rawValue)|\(about)|\(Int(at.timeIntervalSince1970))" }

    static func read(_ id: String) -> (category: Category, about: String, at: Date)? {
        let parts = id.dropFirst(prefix.count).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard id.hasPrefix(prefix), parts.count == 3, let category = Category(rawValue: parts[0]), let at = TimeInterval(parts[2])
        else { return nil }
        return (category, parts[1], Date(timeIntervalSince1970: at))
    }

    /// A time of day on this day or days after it. `minutes` counts from midnight.
    static func moment(_ minutes: Int, on day: Date, after days: Int = 0) -> Date? {
        let calendar = Calendar.current
        guard let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: day)) else { return nil }
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
    }
}

/// Where the alerts come from. Each source says what to plan, what its buttons do and when an alert shown is over.
@MainActor
protocol NoticeSource {
    static var categories: [UNNotificationCategory] { get }
    static func plan(_ store: NestStore, now: Date) -> [Notice]
    /// `action` is one of its own buttons, or `UNNotificationDefaultActionIdentifier` for a tap on the alert.
    static func act(_ action: String, _ category: Notice.Category, about: String, in store: NestStore)
    /// Done or taken meanwhile, so the alert can go from the lock screen.
    static func isOver(_ category: Notice.Category, about: String, at: Date, in store: NestStore) -> Bool
}

@MainActor
enum Notices {
    static func source(of category: Notice.Category) -> any NoticeSource.Type {
        switch category {
        case .routine, .refill: RoutineNotices.self
        case .laundryDay, .laundryReady, .laundryFold: LaundryNotices.self
        case .morning, .evening: BriefingNotices.self
        }
    }
    static var categories: Set<UNNotificationCategory> {
        Set(RoutineNotices.categories + LaundryNotices.categories + BriefingNotices.categories)
    }

    static func plan(_ store: NestStore, now: Date = .now) -> [Notice] {
        let sources: [any NoticeSource.Type] = [RoutineNotices.self, LaundryNotices.self, BriefingNotices.self]
        let planned = sources.flatMap { $0.plan(store, now: now) }
        return (planned + later.filter { !source(of: $0.category).isOver($0.category, about: $0.about, at: $0.at, in: store) })
            .filter { $0.at > now }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    static func isOver(_ id: String, in store: NestStore) -> Bool {
        guard let (category, about, at) = Notice.read(id) else { return true }
        return source(of: category).isOver(category, about: about, at: at, in: store)
    }

    static func act(_ action: String, on id: String, in store: NestStore) {
        guard store.started, let (category, about, _) = Notice.read(id) else { return }
        guard action != UNNotificationDismissActionIdentifier else { return }
        source(of: category).act(action, category, about: about, in: store)
        Reminders.shared.update(store)
    }

    // MARK: Put off on this phone

    private static let key = "notices.later"
    private static var later: [Notice] {
        get {
            let saved = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Notice].self, from: $0) } ?? []
            return saved.filter { $0.at > .now }
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// Comes again at this time, unless what it's about is done before that.
    static func postpone(_ notice: Notice) {
        later = later.filter { $0.category != notice.category || $0.about != notice.about } + [notice]
    }
}
