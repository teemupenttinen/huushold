import Foundation

enum ReviewError: LocalizedError {
    case outdated, invalid, taskChanged
    var errorDescription: String? {
        switch self {
        case .outdated: String(localized: "The original items have changed. Check the note before trying again.")
        case .invalid: String(localized: "Check the proposed change and its destination.")
        case .taskChanged: String(localized: "This task has changed. Check it before trying again.")
        }
    }
}

extension Board {
    /// Apply to a value copy first. A failed validation never leaves a half-applied card.
    mutating func review(message id: UUID, draft: Suggestion, me: String, undo: Bool = false) throws {
        var next = self
        guard let message = next.messages[id: id], next.thread(of: message) != nil,
            let original = message.suggestion, original.id == draft.id,
            original.appliedIDs.isEmpty != undo
        else { throw ReviewError.outdated }
        var card = original
        if card.kind == .steps || card.kind == .due {
            guard message.assistant, message.listID == nil, let id = message.taskID, id == card.target,
                let task = tasks[id: id], !task.personal, task.completed == nil,
                undo || task.title == card.title
            else { throw ReviewError.taskChanged }
        }
        if !undo {
            if card.kind != .due { card.lines = draft.lines.map(\.trimmed).filter { !$0.isEmpty } }
            if card.kind == .list { card.title = draft.title.trimmed }
            guard !card.lines.isEmpty, card.lines.count <= 100, !card.title.isEmpty else { throw ReviewError.invalid }
            if card.kind == .steps {
                var ids = Array((card.stepIDs ?? []).prefix(card.lines.count))
                while ids.count < card.lines.count { ids.append(UUID()) }
                card.stepIDs = ids
            }
            card.appliedIDs = try next.addSuggestion(card, me: me)
            card.appliedAt = Date()
        } else {
            try next.undoSuggestion(card)
            card.appliedIDs = []
            card.appliedAt = nil
        }
        next.messages[id: id]?.suggestion = card
        self = next
    }

    private mutating func addSuggestion(_ card: Suggestion, me: String) throws -> [UUID] {
        switch card.kind {
        case .steps:
            guard let id = card.target, var task = tasks[id: id], card.stepOwner == task.owner,
                let ids = card.stepIDs, Set(ids).count == card.lines.count
            else { throw ReviewError.taskChanged }
            var known = Set(task.steps.map { $0.title.listKey })
            for (stepID, title) in zip(ids, card.lines) {
                guard task.steps[id: stepID] == nil, known.insert(title.listKey).inserted else { throw ReviewError.taskChanged }
                task.steps.append(WorkStep(id: stepID, title: title, owner: task.owner))
            }
            tasks[id: id] = task
            return ids
        case .due:
            guard let id = card.target, let task = tasks[id: id], let due = card.due, due > .now,
                task.due == card.previousDue, task.due != due
            else { throw ReviewError.taskChanged }
            tasks[id: id]?.due = due
            return [id]
        case .tasks:
            let added = card.lines.map { NestTask(title: $0, owner: me) }
            tasks.insert(contentsOf: added, at: 0)
            return added.map(\.id)
        case .list:
            let list = NestList(
                title: card.title, kind: card.title.lowercased().contains("pack") ? .packing : .checklist,
                items: card.lines.map { ListItem(title: $0) })
            lists.insert(list, at: 0)
            return [list.id]
        case .memory:
            let memory = Memory(
                text: card.lines.joined(separator: " "), source: String(localized: "Ask Huushold · \(me)"))
            memories.append(memory)
            return [memory.id]
        case .routine:
            guard let title = card.lines.first, card.lines.count == 1, let days = card.days, !days.isEmpty else { throw ReviewError.invalid }
            var routine = Routine(title: title, room: String(localized: "Whole home"), owner: me)
            (routine.started, routine.days, routine.remind) = (Date(), days, card.remind)
            routines.append(routine)
            return [routine.id]
        case .add, .link:
            guard let id = card.target, var list = lists[id: id], !list.personal else {
                throw ReviewError.outdated
            }
            var items = card.lines.map { ListItem(title: $0) }
            if card.kind == .link {
                guard let linked = list.linkedID, let source = lists[id: linked], !source.personal,
                    let sourceID = card.source, let item = source.items[id: sourceID],
                    !list.items.contains(where: { $0.linkedItemID == item.id }),
                    let day = list.items.first(where: { ListPlanning.matches(day: $0.section, item: item) })?.section
                else { throw ReviewError.outdated }
                items = [
                    ListItem(
                        title: card.lines[0], section: day, detail: ListPlanning.time(in: item.detail),
                        linkedItemID: item.id)
                ]
            }
            list.items.append(contentsOf: items)
            lists[id: id] = list
            return items.map(\.id)
        }
    }

    private mutating func undoSuggestion(_ card: Suggestion) throws {
        let ids = Set(card.appliedIDs)
        switch card.kind {
        case .steps:
            guard let id = card.target, let task = tasks[id: id], let owner = card.stepOwner, ids.count == card.lines.count
            else { throw ReviewError.taskChanged }
            for (stepID, title) in zip(card.appliedIDs, card.lines) {
                guard task.steps[id: stepID] == WorkStep(id: stepID, title: title, owner: owner) else { throw ReviewError.taskChanged }
            }
            tasks[id: id]?.steps.removeAll { ids.contains($0.id) }
        case .due:
            guard let id = card.target, let due = card.due, tasks[id: id]?.due == due else { throw ReviewError.taskChanged }
            tasks[id: id]?.due = card.previousDue
        case .list:
            guard let list = lists.first(where: { ids.contains($0.id) }), !list.personal,
                list.title == card.title, list.items.map(\.title) == card.lines,
                list.items.allSatisfy({ !$0.checked && $0.detail.isEmpty && $0.section.isEmpty }), list.linkedID == nil
            else { throw ReviewError.outdated }
            lists[id: list.id] = nil
        case .tasks:
            let affected = tasks.filter { ids.contains($0.id) }
            guard affected.count == card.lines.count,
                affected.allSatisfy({
                    !$0.personal && $0.completed == nil && $0.notes.isEmpty && $0.steps.isEmpty
                        && card.lines.contains($0.title) && $0.due == nil && $0.listID == nil
                })
            else { throw ReviewError.outdated }
            tasks.removeAll { ids.contains($0.id) }
        case .add, .link:
            guard let target = card.target, let list = lists[id: target], !list.personal else {
                throw ReviewError.outdated
            }
            let affected = list.items.filter { ids.contains($0.id) }
            guard affected.map(\.title) == card.lines, affected.allSatisfy({ !$0.checked }) else {
                throw ReviewError.outdated
            }
            lists[id: target]?.items.removeAll { ids.contains($0.id) }
        case .memory:
            guard let item = memories.first(where: { ids.contains($0.id) }), !item.personal,
                item.text == card.lines.joined(separator: " ")
            else { throw ReviewError.outdated }
            memories[id: item.id] = nil
        case .routine:
            guard let item = routines.first(where: { ids.contains($0.id) }), item.title == card.lines.first,
                item.lastDone == nil, item.days == card.days, item.remind == card.remind
            else { throw ReviewError.outdated }
            routines[id: item.id] = nil
        }
    }
}
