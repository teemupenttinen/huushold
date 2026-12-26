import Foundation

enum ReviewError: LocalizedError {
    case outdated, invalid
    var errorDescription: String? {
        switch self {
        case .outdated: String(localized: "The original items have changed. Check the note before trying again.")
        case .invalid: String(localized: "Check the proposed change and its destination.")
        }
    }
}

extension Board {
    /// Apply to a value copy first. A failed validation never leaves a half-applied card.
    mutating func review(message id: UUID, draft: Suggestion, me: String, undo: Bool = false) throws {
        var next = self
        guard let message = next.messages[id: id], let original = message.suggestion, original.id == draft.id,
            original.appliedIDs.isEmpty != undo
        else { throw ReviewError.outdated }
        var card = original
        if !undo {
            card.lines = draft.lines.map(\.trimmed).filter { !$0.isEmpty }
            if card.kind == .list { card.title = draft.title.trimmed }
            guard !card.lines.isEmpty, card.lines.count <= 100, !card.title.isEmpty else { throw ReviewError.invalid }
            card.appliedIDs = try next.addSuggestion(card, personal: message.personal, me: me)
            card.appliedAt = Date()
        } else {
            try next.undoSuggestion(card, personal: message.personal)
            card.appliedIDs = []
            card.appliedAt = nil
        }
        next.messages[id: id]?.suggestion = card
        self = next
    }

    private mutating func addSuggestion(_ card: Suggestion, personal: Bool, me: String) throws -> [UUID] {
        switch card.kind {
        case .tasks:
            let added = card.lines.map { NestTask(title: $0, owner: me, personal: personal) }
            tasks.insert(contentsOf: added, at: 0)
            return added.map(\.id)
        case .list:
            let list = NestList(
                title: card.title, kind: card.title.lowercased().contains("pack") ? .packing : .checklist,
                personal: personal, useForSuggestions: !personal, items: card.lines.map { ListItem(title: $0) })
            lists.insert(list, at: 0)
            return [list.id]
        case .memory:
            let memory = Memory(
                text: card.lines.joined(separator: " "), source: String(localized: "Ask Huushold · \(me)"), personal: personal)
            memories.append(memory)
            return [memory.id]
        case .add, .link:
            guard let id = card.target, var list = lists[id: id], list.personal == personal else {
                throw ReviewError.outdated
            }
            var items = card.lines.map { ListItem(title: $0) }
            if card.kind == .link {
                guard let linked = list.linkedID, let source = lists[id: linked], source.personal == personal,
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

    private mutating func undoSuggestion(_ card: Suggestion, personal: Bool) throws {
        let ids = Set(card.appliedIDs)
        switch card.kind {
        case .list:
            guard let list = lists.first(where: { ids.contains($0.id) }), list.personal == personal,
                list.title == card.title, list.items.map(\.title) == card.lines,
                list.items.allSatisfy({ !$0.checked && $0.detail.isEmpty && $0.section.isEmpty }), list.linkedID == nil
            else { throw ReviewError.outdated }
            lists[id: list.id] = nil
        case .tasks:
            let affected = tasks.filter { ids.contains($0.id) }
            guard affected.count == card.lines.count,
                affected.allSatisfy({
                    $0.personal == personal && $0.completed == nil && $0.notes.isEmpty && $0.steps.isEmpty
                        && card.lines.contains($0.title) && $0.due == nil && $0.listID == nil
                })
            else { throw ReviewError.outdated }
            tasks.removeAll { ids.contains($0.id) }
        case .add, .link:
            guard let target = card.target, let list = lists[id: target], list.personal == personal else {
                throw ReviewError.outdated
            }
            let affected = list.items.filter { ids.contains($0.id) }
            guard affected.map(\.title) == card.lines, affected.allSatisfy({ !$0.checked }) else {
                throw ReviewError.outdated
            }
            lists[id: target]?.items.removeAll { ids.contains($0.id) }
        case .memory:
            guard let item = memories.first(where: { ids.contains($0.id) }), item.personal == personal,
                item.text == card.lines.joined(separator: " ")
            else { throw ReviewError.outdated }
            memories[id: item.id] = nil
        }
    }
}
