import Foundation

/// One change a suggestion makes when it's tapped. The app words it from what it really does, never from the AI's
/// text, and checks it against the household as it is at that moment.
struct IdeaChange: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case addItems = "add_items"
        case newNote = "new_note"
        case moveTask = "move_task"
        case giveTask = "give_task"
        case addSteps = "add_steps"
        case deleteTask = "delete_task"
        case setRoutine = "set_routine"
    }
    var kind: Kind
    /// The note, task or routine it changes. A new note has none.
    var target: UUID? = nil
    /// The name of what it changes, or of the new note.
    var title = ""
    var owner = ""
    var due: Date? = nil
    var items: [String] = []
    /// A routine's new rhythm.
    var days = 0
    /// How the task or routine was when this was suggested. Changed since, the suggestion no longer holds.
    var was = ""

    static func stamp(_ task: NestTask) -> String {
        "\(task.owner)|\(task.due.map { AgentRun.stamp($0) } ?? "")|\(task.steps.count)|\(task.title)"
    }
    static func stamp(_ routine: Routine) -> String { "\(routine.interval)|\(routine.lastDone.map(Day.text) ?? "")|\(routine.paused)" }

    var link: AgentLog.Link? {
        let record: AgentLog.Change.Kind =
            switch kind {
            case .addItems, .newNote: .list
            case .moveTask, .giveTask, .addSteps, .deleteTask: .task
            case .setRoutine: .routine
            }
        return target.map { AgentLog.Link(kind: record, id: $0) }
    }

    /// The change as it would be made now, without what's already there. Nil when it no longer makes sense.
    @MainActor func current(in store: NestStore, now: Date = .now) -> Self? {
        var change = self
        let board = store.board
        func missing(from titles: [String]) -> [String] {
            var seen = Set(titles.map { $0.trimmed.lowercased() })
            return items.filter { seen.insert($0.trimmed.lowercased()).inserted }
        }
        switch kind {
        case .addItems:
            guard let list = target.flatMap({ board.lists[id: $0] }), !list.personal, list.archived == nil else { return nil }
            change.title = list.title
            change.items = missing(from: list.checks.filter { !$0.checked }.map(\.title))
            return change.items.isEmpty ? nil : change
        case .newNote:
            change.items = missing(from: [])
            // An archived one of that name is what the new one may be made from.
            let taken = board.openLists.contains { !$0.personal && $0.title.lowercased() == title.lowercased() }
            return title.isEmpty || change.items.isEmpty || taken ? nil : change
        case .moveTask, .giveTask, .addSteps, .deleteTask:
            guard let task = target.flatMap({ board.tasks[id: $0] }), !task.personal, task.completed == nil, Self.stamp(task) == was
            else { return nil }
            change.title = task.title
            switch kind {
            case .moveTask:
                guard let due, due != task.due, Day.calendar.startOfDay(for: due) >= Day.calendar.startOfDay(for: now) else { return nil }
            case .giveTask:
                guard owner != task.owner, [store.me, store.partner].contains(owner) else { return nil }
            case .addSteps:
                change.items = missing(from: task.steps.map(\.title))
                if change.items.isEmpty { return nil }
            default: break
            }
            return change
        case .setRoutine:
            guard let routine = target.flatMap({ board.routines[id: $0] }), Self.stamp(routine) == was, (1...365).contains(days),
                days != routine.interval
            else { return nil }
            change.title = routine.title
            return change
        }
    }

    /// The choices that can still be made in full. Deleting is only ever one of two.
    @MainActor static func open(_ options: [[Self]], in store: NestStore, now: Date) -> [[Self]] {
        let open = options.compactMap { option -> [Self]? in
            let changes = option.compactMap { $0.current(in: store, now: now) }
            return changes.isEmpty || changes.count < option.count ? nil : changes
        }
        return open.count == 1 && open[0].contains { $0.kind == .deleteTask } ? [] : open
    }

    /// The button.
    var label: String {
        switch kind {
        case .addItems: String(localized: "Add to \(title)")
        case .newNote: String(localized: "Make the note")
        case .moveTask: String(localized: "Move it")
        case .giveTask: String(localized: "Give it to \(owner)")
        case .addSteps: String(localized: "Split it up")
        case .deleteTask: String(localized: "Delete it")
        case .setRoutine: String(localized: "Change it")
        }
    }

    /// Everything the button does.
    var summary: String {
        let things = items.formatted(.list(type: .and))
        switch kind {
        case .addItems: return String(localized: "Adds \(things) to “\(title)”")
        case .newNote: return String(localized: "Makes a note “\(title)” with \(things)")
        case .moveTask: return String(localized: "Moves “\(title)” to \(due.map(Self.when) ?? "")")
        case .giveTask: return String(localized: "Gives “\(title)” to \(owner)")
        case .addSteps: return String(localized: "Adds steps to “\(title)”: \(things)")
        case .deleteTask: return String(localized: "Deletes the task “\(title)”")
        case .setRoutine: return days == 1 ? String(localized: "“\(title)” comes round every day") : String(localized: "“\(title)” comes round every \(days) days")
        }
    }

    /// Everything it did, once it's done.
    var result: String {
        let things = items.formatted(.list(type: .and))
        switch kind {
        case .addItems: return String(localized: "Added \(things) to “\(title)”")
        case .newNote: return String(localized: "Made a note “\(title)” with \(things)")
        case .moveTask: return String(localized: "Moved “\(title)” to \(due.map(Self.when) ?? "")")
        case .giveTask: return String(localized: "Gave “\(title)” to \(owner)")
        case .addSteps: return String(localized: "Added steps to “\(title)”: \(things)")
        case .deleteTask: return String(localized: "Deleted the task “\(title)”")
        case .setRoutine: return summary
        }
    }

    var icon: String {
        switch kind {
        case .addItems: "basket"
        case .newNote: "checklist"
        case .moveTask, .giveTask, .addSteps, .deleteTask: "checkmark.circle"
        case .setRoutine: "arrow.clockwise"
        }
    }

    /// The time only when it isn't the usual nine in the morning.
    static func when(_ date: Date) -> String {
        let day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let time = Calendar.current.dateComponents([.hour, .minute], from: date)
        return [0, 9].contains(time.hour) && time.minute == 0 ? day : String(localized: "\(day) at \(date.formatted(.dateTime.hour().minute()))")
    }

    /// Makes the change with the same tools as Ask Huushold, so History and Undo work the same way.
    @MainActor func make(_ run: AgentRun, in store: NestStore) -> Bool {
        func call(_ tool: String, _ arguments: [String: Any]) -> Bool {
            guard let data = try? JSONSerialization.data(withJSONObject: arguments) else { return false }
            return !run.perform(tool, arguments: String(decoding: data, as: UTF8.self)).hasPrefix("Error")
        }
        let ref = link.flatMap(run.ref(for:))
        switch kind {
        case .addItems:
            guard let ref, let list = target.flatMap({ store.board.lists[id: $0] }) else { return false }
            // What's there already, ticked off last time, is wanted again rather than listed twice.
            var again: [[String: Any]] = []
            var new: [[String: Any]] = []
            for item in items {
                if let old = list.checks.first(where: { $0.checked && $0.title.trimmed.lowercased() == item.lowercased() }) {
                    again.append(["item": run.ref(item: old.id, in: list.id), "checked": false])
                } else {
                    new.append(["title": item])
                }
            }
            return (again.isEmpty || call("update_items", ["changes": again])) && (new.isEmpty || call("add_items", ["list": ref, "items": new]))
        case .newNote:
            return call("create_list", ["title": title, "items": items.map { ["title": $0] }])
        case .moveTask:
            guard let ref, let due else { return false }
            return call("update_task", ["task": ref, "due": AgentRun.stamp(due)])
        case .giveTask:
            guard let ref else { return false }
            return call("update_task", ["task": ref, "owner": owner])
        case .addSteps:
            guard let ref else { return false }
            return call("edit_steps", ["task": ref, "add": items])
        case .deleteTask:
            guard let ref else { return false }
            return call("delete_task", ["task": ref])
        case .setRoutine:
            guard let ref else { return false }
            return call("update_routine", ["routine": ref, "interval_days": days])
        }
    }
}

/// What the household's own record shows and a list of tasks and notes doesn't: what keeps being put off,
/// what overlaps, what's usually bought by now. Counted on this iPhone, from shared items only.
@MainActor
enum Signs {
    static func lines(_ store: NestStore, events: [DayEvent], run: AgentRun, now: Date = .now) -> [String] {
        stuck(store, run, now) + overlaps(events, run, now) + usual(store, run, now) + season(store, run, now)
    }

    private static func stuck(_ store: NestStore, _ run: AgentRun, _ now: Date) -> [String] {
        let board = store.board
        var moves: [UUID: Int] = [:]
        for entry in board.history where !entry.personal && entry.record.hasPrefix("home-task-") {
            guard case .task(let before)? = History.decode(entry.before), case .task(let after)? = History.decode(entry.after), let old = before.due,
                let new = after.due, Day.text(new) > Day.text(old)
            else { continue }
            moves[after.id, default: 0] += 1
        }
        var lines: [String] = []
        for task in board.tasks where !task.personal && task.completed == nil {
            var facts: [String] = []
            if let count = moves[task.id], count > 1 { facts.append("put off \(count) times") }
            if let due = task.due {
                let late = Day.between(due, now)
                if late > 2 { facts.append("\(late) days overdue") }
            } else {
                let age = Day.between(task.created, now)
                if age > 30 { facts.append("open for \(age) days without a date") }
            }
            if !facts.isEmpty, let ref = run.ref(for: AgentLog.Link(kind: .task, id: task.id)) {
                lines.append("\(ref) has been \(facts.joined(separator: " and "))")
            }
        }
        for routine in board.routines where !routine.paused && routine.elapsed >= routine.interval * 2 {
            if let last = routine.lastDone, let ref = run.ref(for: AgentLog.Link(kind: .routine, id: routine.id)) {
                lines.append("\(ref) comes round every \(routine.interval) days but was last done \(Day.between(last, .now)) days ago")
            }
        }
        return Array(lines.prefix(12))
    }

    private static func overlaps(_ events: [DayEvent], _ run: AgentRun, _ now: Date) -> [String] {
        let end = Day.calendar.date(byAdding: .day, value: 14, to: now)!
        let near = events.filter { !$0.allDay && $0.end > now && $0.start < end }.sorted { $0.start < $1.start }
        var lines: [String] = []
        for (index, one) in near.enumerated() {
            for other in near.dropFirst(index + 1) where other.start < one.end && other.title != one.title {
                lines.append("\(run.ref(event: one)) \(one.title) and \(run.ref(event: other)) \(other.title) overlap on \(AgentRun.stamp(other.start))")
            }
        }
        return Array(lines.prefix(6))
    }

    /// Archived notes started about this time in an earlier year: Christmas food, a ski trip, the summer cabin.
    private static func season(_ store: NestStore, _ run: AgentRun, _ now: Date) -> [String] {
        guard store.board.useSuggestions else { return [] }
        var lines: [String] = []
        for list in store.board.archivedLists where !list.personal && list.useForSuggestions && list.kind != .groceries {
            for years in 1...5 {
                guard let again = Day.calendar.date(byAdding: .year, value: years, to: list.created) else { continue }
                // From a little late to a month ahead.
                guard (-7...30).contains(Day.between(now, again)), let ref = run.ref(for: AgentLog.Link(kind: .list, id: list.id)) else { continue }
                lines.append("The archived note \(ref) “\(list.title)” was started about this time \(years == 1 ? "last year" : "\(years) years ago")")
            }
        }
        return Array(lines.prefix(6))
    }

    /// Things ticked off a shopping note on at least three days, and by now due again. Finished shopping notes in the
    /// archive count towards the first one in use.
    private static func usual(_ store: NestStore, _ run: AgentRun, _ now: Date) -> [String] {
        var lines: [String] = []
        let shopping = store.board.openLists.filter { $0.kind == .groceries && !$0.personal }
        let finished = store.board.useSuggestions
            ? store.board.archivedLists.filter { $0.kind == .groceries && !$0.personal && $0.useForSuggestions } : []
        let open = Set(shopping.flatMap(\.checks).filter { !$0.checked }.map { $0.title.trimmed.lowercased() })
        for list in shopping {
            var bought: [String: (title: String, days: Set<String>)] = [:]
            if list.id == shopping.first?.id {
                // The history may no longer reach back to them, so the day they were put away stands for the shopping.
                for old in finished {
                    for item in old.checks where item.checked {
                        bought[item.title.trimmed.lowercased(), default: (item.title, [])].days.insert(Day.text(old.archived!))
                    }
                }
            }
            for entry in store.board.history where !entry.personal {
                guard case .item(let owner, let item, _, _)? = History.decode(entry.after), owner == list.id, item.isCheck, item.checked else { continue }
                if case .item(_, let before, _, _)? = History.decode(entry.before), before.checked { continue }
                bought[item.title.trimmed.lowercased(), default: (item.title, [])].days.insert(Day.text(entry.at))
            }
            for (key, item) in bought.sorted(by: { $0.key < $1.key }) where item.days.count > 2 && !open.contains(key) {
                let days = item.days.compactMap(Day.date).sorted()
                guard let first = days.first, let last = days.last else { continue }
                let usual = max(1, Day.between(first, last) / (days.count - 1))
                let since = Day.between(last, now)
                guard since >= usual, let ref = run.ref(for: AgentLog.Link(kind: .list, id: list.id)) else { continue }
                lines.append("\(item.title) is bought about every \(usual) days, last \(since) days ago, and isn’t on \(ref)")
            }
        }
        return Array(lines.prefix(12))
    }
}
