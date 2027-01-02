import Foundation

enum ListKind: String, Codable, CaseIterable {
    case checklist, groceries, packing, schedule, template
}

struct NestList: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var kind: ListKind = .checklist
    var pinned = false
    var personal = false
    var useForSuggestions = true
    var linkedID: UUID? = nil
    var items: [ListItem] = []
    var created = Date()
    var checkedToBottom = true
    /// Headings in order, including ones with no items yet, like "Anna" and "Mikko"
    /// on a packing list. Optional so lists saved before sections still load.
    var sections: [String]? = nil
    /// When it was put away. It's out of the lists then, but kept to look back at and to learn from.
    var archived: Date? = nil

    /// The entries with a tick. Free text and tables have none.
    var checks: [ListItem] { items.filter(\.isCheck) }
    var remaining: Int { checks.filter { !$0.checked }.count }

    /// The headings to show for these items: unsectioned first, then the list's
    /// own sections in order, then any heading only an item carries.
    func headings(for shown: [ListItem]) -> [String] {
        var seen = Set<String>()
        let carried = shown.compactMap { seen.insert($0.section).inserted ? $0.section : nil }
        let named = sections ?? []
        return (carried.contains("") ? [""] : []) + named + carried.filter { !$0.isEmpty && !named.contains($0) }
    }

    /// Every heading the list has, in order, whether or not items are hidden.
    var allHeadings: [String] { headings(for: items).filter { !$0.isEmpty } }
    var kindIcon: String {
        switch kind {
        case .checklist: checks.isEmpty ? "note.text" : "checklist"
        case .groceries: "basket"
        case .packing: "suitcase"
        case .schedule: "calendar"
        case .template: "doc.on.doc"
        }
    }
}

/// One piece of a note: a checklist entry, free text or a table. Each syncs as its own record.
struct ListItem: Identifiable, Codable, Hashable {
    enum Style: String, Codable { case text }
    var id = UUID()
    var title: String
    var section = ""
    var detail = ""
    var checked = false
    var source = ""
    var linkedItemID: UUID? = nil
    /// Nil is a checklist entry. Optional so entries saved before free text still load.
    var style: Style? = nil
    var table: NestTable? = nil
    /// A saved web page.
    var link: WebLink? = nil

    var isCheck: Bool { style == nil && table == nil && link == nil }
    /// How the entry is named where only a short text fits.
    var label: String { table != nil ? String(localized: "Table") : title }

    static func text(_ text: String, section: String = "") -> ListItem {
        ListItem(title: text, section: section, style: .text)
    }
    static func table(_ table: NestTable, section: String = "") -> ListItem {
        ListItem(title: "", section: section, table: table)
    }
    /// An older version of the app shows the title and detail as an ordinary item.
    static func link(_ link: WebLink, section: String = "") -> ListItem {
        ListItem(
            title: link.title, section: section,
            detail: [link.price, link.site].filter { !$0.isEmpty }.joined(separator: " · "), link: link)
    }

    func contains(_ term: String) -> Bool {
        title.localizedCaseInsensitiveContains(term) || section.localizedCaseInsensitiveContains(term)
            || table?.texts.contains { $0.contains { $0.localizedCaseInsensitiveContains(term) } } ?? false
    }
}

struct Memory: Identifiable, Codable, Hashable {
    var id = UUID()
    var text: String
    var source = ""
    var personal = false
    /// A short grouping such as Kids or Car, so the memory can be browsed.
    var topic: String? = nil
    var added: Date? = nil
}

struct NestTask: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var owner: String
    var listID: UUID? = nil
    var personal = false
    /// No longer used or shown. Kept as it was, so existing tasks don't all sync again and older versions can read new ones.
    var area = "Household"
    var notes = ""
    var due: Date? = nil
    var steps: [WorkStep] = []
    var completed: Date? = nil
    var created = Date()
    var thankedBy: String?
    var repeatDays = 0
    /// Steps that completing the task ticked, so reopening can untick only those.
    var autoDone: [UUID]? = nil
    /// The household's conversation about the task. Optional so tasks saved before comments still load.
    var comments: [TaskComment]? = nil
    /// Web pages saved for the task, such as things to choose between.
    var links: [WebLink]? = nil
    /// The finished task this one repeats.
    var previous: UUID? = nil
    /// Who did it, which isn't always the owner. Nil when open, and in tasks finished before this was kept.
    var completedBy: String? = nil
    /// Repeats by the calendar month instead of `repeatDays`, for bills and the like.
    var repeatMonths: Int? = nil
    /// The day of the month it really belongs on, when this month was too short for it.
    var monthDay: Int? = nil
    /// The responsibility it belongs to.
    var duty: UUID? = nil
    /// How much the other one is asked in. Nil is the same as `show`. They always see the task, whichever it is.
    var help: HelpWish? = nil
    /// Since when it has waited for somebody's reply.
    var waiting: Date? = nil
    /// Its owner is on it right now.
    var doing: Bool? = nil
    /// Why it matters now, in the owner's words.
    var why: String? = nil
    /// Whose it was before the other one took it on. The responsibility stays theirs.
    var helping: String? = nil

    /// Comments oldest first. Merging two devices' additions can leave them out of order.
    var thread: [TaskComment] { (comments ?? []).sorted { $0.created < $1.created } }
}

struct TaskComment: Identifiable, Codable, Hashable {
    var id = UUID()
    var author: String
    var text: String
    var created = Date()
}

/// A comment on a calendar event. It's kept in Huushold only: nothing is written to the calendar.
struct EventComment: Identifiable, Codable, Hashable {
    var id: UUID { comment.id }
    /// Which event: see `DayEvent.commentKeys`. Not its title, so a private event's name isn't shared.
    var event: [String]
    var comment: TaskComment
}

struct WorkStep: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var owner: String
    var done = false
    /// Who ticked it. Nil in steps ticked before this was kept.
    var doneBy: String? = nil

    mutating func tick(_ on: Bool, by name: String) {
        done = on
        doneBy = on ? name : nil
    }
}

struct Routine: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var room: String
    var owner: String
    var minutes = 10
    var interval = 7
    var alternating = false
    var lastDone: Date? = nil
    var paused = false
    /// The day its rhythm counts from when it wasn't done then: the day it was added, or later by the days it was paused.
    var started: Date? = nil
    var pausedAt: Date? = nil
    /// Paused with all the others, so it also resumes with them. One paused by itself stays paused.
    var pausedTogether: Bool? = nil
    /// The weekdays it's done on, Monday 0 to Sunday 6, in place of `interval`.
    var days: [Int]? = nil
    /// When whoever's turn it is gets a reminder, in minutes from midnight.
    var remind: Int? = nil
    /// With what and how it's done.
    var guide: Guide? = nil
    /// Something that runs out, such as a dishwasher filter, rather than work.
    var refill: Bool? = nil
    /// When its owner said it weighs on them. It counts for a week.
    var heavy: Date? = nil
    /// Whose turn it was before the other one took it for this time only.
    var helping: String? = nil

    var due: Bool { isDue() }
    /// A weekday one is due from its latest day until it's done. A missed one waits, and isn't counted twice.
    func isDue(at now: Date = .now) -> Bool {
        guard !paused else { return false }
        guard let latest = latestDay(before: now) else { return elapsed >= interval }
        return countsFrom.map { $0 < latest } ?? true
    }
    /// Its weekdays in order, or nil when it goes by the number of days.
    var weekdays: [Int]? { days.flatMap { $0.isEmpty ? nil : Set($0).sorted() } }
    private func latestDay(before now: Date) -> Date? {
        guard let weekdays else { return nil }
        let today = Calendar.current.startOfDay(for: now)
        return (0..<7).lazy.compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
            .first { weekdays.contains(Self.weekday(of: $0)) }
    }
    /// Monday 0 to Sunday 6, whichever day the phone starts its week on.
    static func weekday(of date: Date) -> Int { (Calendar.current.component(.weekday, from: date) + 5) % 7 }
    /// About how many days there are between two times.
    var spacing: Int { weekdays.map { max(1, 7 / $0.count) } ?? max(1, interval) }
    func isHeavy(at now: Date = .now) -> Bool { heavy.map { now.timeIntervalSince($0) < 7 * 24 * 3600 } ?? false }
    var doneToday: Bool { lastDone.map { Calendar.current.isDateInToday($0) } ?? false }
    /// Days into its rhythm. Without a day to count from, it's due.
    var elapsed: Int { countsFrom.map { Self.days(from: $0, to: .now) } ?? interval }
    var freshness: Double { max(0, 1 - Double(elapsed) / Double(spacing)) }

    private var countsFrom: Date? { [lastDone, started].compactMap { $0 }.max() }

    private static func days(from: Date, to: Date) -> Int {
        let calendar = Calendar.current
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0)
    }

    /// Days on a pause don't count, so nothing is suddenly late afterwards.
    mutating func pause(_ on: Bool, together: Bool = false, at now: Date = .now) {
        guard on != paused else { return }
        paused = on
        if on {
            // The day is enough, and it's the same on both phones if both pause at once.
            pausedAt = Calendar.current.startOfDay(for: now)
            pausedTogether = together ? true : nil
        } else {
            if let pausedAt, let from = countsFrom {
                started = Calendar.current.date(byAdding: .day, value: Self.days(from: max(from, pausedAt), to: now), to: from)
            }
            pausedAt = nil
            pausedTogether = nil
        }
    }
}

/// Today's work in one room or across the whole household.
enum RoutineStatus: Equatable {
    case due(count: Int, minutes: Int)
    case doneToday, nothingDue, paused

    init(_ routines: [Routine]) {
        let due = routines.filter(\.due)
        if !due.isEmpty {
            self = .due(count: due.count, minutes: due.totalMinutes)
        } else if routines.contains(where: { !$0.paused && $0.doneToday }) {
            self = .doneToday
        } else if !routines.isEmpty && routines.allSatisfy(\.paused) {
            self = .paused
        } else {
            self = .nothingDue
        }
    }
}

extension Array where Element == Routine {
    var totalMinutes: Int { reduce(0) { $0 + $1.minutes } }

    /// The average freshness from 0 to 1, leaving out paused routines. Nil when there are no others.
    var freshness: Double? {
        let active = filter { !$0.paused }
        return active.isEmpty ? nil : active.reduce(0) { $0 + $1.freshness } / Double(active.count)
    }
}

struct Suggestion: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case tasks, list, add, link, memory, steps, due, routine }
    var id = UUID()
    var kind: Kind
    var title: String
    var lines: [String]
    var target: UUID? = nil
    var source: UUID? = nil
    var appliedIDs: [UUID] = []
    var appliedAt: Date? = nil
    /// Task proposals carry their original values for a guarded Apply and Undo.
    var due: Date? = nil
    var previousDue: Date? = nil
    var stepOwner: String? = nil
    /// Both partners can accept the same proposal before syncing. Use the same step IDs.
    var stepIDs: [UUID]? = nil
    /// A routine's weekdays, Monday 0 to Sunday 6, and its reminder in minutes from midnight.
    var days: [Int]? = nil
    var remind: Int? = nil
}

struct ChatLine: Identifiable, Codable, Hashable {
    var id = UUID()
    var author: String
    var text: String
    var personal = false  // Read legacy records without changing their audience.
    var assistant = false
    var via = ""
    var suggestion: Suggestion? = nil
    var created = Date()
    /// What the AI changed in this reply, with what it takes to undo it.
    var actions: AgentLog? = nil
    /// The list or task the chat is about. Neither means the general chat, as in older messages.
    var listID: UUID? = nil
    var taskID: UUID? = nil
    /// Which general chat, when it isn't the first one.
    var topic: UUID? = nil
    /// The name someone gave the chat, kept on one of its messages so it syncs and disappears with them.
    var chatName: String? = nil
    /// The question this reply answers. Missing in older messages.
    var replyTo: UUID? = nil
    /// Web cards in this reply that someone turned down. They aren't shown or suggested again.
    var hidden: [WebLink]? = nil
}

/// One change to the board: who did what, when, with the record before and
/// after so it can be restored. Entries sync with the household.
struct HistoryEntry: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case added, edited, removed }
    var id = UUID()
    var at: Date
    var author: String
    /// The changed record's key, for example `home-task-…`.
    var record: String
    var kind: Kind
    var summary: String
    /// The record before and after, nil when too large to keep.
    var before: Data?
    var after: Data?
    var personal: Bool
    /// Written when both partners changed the record at once. Never combined with other edits.
    var clash: Bool? = nil
    /// For a clash: the fields both changed, as paths into the record, for example `task._0.title`.
    var fields: [String]? = nil
}

struct Household: Codable, Hashable {
    var first = "Anna"
    var second = "Mikko"
    var useSuggestions = true
    var checkIn: Date?
}

struct Board: Codable, Equatable {
    var household = Household()
    var lists: [NestList] = []
    var tasks: [NestTask] = []
    var memories: [Memory] = []
    var routines: [Routine] = []
    var messages: [ChatLine] = []
    var history: [HistoryEntry] = []
    var eventComments: [EventComment] = []
    var dates: [KeyDate] = []
    var duties: [Duty] = []
    var letters: [Letter] = []
    var affairs: [Affair] = []
    var people: [Person] = []
    var weekNotes: [WeekNote] = []
    var weeks: [WeekRecord] = []
    var laundry: Laundry? = nil
    var setup: HomeSetup? = nil

    func comments(on event: DayEvent) -> [TaskComment] {
        guard !eventComments.isEmpty else { return [] }
        let keys = Set(event.commentKeys)
        return eventComments.filter { !keys.isDisjoint(with: $0.event) }.map(\.comment).sorted { $0.created < $1.created }
    }

    /// The notes in use.
    var openLists: [NestList] { lists.filter { $0.archived == nil } }
    /// Those put away, latest first.
    var archivedLists: [NestList] { lists.filter { $0.archived != nil }.sorted { $0.archived! > $1.archived! } }

    var useSuggestions: Bool {
        get { household.useSuggestions }
        set { household.useSuggestions = newValue }
    }

    static func fresh(_ first: String, _ second: String) -> Self {
        var board = Board(household: Household(first: first, second: second))
        board.lists = [NestList(title: String(localized: "Groceries"), kind: .groceries, pinned: true)]
        return board
    }
}
extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
extension Array where Element: Identifiable {
    subscript(id id: Element.ID) -> Element? {
        get { first { $0.id == id } }
        set {
            if let index = firstIndex(where: { $0.id == id }) {
                if let newValue { self[index] = newValue } else { remove(at: index) }
            } else if let newValue {
                append(newValue)
            }
        }
    }
}
