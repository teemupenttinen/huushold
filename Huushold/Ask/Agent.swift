import Foundation

/// What one AI reply changed: readable lines for the chat, and each touched
/// record before and after so the whole reply can be undone.
struct AgentLog: Codable, Hashable {
    struct Change: Codable, Hashable {
        enum Kind: String, Codable { case task, list, memory, routine, area }
        var kind: Kind
        var id: UUID
        var index: Int
        var before: Data?
        var after: Data?
    }
    /// What each line is about, so the chat can open it. Same order as `lines`.
    struct Link: Codable, Hashable {
        var kind: Change.Kind
        var id: UUID
    }
    var lines: [String]
    var changes: [Change]
    var undone: Bool? = nil
    var links: [Link?]? = nil

    func link(at index: Int) -> Link? {
        guard let links, links.indices.contains(index) else { return nil }
        return links[index]
    }

    /// Put one record back unless someone changed it again since.
    static func revert(_ change: Change, in board: inout Board) -> Bool {
        switch change.kind {
        case .task: revert(change, in: &board.tasks)
        case .list: revert(change, in: &board.lists)
        case .memory: revert(change, in: &board.memories)
        case .routine: revert(change, in: &board.routines)
        case .area: revert(change, in: &board.areas)
        }
    }

    private static func revert<T: Codable & Identifiable>(_ change: Change, in array: inout [T]) -> Bool
    where T.ID == UUID {
        guard encode(array[id: change.id]) == change.after else { return false }
        if let data = change.before {
            guard let old = try? JSONDecoder().decode(T.self, from: data) else { return false }
            if array[id: change.id] != nil {
                array[id: change.id] = old
            } else {
                array.insert(old, at: min(max(change.index, 0), array.count))
            }
        } else {
            array[id: change.id] = nil
        }
        return true
    }

    static func encode<T: Encodable>(_ value: T?) -> Data? {
        guard let value else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(value)
    }
}

/// One AI turn that works on the board through tools. Records get short
/// references (t1, l2, l2.3, m1) instead of UUIDs. Only what this chat may see
/// is listed or changeable: a household chat never sees private items.
@MainActor
final class AgentRun {
    private let store: NestStore
    let personal: Bool
    private(set) var lines: [String] = []
    private var links: [AgentLog.Link?] = []
    /// The first record a tool call touches: what its line in the chat opens.
    private var subject: AgentLog.Link?
    private var tasks: [String: UUID] = [:]
    private var lists: [String: UUID] = [:]
    private var items: [String: (list: UUID, item: UUID)] = [:]
    private var steps: [String: (task: UUID, step: UUID)] = [:]
    private var memories: [String: UUID] = [:]
    private var routines: [String: UUID] = [:]
    private var areas: [String: UUID] = [:]
    private var touched: [String: AgentLog.Change] = [:]
    private var order: [String] = []
    private var counter = 0

    init(store: NestStore, personal: Bool) {
        self.store = store
        self.personal = personal
    }

    private var board: Board {
        get { store.board }
        set { store.board = newValue }
    }

    private var me: String { store.me }
    private var partner: String { store.partner }
    private func visible(_ isPrivate: Bool) -> Bool { !isPrivate || personal }

    // MARK: Context

    func context(question: String, attachedList: UUID?, attachedTask: UUID?) -> String {
        var out: [String] = []
        let now = Date()
        out.append("Now: \(Self.stamp(now)) (\(now.formatted(.dateTime.weekday(.wide)))).")
        out.append("You act for \(me). Partner: \(partner).")
        out.append(personal ? "This is \(me)’s private chat. New items are private." : "This is the shared household chat. Both partners see it.")
        if let id = attachedTask, let ref = tasks.first(where: { $0.value == id })?.key ?? ref(task: id) {
            out.append("The user opened this chat from task \(ref).")
        }
        if let id = attachedList, let ref = lists.first(where: { $0.value == id })?.key ?? ref(list: id) {
            out.append("The user opened this chat from list \(ref).")
        }

        out.append("\nOpen tasks:")
        let open = board.tasks.filter { visible($0.personal) && $0.completed == nil }
        if open.isEmpty { out.append("(none)") }
        for task in open.prefix(150) { out.append(describe(task)) }
        let weekAgo = now.addingTimeInterval(-14 * 86_400)
        let recent = board.tasks.filter { visible($0.personal) && ($0.completed ?? .distantPast) > weekAgo }
        if !recent.isEmpty {
            out.append("\nRecently completed:")
            for task in recent.prefix(30) { out.append(describe(task)) }
        }

        out.append("\nLists:")
        let shown = board.lists.filter { visible($0.personal) }
        if shown.isEmpty { out.append("(none)") }
        var budget = 1500
        for list in shown {
            let ref = ref(list: list.id)!
            out.append(
                "\(ref) “\(list.title)” \(list.kind.rawValue)\(list.personal ? " private" : "")\(list.pinned ? " pinned" : ""), \(list.remaining) open of \(list.items.count)"
            )
            if let named = list.sections, !named.isEmpty {
                out.append("  sections in order: \(named.joined(separator: ", "))")
            }
            for item in list.items {
                guard budget > 0 else { break }
                budget -= 1
                let itemRef = self.ref(item: item.id, in: list.id)
                var line = "  \(itemRef) [\(item.checked ? "x" : " ")] \(item.title)"
                if !item.section.isEmpty { line += " · section: \(item.section)" }
                if !item.detail.isEmpty { line += " · detail: \(item.detail)" }
                out.append(line)
            }
        }

        out.append("\nAreas (a task's area must be one of these, or Household):")
        if board.areas.isEmpty { out.append("(none)") }
        for area in board.areas {
            let open = board.tasks.filter { !$0.personal && $0.area == area.title && $0.completed == nil }.count
            var line = "\(ref(area: area.id)) “\(area.title)” owner \(area.owner) · icon \(area.icon) · \(open) open tasks"
            if let offered = area.offeredTo { line += " · offered to \(offered), waiting for an answer" }
            out.append(line)
        }

        out.append("\nCleaning routines:")
        if board.routines.isEmpty { out.append("(none)") }
        for routine in board.routines {
            var line =
                "\(ref(routine: routine.id)) “\(routine.title)” room \(routine.room) · every \(routine.interval) days · \(routine.minutes) min · next turn \(routine.owner)"
            if routine.alternating { line += " · alternates" }
            line += routine.lastDone.map { " · last done \(Self.stamp($0))" } ?? " · never done"
            if routine.paused { line += " · paused" } else if routine.due { line += " · due now" }
            out.append(line)
        }

        if let calendar = CalendarFeed.shared.notes(members: [me, partner], sample: store.demo) {
            out.append("\n" + calendar)
        }

        let remembered = board.memories.filter { visible($0.personal) }
        if !remembered.isEmpty {
            out.append("\nHousehold memory:")
            for memory in remembered.prefix(200) {
                let topic = memory.topic.map { "[\($0)] " } ?? ""
                out.append("\(ref(memory: memory.id)) \(topic)\(memory.text)\(memory.personal ? " (private)" : "")")
            }
        }

        let chat = board.messages.filter { $0.personal == personal }.suffix(8)
        if !chat.isEmpty {
            out.append("\nEarlier in this chat:")
            for line in chat { out.append("\(line.author): \(line.text.prefix(400))") }
        }
        return String(out.joined(separator: "\n").prefix(60_000))
    }

    private func describe(_ task: NestTask) -> String {
        let ref = ref(task: task.id)!
        var line = "\(ref) “\(task.title)” owner \(task.owner)"
        if let due = task.due { line += " · due \(Self.stamp(due))" }
        if let done = task.completed { line += " · done \(Self.stamp(done))" }
        if task.area != "Household" { line += " · area \(task.area)" }
        if task.repeatDays > 0 { line += " · repeats every \(task.repeatDays) days" }
        if task.personal { line += " · private" }
        if !task.notes.isEmpty { line += " · notes: \(task.notes.prefix(300))" }
        for (key, step) in register(steps: task) {
            line += "\n  \(key) [\(step.done ? "x" : " ")] \(step.title) (\(step.owner))"
        }
        for comment in task.thread.suffix(5) {
            line += "\n  comment by \(comment.author) \(Self.stamp(comment.created)): \(comment.text.prefix(300))"
        }
        return line
    }

    /// Gives the task's steps refs like t3.1 in their current order.
    @discardableResult private func register(steps task: NestTask) -> [(String, WorkStep)] {
        guard let base = tasks.first(where: { $0.value == task.id })?.key else { return [] }
        for key in steps.keys where key.hasPrefix(base + ".") { steps[key] = nil }
        return task.steps.enumerated().map { index, step in
            let key = "\(base).\(index + 1)"
            steps[key] = (task.id, step.id)
            return (key, step)
        }
    }

    private func stepList(_ task: NestTask) -> String {
        let refs = register(steps: task)
        return refs.isEmpty ? "" : " Steps: " + refs.map { "\($0.0) \($0.1.title)" }.joined(separator: "; ") + "."
    }

    // MARK: References

    @discardableResult private func ref(task id: UUID) -> String? {
        guard let task = board.tasks[id: id], visible(task.personal) else { return nil }
        if let key = tasks.first(where: { $0.value == id })?.key { return key }
        counter += 1
        tasks["t\(counter)"] = id
        return "t\(counter)"
    }

    @discardableResult private func ref(list id: UUID) -> String? {
        guard let list = board.lists[id: id], visible(list.personal) else { return nil }
        if let key = lists.first(where: { $0.value == id })?.key { return key }
        counter += 1
        lists["l\(counter)"] = id
        return "l\(counter)"
    }

    private func ref(item id: UUID, in list: UUID) -> String {
        if let key = items.first(where: { $0.value.item == id })?.key { return key }
        let listRef = ref(list: list) ?? "l?"
        let count = items.keys.filter { $0.hasPrefix(listRef + ".") }.count
        let key = "\(listRef).\(count + 1)"
        items[key] = (list, id)
        return key
    }

    private func ref(routine id: UUID) -> String {
        if let key = routines.first(where: { $0.value == id })?.key { return key }
        counter += 1
        routines["r\(counter)"] = id
        return "r\(counter)"
    }

    private func ref(area id: UUID) -> String {
        if let key = areas.first(where: { $0.value == id })?.key { return key }
        counter += 1
        areas["a\(counter)"] = id
        return "a\(counter)"
    }

    private func ref(memory id: UUID) -> String {
        if let key = memories.first(where: { $0.value == id })?.key { return key }
        counter += 1
        memories["m\(counter)"] = id
        return "m\(counter)"
    }

    /// What a ref from the notes points at, for links in a briefing. Items and steps link to their list or task.
    func link(for ref: String) -> AgentLog.Link? {
        let key = ref.trimmed
        if let id = tasks[key] { return AgentLog.Link(kind: .task, id: id) }
        if let id = lists[key] { return AgentLog.Link(kind: .list, id: id) }
        if let id = routines[key] { return AgentLog.Link(kind: .routine, id: id) }
        if let id = areas[key] { return AgentLog.Link(kind: .area, id: id) }
        if let id = memories[key] { return AgentLog.Link(kind: .memory, id: id) }
        if let item = items[key] { return AgentLog.Link(kind: .list, id: item.list) }
        if let step = steps[key] { return AgentLog.Link(kind: .task, id: step.task) }
        return nil
    }

    // MARK: Undo record

    private func touch(task id: UUID) { touch(.task, id, board.tasks) }
    private func touch(list id: UUID) { touch(.list, id, board.lists) }
    private func touch(memory id: UUID) { touch(.memory, id, board.memories) }
    private func touch(routine id: UUID) { touch(.routine, id, board.routines) }
    private func touch(area id: UUID) { touch(.area, id, board.areas) }

    private func touch<T: Codable & Identifiable>(_ kind: AgentLog.Change.Kind, _ id: UUID, _ array: [T])
    where T.ID == UUID {
        if subject == nil { subject = AgentLog.Link(kind: kind, id: id) }
        let key = "\(kind.rawValue):\(id)"
        guard touched[key] == nil else { return }
        let index = array.firstIndex { $0.id == id } ?? 0
        touched[key] = AgentLog.Change(kind: kind, id: id, index: index, before: AgentLog.encode(array[id: id]))
        order.append(key)
    }

    /// The log for this reply, or nil when nothing changed.
    func log() -> AgentLog? {
        var changes: [AgentLog.Change] = []
        for key in order {
            guard var change = touched[key] else { continue }
            switch change.kind {
            case .task: change.after = AgentLog.encode(board.tasks[id: change.id])
            case .list: change.after = AgentLog.encode(board.lists[id: change.id])
            case .memory: change.after = AgentLog.encode(board.memories[id: change.id])
            case .routine: change.after = AgentLog.encode(board.routines[id: change.id])
            case .area: change.after = AgentLog.encode(board.areas[id: change.id])
            }
            if change.after != change.before { changes.append(change) }
        }
        guard !changes.isEmpty else { return nil }
        return AgentLog(lines: lines, changes: changes, links: links)
    }

    // MARK: Tools

    static let tools: [[String: Any]] = {
        func tool(_ name: String, _ about: String, _ properties: [String: Any], _ required: [String]) -> [String: Any] {
            [
                "type": "function", "name": name, "description": about,
                "parameters": [
                    "type": "object", "properties": properties, "required": required, "additionalProperties": false,
                ],
            ]
        }
        let text: [String: Any] = ["type": "string"]
        let texts: [String: Any] = ["type": "array", "items": text]
        let flag: [String: Any] = ["type": "boolean"]
        let date: [String: Any] = [
            "type": "string",
            "description": "Local date YYYY-MM-DD, or YYYY-MM-DD HH:MM. Empty string removes the date.",
        ]
        let owner: [String: Any] = ["type": "string", "description": "One of the two household members, by name."]
        let newItem: [String: Any] = [
            "type": "object",
            "properties": ["title": text, "section": text, "detail": text],
            "required": ["title"], "additionalProperties": false,
        ]
        return [
            tool(
                "create_task", "Create a task. Owner defaults to the person you act for.",
                [
                    "title": text, "owner": owner, "due": date, "notes": text, "area": text, "steps": texts,
                    "repeat_days": ["type": "integer", "description": "0 for no repeat."],
                ], ["title"]),
            tool(
                "update_task", "Change fields of a task. Only the fields given change.",
                [
                    "task": text, "title": text, "owner": owner, "due": date, "notes": text, "area": text,
                    "repeat_days": ["type": "integer"],
                ], ["task"]),
            tool("complete_task", "Mark a task done, or reopen it with done false.", ["task": text, "done": flag], ["task", "done"]),
            tool("delete_task", "Delete a task.", ["task": text], ["task"]),
            tool(
                "edit_steps", "Add, tick, untick or remove steps of a task. Step refs look like t3.2.",
                [
                    "task": text, "add": texts, "add_owner": owner, "tick": texts, "untick": texts, "remove": texts,
                ], ["task"]),
            tool(
                "create_list", "Create a list with items.",
                [
                    "title": text,
                    "kind": ["type": "string", "enum": ListKind.allCases.map(\.rawValue)],
                    "items": ["type": "array", "items": newItem], "pinned": flag,
                ], ["title"]),
            tool("update_list", "Rename, pin or unpin a list.", ["list": text, "title": text, "pinned": flag], ["list"]),
            tool("delete_list", "Delete a list and its items.", ["list": text], ["list"]),
            tool("add_items", "Add items to an existing list.", ["list": text, "items": ["type": "array", "items": newItem]], ["list", "items"]),
            tool(
                "update_items", "Check, uncheck or edit list items. Item refs look like l2.5.",
                [
                    "changes": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "item": text, "title": text, "checked": flag, "section": text, "detail": text,
                            ],
                            "required": ["item"], "additionalProperties": false,
                        ] as [String: Any],
                    ]
                ], ["changes"]),
            tool("remove_items", "Remove items from lists.", ["items": texts], ["items"]),
            tool(
                "create_routine", "Create a recurring cleaning routine.",
                [
                    "title": text, "room": text, "owner": owner,
                    "interval_days": ["type": "integer", "description": "1 to 365."],
                    "minutes": ["type": "integer", "description": "5 to 240."], "alternating": flag,
                ], ["title", "room"]),
            tool(
                "update_routine", "Change a routine. Owner is whose turn is next. Only the fields given change.",
                [
                    "routine": text, "title": text, "room": text, "owner": owner,
                    "interval_days": ["type": "integer"], "minutes": ["type": "integer"], "alternating": flag,
                    "paused": flag,
                ], ["routine"]),
            tool("finish_routine", "Mark a routine done today. Alternating routines pass the turn on.", ["routine": text], ["routine"]),
            tool("delete_routine", "Delete a routine.", ["routine": text], ["routine"]),
            tool(
                "create_area", "Create an area of responsibility owned by the person you act for.",
                ["title": text, "icon": ["type": "string", "enum": Area.icons]], ["title"]),
            tool(
                "update_area", "Rename an area or change its icon. Only its owner can. Its tasks follow a rename.",
                ["area": text, "title": text, "icon": ["type": "string", "enum": Area.icons]], ["area"]),
            tool(
                "offer_area", "Offer one of your areas to your partner, or withdraw the offer. They must accept it.",
                ["area": text, "offer": flag], ["area", "offer"]),
            tool(
                "answer_area_offer", "Accept or decline an area your partner offered you. Accepting moves its open tasks to you.",
                ["area": text, "accept": flag], ["area", "accept"]),
            tool("delete_area", "Delete one of your areas. It must have no tasks; move them first.", ["area": text], ["area"]),
            tool(
                "remember", "Save a fact to the household memory under a short topic.", ["text": text, "topic": text],
                ["text"]),
            tool(
                "update_memory", "Correct or extend a memory, or change its topic.",
                ["memory": text, "text": text, "topic": text], ["memory"]),
            tool("forget", "Remove a memory.", ["memory": text], ["memory"]),
        ]
    }()

    /// Runs one tool call and returns the result for the model.
    func perform(_ name: String, arguments: String) -> String {
        guard let args = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any] else {
            return "Error: the arguments weren’t valid JSON."
        }
        // History shows these changes as made by the AI for this person.
        store.actor = "Huushold AI for \(me)"
        subject = nil
        defer { store.actor = nil }
        do {
            return try run(name, Args(args))
        } catch let error as AgentError {
            return "Error: \(error.text)"
        } catch {
            return "Error: \(error.localizedDescription)"
        }
    }

    private struct AgentError: Error { let text: String }

    private struct Args {
        let values: [String: Any]
        init(_ values: [String: Any]) { self.values = values }
        func text(_ key: String) -> String? { (values[key] as? String)?.trimmed }
        func texts(_ key: String) -> [String] { (values[key] as? [Any] ?? []).compactMap { ($0 as? String)?.trimmed } }
        func flag(_ key: String) -> Bool? { values[key] as? Bool }
        func int(_ key: String) -> Int? { (values[key] as? NSNumber)?.intValue }
        func objects(_ key: String) -> [Args] { (values[key] as? [Any] ?? []).compactMap { ($0 as? [String: Any]).map(Args.init) } }
        func required(_ key: String) throws -> String {
            guard let value = text(key), !value.isEmpty else { throw AgentError(text: "\(key) is required.") }
            return value
        }
    }

    private func findTask(_ args: Args) throws -> NestTask {
        let key = try args.required("task")
        guard let id = tasks[key], let task = board.tasks[id: id] else {
            throw AgentError(text: "No task \(key). It may have been deleted.")
        }
        return task
    }

    private func findList(_ key: String) throws -> NestList {
        guard let id = lists[key], let list = board.lists[id: id] else {
            throw AgentError(text: "No list \(key). It may have been deleted.")
        }
        return list
    }

    private func findRoutine(_ args: Args) throws -> Routine {
        let key = try args.required("routine")
        guard let id = routines[key], let routine = board.routines[id: id] else {
            throw AgentError(text: "No routine \(key). It may have been deleted.")
        }
        return routine
    }

    private func findArea(_ args: Args) throws -> Area {
        let key = try args.required("area")
        guard let id = areas[key], let area = board.areas[id: id] else {
            throw AgentError(text: "No area \(key). It may have been deleted.")
        }
        return area
    }

    private func ownArea(_ args: Args) throws -> Area {
        let area = try findArea(args)
        guard area.owner == me else {
            throw AgentError(text: "Only \(area.owner) can change “\(area.title)”. Suggest it to them instead.")
        }
        return area
    }

    /// A task's area must exist, so the AI can't scatter new area names.
    private func areaName(_ text: String?) throws -> String? {
        guard let text, !text.isEmpty else { return nil }
        if text.lowercased() == "household" { return "Household" }
        guard let area = board.areas.first(where: { $0.title.lowercased() == text.lowercased() }) else {
            throw AgentError(text: "There is no area “\(text)”. Use an existing area, or create it first.")
        }
        return area.title
    }

    /// Reuses an existing topic's spelling, so "kids" files with "Kids".
    private func topicName(_ text: String?) -> String? {
        guard let text = text?.trimmed, !text.isEmpty else { return nil }
        let known = board.memories.compactMap(\.topic)
        return known.first { $0.lowercased() == text.lowercased() } ?? text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func clamp(_ value: Int?, _ range: ClosedRange<Int>) -> Int? {
        value.map { min(max($0, range.lowerBound), range.upperBound) }
    }

    private func person(_ name: String?) throws -> String? {
        guard let name, !name.isEmpty else { return nil }
        for member in [me, partner] where member.lowercased() == name.lowercased() { return member }
        if ["me", "i", "myself"].contains(name.lowercased()) { return me }
        throw AgentError(text: "\(name) isn’t in this household. Use \(me) or \(partner).")
    }

    private func date(_ text: String?) throws -> Date?? {
        guard let text else { return nil }
        if text.isEmpty { return .some(nil) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                return format == "yyyy-MM-dd" ? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: date) : date
            }
        }
        throw AgentError(text: "Use YYYY-MM-DD for dates.")
    }

    private func say(_ line: String) {
        lines.append(line)
        links.append(subject)
    }

    private func run(_ name: String, _ args: Args) throws -> String {
        switch name {
        case "create_task":
            let title = try args.required("title")
            var task = NestTask(title: title, owner: try person(args.text("owner")) ?? me, personal: personal)
            if let due = try date(args.text("due")) { task.due = due }
            task.notes = args.text("notes") ?? ""
            if let area = try areaName(args.text("area")) { task.area = area }
            task.repeatDays = max(0, args.int("repeat_days") ?? 0)
            task.steps = args.texts("steps").filter { !$0.isEmpty }.map { WorkStep(title: $0, owner: task.owner) }
            touch(task: task.id)
            board.tasks.insert(task, at: 0)
            let ref = ref(task: task.id)!
            say("Added task “\(title)”" + (task.owner == me ? "" : " for \(task.owner)") + (task.due.map { ", due \(Self.day($0))" } ?? ""))
            return "Created \(ref)." + stepList(task)

        case "update_task":
            var task = try findTask(args)
            var changed: [String] = []
            if let title = args.text("title"), !title.isEmpty, title != task.title {
                task.title = title
                changed.append("renamed")
            }
            if let owner = try person(args.text("owner")), owner != task.owner {
                task.owner = owner
                changed.append("gave it to \(owner)")
            }
            if let due = try date(args.text("due")), due != task.due {
                task.due = due
                changed.append(due.map { "due \(Self.day($0))" } ?? "removed the date")
            }
            if let notes = args.text("notes"), notes != task.notes {
                task.notes = notes
                changed.append("notes")
            }
            if let area = try areaName(args.text("area")), area != task.area {
                task.area = area
                changed.append("area \(area)")
            }
            if let days = args.int("repeat_days"), max(0, days) != task.repeatDays {
                task.repeatDays = max(0, days)
                changed.append(days > 0 ? "repeats every \(days) days" : "no repeat")
            }
            guard !changed.isEmpty else { return "Nothing to change." }
            touch(task: task.id)
            board.tasks[id: task.id] = task
            say("Changed “\(task.title)”: \(changed.joined(separator: ", "))")
            return "Updated."

        case "complete_task":
            let task = try findTask(args)
            let done = args.flag("done") ?? true
            guard (task.completed != nil) != done else { return done ? "Already done." : "Already open." }
            touch(task: task.id)
            if done {
                var current = task
                current.completed = .now
                current.autoDone = current.steps.filter { !$0.done }.map(\.id)
                for index in current.steps.indices { current.steps[index].done = true }
                board.tasks[id: task.id] = current
                say("Completed “\(task.title)”")
            } else {
                store.reopen(task.id)
                say("Reopened “\(task.title)”")
            }
            return "Done."

        case "delete_task":
            let task = try findTask(args)
            touch(task: task.id)
            board.tasks[id: task.id] = nil
            say("Deleted task “\(task.title)”")
            return "Deleted."

        case "edit_steps":
            var task = try findTask(args)
            let owner = try person(args.text("add_owner")) ?? task.owner
            func step(_ key: String) throws -> Int {
                guard let found = steps[key], found.task == task.id,
                    let index = task.steps.firstIndex(where: { $0.id == found.step })
                else { throw AgentError(text: "No step \(key) in this task.") }
                return index
            }
            var notes: [String] = []
            for key in args.texts("tick") { task.steps[try step(key)].done = true }
            for key in args.texts("untick") { task.steps[try step(key)].done = false }
            let removing = try args.texts("remove").map { try step($0) }
            for index in removing.sorted(by: >) { task.steps.remove(at: index) }
            let added = args.texts("add").filter { !$0.isEmpty }
            task.steps += added.map { WorkStep(title: $0, owner: owner) }
            if !added.isEmpty { notes.append("added \(added.count) step\(added.count == 1 ? "" : "s")") }
            if !args.texts("tick").isEmpty { notes.append("ticked \(args.texts("tick").count)") }
            if !args.texts("untick").isEmpty { notes.append("unticked \(args.texts("untick").count)") }
            if !removing.isEmpty { notes.append("removed \(removing.count)") }
            guard !notes.isEmpty else { return "Nothing to change." }
            touch(task: task.id)
            board.tasks[id: task.id] = task
            say("Steps of “\(task.title)”: \(notes.joined(separator: ", "))")
            return "Updated." + stepList(task)

        case "create_list":
            let title = try args.required("title")
            let kind = args.text("kind").flatMap(ListKind.init(rawValue:))
                ?? (title.lowercased().contains("pack") ? .packing : .checklist)
            let entries = args.objects("items").compactMap(Self.item)
            guard entries.count <= 300 else { throw AgentError(text: "At most 300 items.") }
            let list = NestList(
                title: title, kind: kind, pinned: args.flag("pinned") ?? false, personal: personal,
                useForSuggestions: !personal, items: entries)
            touch(list: list.id)
            board.lists.insert(list, at: 0)
            let ref = ref(list: list.id)!
            say("Created list “\(title)” with \(entries.count) item\(entries.count == 1 ? "" : "s")")
            return "Created \(ref)."

        case "update_list":
            var list = try findList(try args.required("list"))
            let old = list.title
            if let title = args.text("title"), !title.isEmpty { list.title = title }
            if let pinned = args.flag("pinned") { list.pinned = pinned }
            guard list != board.lists[id: list.id] else { return "Nothing to change." }
            touch(list: list.id)
            board.lists[id: list.id] = list
            say(old == list.title ? "\(list.pinned ? "Pinned" : "Unpinned") “\(list.title)”" : "Renamed “\(old)” to “\(list.title)”")
            return "Updated."

        case "delete_list":
            let list = try findList(try args.required("list"))
            touch(list: list.id)
            board.lists[id: list.id] = nil
            say("Deleted list “\(list.title)”")
            return "Deleted."

        case "add_items":
            var list = try findList(try args.required("list"))
            let entries = args.objects("items").compactMap(Self.item)
            guard !entries.isEmpty else { throw AgentError(text: "Give at least one item.") }
            guard list.items.count + entries.count <= 500 else { throw AgentError(text: "The list would be too long.") }
            touch(list: list.id)
            list.items += entries
            board.lists[id: list.id] = list
            let refs = entries.map { ref(item: $0.id, in: list.id) }
            say("Added \(Self.names(entries.map(\.title))) to “\(list.title)”")
            return "Added \(refs.joined(separator: ", "))."

        case "update_items":
            var summary: [String] = []
            for change in args.objects("changes") {
                let key = try change.required("item")
                guard let found = items[key], var list = board.lists[id: found.list],
                    var item = list.items[id: found.item]
                else { throw AgentError(text: "No item \(key). It may have been removed.") }
                let before = item
                if let title = change.text("title"), !title.isEmpty { item.title = title }
                if let checked = change.flag("checked") { item.checked = checked }
                if let section = change.text("section") { item.section = section }
                if let detail = change.text("detail") { item.detail = detail }
                guard item != before else { continue }
                touch(list: list.id)
                list.items[id: item.id] = item
                board.lists[id: list.id] = list
                if item.checked != before.checked {
                    summary.append("\(item.checked ? "checked" : "unchecked") \(item.title) in “\(list.title)”")
                } else {
                    summary.append("edited \(item.title) in “\(list.title)”")
                }
            }
            guard !summary.isEmpty else { return "Nothing to change." }
            say(Self.compact(summary).capitalizedFirst)
            return "Updated \(summary.count)."

        case "remove_items":
            var removed: [String: [String]] = [:]
            for key in args.texts("items") {
                guard let found = items[key], var list = board.lists[id: found.list],
                    let item = list.items[id: found.item]
                else { throw AgentError(text: "No item \(key). It may have been removed already.") }
                touch(list: list.id)
                list.items[id: item.id] = nil
                board.lists[id: list.id] = list
                removed[list.title, default: []].append(item.title)
            }
            guard !removed.isEmpty else { return "Nothing to remove." }
            for (title, names) in removed.sorted(by: { $0.key < $1.key }) {
                say("Removed \(Self.names(names)) from “\(title)”")
            }
            return "Removed."

        case "create_routine":
            let title = try args.required("title")
            var routine = Routine(title: title, room: try args.required("room"), owner: try person(args.text("owner")) ?? me)
            routine.interval = Self.clamp(args.int("interval_days"), 1...365) ?? 7
            routine.minutes = Self.clamp(args.int("minutes"), 5...240) ?? 10
            routine.alternating = args.flag("alternating") ?? false
            touch(routine: routine.id)
            board.routines.append(routine)
            say("Added routine “\(title)” every \(routine.interval) day\(routine.interval == 1 ? "" : "s")")
            return "Created \(ref(routine: routine.id))."

        case "update_routine":
            var routine = try findRoutine(args)
            let before = routine
            if let title = args.text("title"), !title.isEmpty { routine.title = title }
            if let room = args.text("room"), !room.isEmpty { routine.room = room }
            if let owner = try person(args.text("owner")) { routine.owner = owner }
            if let days = Self.clamp(args.int("interval_days"), 1...365) { routine.interval = days }
            if let minutes = Self.clamp(args.int("minutes"), 5...240) { routine.minutes = minutes }
            if let alternating = args.flag("alternating") { routine.alternating = alternating }
            if let paused = args.flag("paused") { routine.paused = paused }
            guard routine != before else { return "Nothing to change." }
            var changed: [String] = []
            if routine.title != before.title { changed.append("renamed") }
            if routine.room != before.room { changed.append("room \(routine.room)") }
            if routine.owner != before.owner { changed.append("\(routine.owner)’s turn next") }
            if routine.interval != before.interval { changed.append("every \(routine.interval) days") }
            if routine.minutes != before.minutes { changed.append("\(routine.minutes) min") }
            if routine.alternating != before.alternating { changed.append(routine.alternating ? "alternates" : "no alternating") }
            if routine.paused != before.paused { changed.append(routine.paused ? "paused" : "resumed") }
            touch(routine: routine.id)
            board.routines[id: routine.id] = routine
            say("Changed routine “\(routine.title)”: \(changed.joined(separator: ", "))")
            return "Updated."

        case "finish_routine":
            let routine = try findRoutine(args)
            touch(routine: routine.id)
            store.finishRoutine(routine)
            let next = board.routines[id: routine.id]?.owner ?? routine.owner
            say("Marked “\(routine.title)” done" + (routine.alternating ? ", \(next)’s turn next" : ""))
            return "Done."

        case "delete_routine":
            let routine = try findRoutine(args)
            touch(routine: routine.id)
            board.routines[id: routine.id] = nil
            say("Deleted routine “\(routine.title)”")
            return "Deleted."

        case "create_area":
            let title = try args.required("title")
            guard !board.areas.contains(where: { $0.title.lowercased() == title.lowercased() }),
                title.lowercased() != "household"
            else { throw AgentError(text: "An area called “\(title)” already exists.") }
            let icon = args.text("icon").flatMap { Area.icons.contains($0) ? $0 : nil } ?? "square.grid.2x2"
            let area = Area(title: title, icon: icon, owner: me)
            touch(area: area.id)
            board.areas.append(area)
            say("Added area “\(title)”")
            return "Created \(ref(area: area.id))."

        case "update_area":
            var area = try ownArea(args)
            let old = area.title
            if let title = args.text("title"), !title.isEmpty, title != old {
                guard !board.areas.contains(where: { $0.id != area.id && $0.title.lowercased() == title.lowercased() })
                else { throw AgentError(text: "An area called “\(title)” already exists.") }
                area.title = title
            }
            if let icon = args.text("icon"), Area.icons.contains(icon) { area.icon = icon }
            guard area != board.areas[id: area.id] else { return "Nothing to change." }
            touch(area: area.id)
            if area.title != old {
                // Like the area editor: the area's tasks follow the new name.
                for task in board.tasks where task.area == old {
                    if visible(task.personal) { touch(task: task.id) }
                    board.tasks[id: task.id]?.area = area.title
                }
            }
            board.areas[id: area.id] = area
            say(area.title == old ? "Changed the icon of “\(old)”" : "Renamed area “\(old)” to “\(area.title)”")
            return "Updated."

        case "offer_area":
            var area = try ownArea(args)
            let offer = args.flag("offer") ?? true
            guard (area.offeredTo != nil) != offer else { return offer ? "Already offered." : "Not offered." }
            area.offeredTo = offer ? partner : nil
            touch(area: area.id)
            board.areas[id: area.id] = area
            say(offer ? "Offered “\(area.title)” to \(partner)" : "Withdrew the offer of “\(area.title)”")
            return offer ? "Offered. \(partner) must accept it." : "Withdrawn."

        case "answer_area_offer":
            let area = try findArea(args)
            guard area.offeredTo == me, area.owner != me else {
                throw AgentError(text: "“\(area.title)” hasn’t been offered to \(me).")
            }
            let accept = args.flag("accept") ?? true
            touch(area: area.id)
            board.areas[id: area.id]?.offeredTo = nil
            if accept {
                // Like accepting in the Areas screen: open shared tasks and their open steps move too.
                board.areas[id: area.id]?.owner = me
                for task in board.tasks
                where !task.personal && task.area == area.title && task.completed == nil && task.owner == area.owner {
                    touch(task: task.id)
                    var moved = task
                    moved.owner = me
                    for index in moved.steps.indices where !moved.steps[index].done && moved.steps[index].owner == area.owner {
                        moved.steps[index].owner = me
                    }
                    board.tasks[id: task.id] = moved
                }
            }
            say(accept ? "Took over “\(area.title)” from \(area.owner)" : "Declined “\(area.title)”")
            return accept ? "Accepted." : "Declined."

        case "delete_area":
            let area = try ownArea(args)
            guard !board.tasks.contains(where: { $0.area == area.title }) else {
                throw AgentError(text: "“\(area.title)” still has tasks. Move or delete them first.")
            }
            touch(area: area.id)
            board.areas[id: area.id] = nil
            say("Deleted area “\(area.title)”")
            return "Deleted."

        case "remember":
            let text = try args.required("text")
            var memory = Memory(text: text, source: "Ask Huushold · \(me)", personal: personal)
            memory.topic = topicName(args.text("topic"))
            memory.added = .now
            touch(memory: memory.id)
            board.memories.append(memory)
            say("Remembered: \(text)")
            return "Saved as \(ref(memory: memory.id))."

        case "update_memory":
            let key = try args.required("memory")
            guard let id = memories[key], var memory = board.memories[id: id] else {
                throw AgentError(text: "No memory \(key).")
            }
            let before = memory
            if let text = args.text("text"), !text.isEmpty { memory.text = text }
            if let topic = topicName(args.text("topic")) { memory.topic = topic }
            guard memory != before else { return "Nothing to change." }
            touch(memory: id)
            board.memories[id: id] = memory
            say(memory.text != before.text ? "Updated memory: \(memory.text)" : "Filed “\(memory.text)” under \(memory.topic ?? "")")
            return "Updated."

        case "forget":
            let key = try args.required("memory")
            guard let id = memories[key], let memory = board.memories[id: id] else {
                throw AgentError(text: "No memory \(key).")
            }
            touch(memory: id)
            board.memories[id: id] = nil
            say("Forgot: \(memory.text)")
            return "Removed."

        default:
            throw AgentError(text: "Unknown tool \(name).")
        }
    }

    // MARK: Formatting

    private static func item(_ args: Args) -> ListItem? {
        guard let title = args.text("title"), !title.isEmpty else { return nil }
        return ListItem(title: String(title.prefix(500)), section: args.text("section") ?? "", detail: args.text("detail") ?? "")
    }

    static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }

    private static func names(_ titles: [String]) -> String {
        if titles.count > 4 { return "\(titles.count) items" }
        return titles.formatted(.list(type: .and))
    }

    private static func compact(_ parts: [String]) -> String {
        parts.count > 4 ? "\(parts.count) list items changed" : parts.formatted(.list(type: .and))
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
