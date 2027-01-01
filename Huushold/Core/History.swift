import Foundation

/// Builds the change history from local saves and restores earlier versions.
///
/// Entries are written on the device that made the change and then sync like
/// any other record, so both partners see the same household history.
enum History {
    /// Edits to the same record by the same person within this window become one entry.
    static let window: TimeInterval = 120
    /// Entries older than this are removed.
    static let retention: TimeInterval = 180 * 24 * 3600
    static let limit = 1000
    /// Larger records are described but not kept for restoring.
    static let maxPayload = 64_000
    /// Earlier versions are kept for restoring this long, and up to `snapshotBudget`
    /// bytes in all. Older entries keep only their description, so History stays small in iCloud.
    static let snapshotLife: TimeInterval = 30 * 24 * 3600
    static let snapshotBudget = 2_000_000

    static func record(
        from previous: [SyncRow], to updated: [SyncRow], board: Board, author: String, now: Date = .now
    ) -> [HistoryEntry] {
        let old = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var history = board.history
        // A deleted list gives one entry that carries its items, not one per item.
        var removedLists = Set<UUID>()
        for row in updated where row.isHousehold && row.payload == nil {
            if case .list(let list)? = decode(old[row.id]?.payload) { removedLists.insert(list.id) }
        }
        for row in updated where tracked(row.id) {
            var before = old[row.id]?.payload
            let after = row.payload
            if after == nil, case .item(let list, _, _, _)? = decode(before), removedLists.contains(list) { continue }
            if after == nil, case .list(var list)? = decode(before) {
                list.items = previous.compactMap { other -> (Double, ListItem)? in
                    guard other.isHousehold, case .item(let owner, let item, let position, false)? = decode(other.payload), owner == list.id
                    else { return nil }
                    return (position, item)
                }.sorted { $0.0 < $1.0 }.map(\.1)
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                before = (try? encoder.encode(BoardCodec.Piece.list(list))) ?? before
            }
            guard before != after, let piece = decode(after) ?? decode(before) else { continue }
            if case .history = piece { continue }
            if case .message = piece { continue }
            if case .eventComment = piece { continue }
            switch piece {
            // Said and ticked in passing, or about the home's devices.
            case .weekNote, .week, .laundry, .setup: continue
            default: break
            }
            // Saying a date needs nothing this time is an answer, not a change to it.
            if case .date(var b)? = decode(before), case .date(let a)? = decode(after) {
                b.skipped = a.skipped
                if a == b { continue }
            }
            let kind: HistoryEntry.Kind = before == nil ? .added : (after == nil ? .removed : .edited)
            if case .household = piece, kind == .added { continue }  // Creating the household isn't a change.

            if let index = history.firstIndex(where: { $0.record == row.id }),
                history[index].author == author, now.timeIntervalSince(history[index].at) < window,
                history[index].kind != .removed, kind != .removed,
                history[index].clash != true
            {
                // A removal always gets its own entry, so it can be restored.
                var entry = history.remove(at: index)
                if entry.kind != .added { entry.kind = kind }
                entry.after = keep(after)
                entry.at = now
                entry.summary = describe(
                    entry.kind, before: decode(entry.before), after: decode(after), board: board, previous: old)
                history.insert(entry, at: 0)
                continue
            }
            let entry = HistoryEntry(
                at: now, author: author, record: row.id, kind: kind,
                summary: describe(kind, before: decode(before), after: decode(after), board: board, previous: old),
                before: keep(before), after: keep(after), personal: false)
            history.insert(entry, at: 0)
        }
        return trim(history, now: now)
    }

    /// Apply the retention, count and snapshot limits. `history` is newest first.
    static func trim(_ history: [HistoryEntry], now: Date = .now) -> [HistoryEntry] {
        var used = 0
        return history.filter { now.timeIntervalSince($0.at) < retention }.prefix(limit).map { entry in
            var entry = entry
            let size = (entry.before?.count ?? 0) + (entry.after?.count ?? 0)
            if now.timeIntervalSince(entry.at) > snapshotLife || used + size > snapshotBudget {
                entry.before = nil
                entry.after = nil
            } else {
                used += size
            }
            return entry
        }
    }

    /// An entry and a notice for a change both partners made at once. The
    /// entry's earlier version is the one that wasn't kept, so restoring puts it
    /// back. Both partners can restore it.
    static func clash(_ clash: BoardCodec.Clash, merged: SyncRow, me: String, partner: String, now: Date = .now)
        -> (entry: HistoryEntry, notice: String)?
    {
        guard merged.isHousehold, tracked(clash.record), let piece = decode(merged.payload) ?? decode(clash.dropped),
            let name = name(of: piece)
        else { return nil }
        let fields = names(of: clash.fields)
        let what = fields.isEmpty || fields == ["it"] ? "" : " (\(fields.joined(separator: ", ")))"
        let winner = clash.keptMine ? me : partner
        let kept = String(localized: "\(winner)’s version was kept")
        let entry = HistoryEntry(
            at: now, author: me, record: clash.record, kind: .edited,
            summary: String(localized: "and \(partner) changed \(name) at the same time\(what), \(kept)"),
            before: keep(clash.dropped), after: keep(merged.payload), personal: false, clash: true,
            fields: clash.fields)
        let notice = clash.keptMine
            ? String(localized: "You and \(partner) both changed \(name)\(what). Your version was kept; \(partner)’s is in History.")
            : String(localized: "You and \(partner) both changed \(name)\(what). \(partner)’s version was kept. Yours is in History.")
        return (entry, notice)
    }

    /// How a record is named in a sentence, for example `the task “Tires”`.
    static func name(of piece: BoardCodec.Piece) -> String? {
        switch piece {
        case .task(let t): String(localized: "the task \(quoted(t.title))")
        case .item(_, let i, _, _): name(i)
        case .list(let l): String(localized: "the note \(quoted(l.title))")
        case .routine(let r): String(localized: "the routine \(quoted(r.title))")
        case .memory(let m): String(localized: "the memory \(quoted(m.text))")
        case .household: String(localized: "the household settings")
        case .date(let d): String(localized: "the date \(quoted(d.title))")
        case .duty(let d): String(localized: "the responsibility \(quoted(d.title))")
        case .letter(let l): String(localized: "the message \(quoted(l.name))")
        case .affair(let a): String(localized: "the details of \(quoted(a.title))")
        case .person(let p): String(localized: "the details of \(quoted(p.name))")
        case .laundry: String(localized: "the laundry")
        case .setup: String(localized: "the household settings")
        case .message, .history, .eventComment, .weekNote, .week: nil
        }
    }

    /// Readable, unique names for clash paths, for example `["title", "due date"]`.
    static func names(of paths: [String]) -> [String] {
        paths.map(fieldName).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    }

    private static func fieldName(_ path: String) -> String {
        let key = path.split(separator: ".").last { !$0.hasPrefix("_") }
            .map { String($0.prefix { $0 != "[" }) } ?? "record"
        switch key {
        case "record": return "it"
        case "due": return String(localized: "due date")
        case "checked": return String(localized: "tick")
        case "lastDone": return String(localized: "last done")
        case "text": return String(localized: "text")
        case "title": return String(localized: "title")
        case "owner": return String(localized: "owner")
        case "notes": return String(localized: "notes")
        case "steps": return String(localized: "steps")
        case "section": return String(localized: "section")
        case "detail": return String(localized: "detail")
        case "comments": return String(localized: "comments")
        case "links": return String(localized: "links")
        case "completed", "completedBy", "doneBy": return String(localized: "completed")
        case "repeatDays", "repeatMonths", "monthDay": return String(localized: "repeat")
        case "paused", "pausedAt", "pausedTogether", "started": return String(localized: "paused")
        case "room": return String(localized: "room")
        default: return key.lowercased()
        }
    }

    private static func tracked(_ id: String) -> Bool {
        id.hasPrefix("home-") && !id.contains("-chat-") && !id.contains("-history-")
    }

    private static func keep(_ data: Data?) -> Data? {
        guard let data, data.count <= maxPayload else { return nil }
        return data
    }

    static func decode(_ data: Data?) -> BoardCodec.Piece? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(BoardCodec.Piece.self, from: data)
    }

    // MARK: Describing a change

    private static func quoted(_ text: String) -> String {
        let short = text.count > 60 ? String(text.prefix(57)) + "…" : text
        return String(localized: "“\(short)”")
    }

    private static func name(_ item: ListItem) -> String { item.table != nil ? String(localized: "a table") : quoted(item.title) }

    private static func listTitle(_ id: UUID, board: Board, previous: [String: SyncRow]) -> String {
        if let list = board.lists.first(where: { $0.id == id }) { return quoted(list.title) }
        if case .list(let list)? = decode(previous["home-list-\(id)"]?.payload) { return quoted(list.title) }
        return String(localized: "a note")
    }

    static func describe(
        _ kind: HistoryEntry.Kind, before: BoardCodec.Piece?, after: BoardCodec.Piece?, board: Board,
        previous: [String: SyncRow] = [:]
    ) -> String {
        switch (before, after) {
        case (.task(let b)?, .task(let a)?):
            if b.completed == nil, a.completed != nil { return String(localized: "completed \(quoted(a.title))") }
            if b.completed != nil, a.completed == nil { return String(localized: "reopened \(quoted(a.title))") }
            if b.title != a.title { return String(localized: "renamed the task \(quoted(b.title)) to \(quoted(a.title))") }
            if b.owner != a.owner { return String(localized: "gave \(quoted(a.title)) to \(a.owner)") }
            if b.due != a.due { return String(localized: "changed the due date of \(quoted(a.title))") }
            if b.thankedBy == nil, a.thankedBy != nil { return String(localized: "said thanks for \(quoted(a.title))") }
            if a.completed != nil, b.completedBy != a.completedBy { return String(localized: "changed who did \(quoted(a.title))") }
            if b.repeats != a.repeats { return String(localized: "changed how often \(quoted(a.title)) repeats") }
            if b.duty != a.duty || b.help != a.help || b.waiting != a.waiting || b.doing != a.doing {
                return String(localized: "updated how \(quoted(a.title)) stands")
            }
            if b.steps != a.steps { return String(localized: "updated the steps of \(quoted(a.title))") }
            if (a.comments ?? []).count > (b.comments ?? []).count { return String(localized: "commented on \(quoted(a.title))") }
            if b.comments != a.comments { return String(localized: "edited the comments on \(quoted(a.title))") }
            if b.links != a.links {
                let saved = (a.links ?? []).count > (b.links ?? []).count
                return saved ? String(localized: "saved a link to \(quoted(a.title))") : String(localized: "changed the links of \(quoted(a.title))")
            }
            if b.notes != a.notes { return String(localized: "edited the notes of \(quoted(a.title))") }
            return String(localized: "edited the task \(quoted(a.title))")
        case (.item(let list, let b, let bp, _)?, .item(_, let a, let ap, _)?):
            let name = listTitle(list, board: board, previous: previous)
            if !b.checked, a.checked { return String(localized: "ticked \(quoted(a.title)) in \(name)") }
            if b.checked, !a.checked { return String(localized: "unticked \(quoted(a.title)) in \(name)") }
            if bp != ap, b == a { return String(localized: "moved \(Self.name(a)) in \(name)") }
            if a.isCheck, b.title != a.title { return String(localized: "renamed \(quoted(b.title)) to \(quoted(a.title)) in \(name)") }
            return String(localized: "edited \(Self.name(a)) in \(name)")
        case (.list(let b)?, .list(let a)?):
            if b.title != a.title { return String(localized: "renamed the note \(quoted(b.title)) to \(quoted(a.title))") }
            if b.archived == nil, a.archived != nil { return String(localized: "archived the note \(quoted(a.title))") }
            if b.archived != nil, a.archived == nil { return String(localized: "took the note \(quoted(a.title)) out of the archive") }
            return String(localized: "changed the note \(quoted(a.title))")
        case (.routine(let b)?, .routine(let a)?):
            if b.owner != a.owner, a.helping != nil { return String(localized: "took \(quoted(a.title)) for this time") }
            if b.lastDone != a.lastDone, a.lastDone != nil { return String(localized: "did \(quoted(a.title))") }
            if b.paused != a.paused {
                return a.paused ? String(localized: "paused the routine \(quoted(a.title))") : String(localized: "resumed the routine \(quoted(a.title))")
            }
            return String(localized: "edited the routine \(quoted(a.title))")
        case (.memory(let b)?, .memory(let a)?):
            return b.text == a.text ? String(localized: "changed who sees a memory") : String(localized: "edited the memory \(quoted(a.text))")
        case (.date?, .date(let a)?):
            return String(localized: "edited the date \(quoted(a.title))")
        case (.duty?, .duty(let a)?): return String(localized: "edited the responsibility \(quoted(a.title))")
        case (.letter(let b)?, .letter(let a)?):
            if b.sent == nil, a.sent != nil { return String(localized: "sent the message \(quoted(a.name))") }
            return String(localized: "edited the message \(quoted(a.name))")
        case (.affair?, .affair(let a)?): return String(localized: "edited the details of \(quoted(a.title))")
        case (.person?, .person(let a)?): return String(localized: "edited the details of \(quoted(a.name))")
        case (.household?, .household?):
            return String(localized: "changed the household settings")
        default:
            break
        }
        let added = kind == .added
        switch after ?? before {
        case .task(let t)?: return added ? String(localized: "added the task \(quoted(t.title))") : String(localized: "deleted the task \(quoted(t.title))")
        case .item(let list, let i, _, _)?:
            let name = listTitle(list, board: board, previous: previous)
            return added ? String(localized: "added \(Self.name(i)) to \(name)") : String(localized: "removed \(Self.name(i)) from \(name)")
        case .list(let l)?: return added ? String(localized: "created the note \(quoted(l.title))") : String(localized: "deleted the note \(quoted(l.title))")
        case .routine(let r)?:
            return added ? String(localized: "added the routine \(quoted(r.title))") : String(localized: "deleted the routine \(quoted(r.title))")
        case .memory(let m)?: return added ? String(localized: "saved the memory \(quoted(m.text))") : String(localized: "forgot \(quoted(m.text))")
        case .date(let d)?: return added ? String(localized: "added the date \(quoted(d.title))") : String(localized: "deleted the date \(quoted(d.title))")
        case .duty(let d)?:
            return added ? String(localized: "added the responsibility \(quoted(d.title))") : String(localized: "deleted the responsibility \(quoted(d.title))")
        case .letter(let l)?: return added ? String(localized: "started the message \(quoted(l.name))") : String(localized: "deleted the message \(quoted(l.name))")
        case .affair(let a)?: return added ? String(localized: "added the details of \(quoted(a.title))") : String(localized: "deleted the details of \(quoted(a.title))")
        case .person(let p)?: return added ? String(localized: "added the details of \(quoted(p.name))") : String(localized: "deleted the details of \(quoted(p.name))")
        default: return String(localized: "changed the household")
        }
    }

    // MARK: Restoring

    /// Whether `restore` can act on this entry.
    static func canRestore(_ entry: HistoryEntry) -> Bool {
        guard !entry.personal, tracked(entry.record),
            let piece = decode(entry.kind == .added ? entry.after : entry.before), piece.key == entry.record
        else { return false }
        switch piece {
        case .task, .routine, .memory, .list, .item, .household, .date, .duty, .letter, .affair, .person: return true
        default: return false
        }
    }

    /// For a clash, the record as it is now with only the clashing fields put
    /// back to the version that wasn't kept. Everything else either partner
    /// changed since stays. Nil when the whole version should come back: the
    /// clash was an edit against a deletion, or the record is gone now.
    static func clashVersion(_ entry: HistoryEntry, board: Board) -> Data? {
        guard entry.clash == true, let fields = entry.fields, !fields.isEmpty, !fields.contains("record"),
            let dropped = entry.before,
            let current = (try? BoardCodec.encode(board, previous: []))?.first(where: { $0.id == entry.record })?.payload,
            let old = try? JSONSerialization.jsonObject(with: dropped),
            var now = try? JSONSerialization.jsonObject(with: current)
        else { return nil }
        for field in fields {
            let parts = field.split(separator: ".").map { part -> (key: String, id: String?) in
                guard let open = part.firstIndex(of: "["), part.hasSuffix("]") else { return (String(part), nil) }
                return (String(part[..<open]), String(part[part.index(after: open)..<part.index(before: part.endIndex)]))
            }
            now = copy(parts[...], from: old, into: now) ?? now
        }
        guard let json = try? JSONSerialization.data(withJSONObject: now),
            let piece = try? JSONDecoder().decode(BoardCodec.Piece.self, from: json)
        else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(piece)
    }

    /// Copy the value at `parts` from `source` into `target`. A missing source value removes it.
    private static func copy(_ parts: ArraySlice<(key: String, id: String?)>, from source: Any?, into target: Any?) -> Any? {
        guard let part = parts.first else { return source }
        guard var object = target as? [String: Any] else { return target }
        let inner = (source as? [String: Any])?[part.key]
        if let id = part.id {
            func matches(_ element: Any) -> Bool { (element as? [String: Any])?["id"] as? String == id }
            // The element was removed since: nothing to put back into.
            guard var array = object[part.key] as? [Any], let index = array.firstIndex(where: matches) else { return target }
            let element = (inner as? [Any])?.first(where: matches)
            if let value = copy(parts.dropFirst(), from: element, into: array[index]) {
                array[index] = value
            } else {
                array.remove(at: index)
            }
            object[part.key] = array
        } else {
            object[part.key] = copy(parts.dropFirst(), from: inner, into: object[part.key])
        }
        return object
    }

    /// Put back the version from before this change. For an addition, remove it again.
    /// The restore is itself a change, so it appears in the history and can be undone.
    @discardableResult
    static func restore(_ entry: HistoryEntry, in board: inout Board) -> Bool {
        guard canRestore(entry) else { return false }
        if let version = clashVersion(entry, board: board) {
            var partial = entry
            partial.before = version
            partial.clash = nil
            return restore(partial, in: &board)
        }
        if entry.kind == .added {
            switch decode(entry.after) {
            case .task(let t)?: board.tasks[id: t.id] = nil
            case .routine(let r)?: board.routines[id: r.id] = nil
            case .memory(let m)?: board.memories[id: m.id] = nil
            case .date(let d)?: board.dates[id: d.id] = nil
            case .duty(let d)?: board.duties[id: d.id] = nil
            case .letter(let l)?: board.letters[id: l.id] = nil
            case .affair(let a)?: board.affairs[id: a.id] = nil
            case .person(let p)?: board.people[id: p.id] = nil
            case .list(let l)?: board.lists[id: l.id] = nil
            case .item(let list, let item, _, _)?:
                guard let index = board.lists.firstIndex(where: { $0.id == list }) else { return false }
                board.lists[index].items[id: item.id] = nil
            default: return false
            }
            return true
        }
        switch decode(entry.before) {
        case .task(let t)?: board.tasks[id: t.id] = t
        case .routine(let r)?: board.routines[id: r.id] = r
        case .memory(let m)?: board.memories[id: m.id] = m
        case .date(let d)?: board.dates[id: d.id] = d
        case .duty(let d)?: board.duties[id: d.id] = d
        case .letter(let l)?: board.letters[id: l.id] = l
        case .affair(let a)?: board.affairs[id: a.id] = a
        case .person(let p)?: board.people[id: p.id] = p
        case .household(let h)?: board.household = h
        case .list(var l)?:
            if let current = board.lists.first(where: { $0.id == l.id }) {
                l.items = current.items
            } else if l.items.isEmpty {
                // A deleted list: bring back the items removed together with it.
                l.items = board.history
                    .filter { $0.kind == .removed && abs($0.at.timeIntervalSince(entry.at)) < 10 }
                    .compactMap { other -> (Double, ListItem)? in
                        guard case .item(let list, let item, let position, _)? = decode(other.before), list == l.id
                        else { return nil }
                        return (position, item)
                    }
                    .sorted { $0.0 < $1.0 }.map(\.1)
            }
            board.lists[id: l.id] = l
        case .item(let list, let item, _, _)?:
            guard let index = board.lists.firstIndex(where: { $0.id == list }) else { return false }
            board.lists[index].items[id: item.id] = item
        default: return false
        }
        return true
    }
}
