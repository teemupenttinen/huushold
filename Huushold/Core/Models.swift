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
    var label: String { table != nil ? "Table" : title }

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
}

struct Area: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var icon: String = "square.grid.2x2"
    var owner: String
    var offeredTo: String? = nil

    static let icons = [
        "house", "car", "wrench", "gift", "graduationcap", "person.2",
        "suitcase", "basket", "heart", "pawprint", "leaf", "square.grid.2x2",
    ]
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
    var due: Bool { !paused && elapsed >= interval }
    var elapsed: Int {
        guard let lastDone else { return interval }
        let cal = Calendar.current
        return max(
            0, cal.dateComponents([.day], from: cal.startOfDay(for: lastDone), to: cal.startOfDay(for: Date())).day ?? 0
        )
    }
    var freshness: Double { max(0, 1 - Double(elapsed) / Double(max(1, interval))) }
}

struct Suggestion: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case tasks, list, add, link, memory }
    var id = UUID()
    var kind: Kind
    var title: String
    var lines: [String]
    var target: UUID? = nil
    var source: UUID? = nil
    var appliedIDs: [UUID] = []
    var appliedAt: Date? = nil
}

struct ChatLine: Identifiable, Codable, Hashable {
    var id = UUID()
    var author: String
    var text: String
    var personal: Bool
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
/// after so it can be restored. Entries sync like other records: household
/// changes to the shared zone, private changes to the member's own zone.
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
    var areas: [Area] = []
    var messages: [ChatLine] = []
    var history: [HistoryEntry] = []
    var eventComments: [EventComment] = []
    var dates: [KeyDate] = []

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
        board.areas = [
            Area(title: "Household", icon: "house", owner: first),
            Area(title: "Trips", icon: "suitcase", owner: second),
        ]
        board.lists = [NestList(title: "Groceries", kind: .groceries, pinned: true)]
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
