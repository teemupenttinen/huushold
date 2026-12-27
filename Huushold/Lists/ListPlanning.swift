import Foundation

extension ListKind {
    var nestName: String {
        switch self {
        case .checklist: String(localized: "Note")
        case .packing: String(localized: "Packing list")
        case .schedule: String(localized: "Schedule")
        case .template: String(localized: "Template")
        case .groceries: String(localized: "Groceries")
        }
    }

    var nestIcon: String {
        switch self {
        case .checklist: "checklist"
        case .packing: "suitcase"
        case .schedule: "calendar"
        case .template: "square.on.square"
        case .groceries: "basket"
        }
    }
}

extension NestList {
    var checkedCount: Int { items.filter(\.checked).count }
    var listSubtitle: String {
        if archived != nil { return String(localized: "Archived") }
        if personal { return String(localized: "Private") }
        switch kind {
        case .schedule:
            let days = Set(items.map(\.section).filter { !$0.isEmpty }).count
            return days == 0 ? String(localized: "Schedule") : days == 1 ? String(localized: "1 day") : String(localized: "\(days) days")
        case .packing, .groceries: return String(localized: "\(remaining) left")
        case .template: return String(localized: "\(items.count) items")
        case .checklist: return checks.isEmpty ? "" : String(localized: "\(checkedCount) of \(checks.count)")
        }
    }
}

extension String {
    var listTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var listKey: String {
        listTrimmed.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    fileprivate func listMatch(_ pattern: String) -> String? {
        guard let range = range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(self[range])
    }
}

/// Pure transformations keep the paste preview, templates and inline add field consistent.
enum ListPlanning {
    static func parse(_ body: String, kind: ListKind, section: String = "") -> [ListItem] {
        var group = section
        var entries = [ListItem]()
        for part in body.split(whereSeparator: \.isNewline) {
            var text = String(part).listTrimmed
            let marker = marker(of: text)
            text = String(text.dropFirst(marker.count)).listTrimmed
            guard !text.isEmpty else { continue }
            let day =
                kind == .schedule
                && text.listMatch(
                    #"^(?:mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)(?:\s+\d{1,2}\s+[a-z]{3,9})?$"#
                ) != nil
            if marker.isEmpty && (text.hasSuffix(":") || text.hasPrefix("# ") || day) {
                group = text.trimmingCharacters(in: CharacterSet(charactersIn: "# :"))
                continue
            }
            var detail = ""
            if kind == .schedule, let time = text.listMatch(#"^(?:[01]?\d|2[0-3]):[0-5]\d(?=\s)"#) {
                detail = time
                text = String(text.dropFirst(time.count)).listTrimmed
            }
            let checked = marker.listMatch(#"\[[xX]\]|☑|☒|◉|●|✓|✔|✅"#) != nil
            let item = ListItem(title: text, section: group, detail: detail, checked: checked)
            append(item, to: &entries, kind: kind)
        }
        return entries
    }

    /// The bullet, number or tick box a line starts with.
    private static func marker(of line: String) -> String {
        line.listMatch(#"^(?:[-*]\s+)?(?:\[[ xX]\]|☐|☑|☒|○|◯|◉|●|✓|✔|✅|▫|•|[-*] |[0-9]+[.)] )\s*"#) ?? ""
    }

    /// Shared text as a note with nothing left out: a list gets an entry for each line, and other text stays as text.
    static func note(from item: SharedItem, personal: Bool) -> NestList {
        var lines = item.text.components(separatedBy: .newlines).map(\.listTrimmed)
        lines = Array(lines.drop(while: \.isEmpty))
        let first = lines.first ?? ""
        let rest = Array(lines.dropFirst())
        var title = item.title.listTrimmed
        if title.isEmpty {
            title = String(first.dropFirst(marker(of: first).count)).trimmingCharacters(in: CharacterSet(charactersIn: "# :"))
            // The first line is only a title when it's set apart from the rest. Otherwise it's an entry too, so it stays.
            let next = rest.drop(while: \.isEmpty)
            let spaced = rest.first?.isEmpty == true && next.dropFirst().first?.isEmpty == false
            let marked = next.first.map { !marker(of: $0).isEmpty } ?? false
            if marker(of: first).isEmpty, !first.hasSuffix(":"), first.count <= 120, spaced || marked { lines = rest }
        } else if first == title, rest.contains(where: { !$0.isEmpty }) {
            lines = rest
        }
        let filled = lines.filter { !$0.isEmpty }
        let sentences = filled.count { $0.count > 80 || $0.hasSuffix(".") }
        let isList = filled.count { !marker(of: $0).isEmpty } > 1 || (filled.count > 2 && sentences * 3 < filled.count)
        var note = NestList(id: item.id, title: String(title.prefix(120)), personal: personal, useForSuggestions: !personal)
        if isList {
            let body = filled.joined(separator: "\n")
            note.items = parse(body, kind: .checklist)
            // Also the headings with nothing under them.
            var seen = Set<String>()
            let headings = filled.filter { marker(of: $0).isEmpty && ($0.hasSuffix(":") || $0.hasPrefix("# ")) }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# :")) }.filter { !$0.isEmpty && seen.insert($0).inserted }
            if !headings.isEmpty { note.sections = headings }
        } else if !filled.isEmpty {
            note.items = [.text(lines.joined(separator: "\n").listTrimmed)]
        }
        if let link = item.link.flatMap({ WebLink($0, title: item.title) }) { note.items.append(.link(link)) }
        return note
    }

    static func append(_ item: ListItem, to items: inout [ListItem], kind: ListKind) {
        guard kind == .groceries, item.isCheck else {
            items.append(item)
            return
        }
        var next = item
        let amount = next.title.listMatch(#"\s+\d{1,4}[x×]$"#)
        if let amount, next.detail.isEmpty {
            next.title = String(next.title.dropLast(amount.count)).listTrimmed
            next.detail = "\(amount.filter(\.isNumber))×"
        }
        if next.section.isEmpty {
            let categories = [
                (
                    String(localized: "Fresh produce"),
                    [
                        "apple", "orange", "banana", "salad", "spinach", "avocado", "onion", "potato", "tomato", "clementine",
                        "omena", "appelsiini", "banaani", "salaatti", "pinaatti", "sipuli", "peruna", "tomaatti", "klementiini",
                        "kurkku", "porkkana",
                    ]
                ),
                (String(localized: "Chilled"), ["egg", "milk", "butter", "cream", "cheese", "yogurt", "muna", "maito", "kerma", "juusto", "jogurtti", "jugurtti", "rahka"]),
                (String(localized: "Bakery"), ["bread", "bun", "loaf", "bagel", "leipä", "sämpylä", "pulla"]),
                (String(localized: "Pantry"), ["coffee", "oat", "rice", "flour", "sugar", "pasta", "kahvi", "kaura", "riisi", "jauho", "sokeri"]),
            ]
            next.section = categories.first { group in group.1.contains { next.title.listKey.contains($0) } }?.0 ?? ""
        }
        if let index = items.firstIndex(where: { $0.isCheck && !$0.checked && $0.title.listKey == next.title.listKey }),
            !next.checked, let a = count(items[index].detail), let b = count(next.detail)
        {
            items[index].detail = "\(a + b)×"
        } else {
            items.append(next)
        }
    }

    private static func count(_ detail: String) -> Int? {
        if detail.isEmpty { return 1 }
        guard detail.listMatch(#"^\d{1,7}[x×]?$"#) != nil else { return nil }
        return Int(detail.filter(\.isNumber))
    }

    static func scheduleName(_ name: String) -> String {
        guard let year = name.listMatch(#"\b20\d\d\b"#) else { return String(localized: "\(name) schedule") }
        return name.replacingOccurrences(of: year, with: String(localized: "schedule \(year)"))
    }

    private static let finnishMonths = [
        "tammi", "helmi", "maalis", "huhti", "touko", "kesä", "heinä", "elo", "syys", "loka", "marras", "joulu",
    ]

    /// Duplicate with fresh identities, remapping cross-list references within the copy only.
    static func copies(of sources: [NestList], keeping selected: Set<UUID>, title: String) -> [NestList] {
        let listIDs = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, UUID()) })
        // Only items that are actually copied get new IDs. A link to an item in a
        // list that isn't copied is dropped instead of pointing nowhere.
        let copied = Set(sources.flatMap { $0.items.map(\.id) }).intersection(selected)
        let itemIDs = Dictionary(uniqueKeysWithValues: copied.map { ($0, UUID()) })
        return sources.enumerated().map { index, original in
            var copy = original
            copy.id = listIDs[original.id]!
            copy.created = Date()
            copy.linkedID = original.linkedID.flatMap { listIDs[$0] }
            copy.title = index == 0 ? title : String(localized: "\(original.title) copy")
            if copy.kind == .template { copy.kind = .checklist }
            copy.pinned = false
            copy.archived = nil
            copy.items = original.items.compactMap { row in
                guard let newID = itemIDs[row.id] else { return nil }
                var item = row
                item.id = newID
                item.checked = false
                item.linkedItemID = row.linkedItemID.flatMap { itemIDs[$0] }
                item.source = ""
                return item
            }
            return copy
        }
    }

    static func matches(day: String, item: ListItem) -> Bool {
        guard let value = date(in: day) else { return false }
        return date(in: item.detail) == value
    }

    /// A day to compare by: "24 dec", or "24.12" for "24.12." and "24. joulukuuta".
    private static func date(in text: String) -> String? {
        if let english = text.listKey.listMatch(#"\b\d{1,2}\s+[a-z]{3}"#) { return english }
        if let numbers = text.listKey.listMatch(#"\b\d{1,2}\.\s?\d{1,2}(?=\.)"#) { return numbers.replacingOccurrences(of: " ", with: "") }
        guard let words = text.listKey.listMatch(#"\b\d{1,2}\.\s?[a-zä]+(?=kuuta)"#) else { return nil }
        let parts = words.components(separatedBy: ".")
        return finnishMonths.firstIndex(of: parts[1].trimmed).map { "\(parts[0]).\($0 + 1)" }
    }

    static func time(in detail: String) -> String {
        detail.listMatch(#"\b(?:[01]?\d|2[0-3]):[0-5]\d\b"#) ?? detail.listMatch(#"(?<=klo )(?:[01]?\d|2[0-3])(?:\.[0-5]\d)?\b"#) ?? ""
    }

    static func repeatedItem(in lists: [NestList], memories: [Memory], subject: UUID? = nil, excluded: Set<String> = [])
        -> Memory?
    {
        let active = lists.filter { $0.kind == .packing && !$0.personal && $0.useForSuggestions }
        for list in active where subject == nil || subject == list.id {
            for item in list.checks where !item.title.listKey.isEmpty && !excluded.contains(item.id.uuidString) {
                guard !memories.contains(where: { !$0.personal && $0.text.listKey.contains(item.title.listKey) }),
                    let other = active.first(where: {
                        $0.id != list.id
                            && $0.checks.contains {
                                $0.title.listKey == item.title.listKey && !excluded.contains($0.id.uuidString)
                            }
                    })
                else { continue }
                return Memory(
                    id: item.id, text: String(localized: "Pack \(item.title) for overnight trips."),
                    source: String(localized: "\(list.title) and \(other.title)"))
            }
        }
        return nil
    }

    static func packingItem(from memory: Memory) -> String? {
        guard !memory.personal, ["pack ", "pakkaa "].contains(where: memory.text.listKey.hasPrefix) else { return nil }
        let name = memory.text
            .replacingOccurrences(of: #"(?i)^(?:pack\s+(?:the\s+)?|pakkaa\s+)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+(?:for|on|when|kun)\s+.*$|\s+\S*matk\w*$|:.*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .punctuationCharacters).listTrimmed
        guard let first = name.first, name.count <= 80 else { return nil }
        return first.uppercased() + name.dropFirst()
    }
}
