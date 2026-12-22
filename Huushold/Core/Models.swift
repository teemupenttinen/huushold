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

    var remaining: Int { items.filter { !$0.checked }.count }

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
        case .checklist: "checklist"
        case .groceries: "basket"
        case .packing: "suitcase"
        case .schedule: "calendar"
        case .template: "doc.on.doc"
        }
    }
}

struct ListItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var section = ""
    var detail = ""
    var checked = false
    var source = ""
    var linkedItemID: UUID? = nil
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

    /// Comments oldest first. Merging two devices' additions can leave them out of order.
    var thread: [TaskComment] { (comments ?? []).sorted { $0.created < $1.created } }
}

struct TaskComment: Identifiable, Codable, Hashable {
    var id = UUID()
    var author: String
    var text: String
    var created = Date()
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
