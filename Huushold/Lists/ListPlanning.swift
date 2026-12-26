import Foundation

extension ListKind {
    var nestName: String {
        switch self {
        case .checklist: "Note"
        case .packing: "Packing list"
        case .schedule: "Schedule"
        case .template: "Template"
        case .groceries: "Groceries"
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
    var isChristmas: Bool { title.localizedCaseInsensitiveContains("christmas") }
    var listSubtitle: String {
        if archived != nil { return "Archived" }
        if personal { return "Private" }
        switch kind {
        case .schedule:
            let days = Set(items.map(\.section).filter { !$0.isEmpty }).count
            return days == 0 ? "Schedule" : "\(days) \(days == 1 ? "day" : "days")"
        case .packing, .groceries: return "\(remaining) left"
        case .template: return "\(items.count) items"
        case .checklist: return checks.isEmpty ? "" : "\(checkedCount) of \(checks.count)"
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
            let marker =
                text.listMatch(#"^(?:[-*]\s+)?(?:\[[ xX]\]|☐|☑|☒|○|◯|◉|●|✓|✔|✅|▫|•|[-*] |[0-9]+[.)] )\s*"#) ?? ""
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
                    "Fresh produce",
                    [
                        "apple", "orange", "banana", "salad", "spinach", "avocado", "onion", "potato", "tomato",
                        "clementine",
                    ]
                ),
                ("Chilled", ["egg", "milk", "butter", "cream", "cheese", "yogurt"]),
                ("Bakery", ["bread", "bun", "loaf", "bagel"]),
                ("Pantry", ["coffee", "oat", "rice", "flour", "sugar", "pasta"]),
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

    static func nextYear(_ name: String) -> Int? {
        guard let value = name.listMatch(#"\b20\d\d\b"#), let year = Int(value) else { return nil }
        return year + 1
    }

    static func scheduleName(_ name: String) -> String {
        guard let year = nextYear(name) else { return "\(name) schedule" }
        return name.replacingOccurrences(of: "\(year - 1)", with: "schedule \(year - 1)")
    }

    /// Move dates one year on: keep the day and month, recalculate the weekday.
    /// `year` is the year of the copy. A date in the original belongs to the
    /// year before or to `year` itself (a Christmas list runs into January), so
    /// its own weekday tells which one, and the copy moves it one year on.
    static func redated(_ text: String, year: Int?) -> String {
        guard let year else { return text }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let weekdayNames = formatter.weekdaySymbols.map { $0.lowercased() }
        let monthNames = formatter.monthSymbols.map { $0.lowercased() }

        var result = text
        let pattern = #"\b(mon|tue|wed|thu|fri|sat|sun)[a-z]*\.?\s+(\d{1,2})\s+([a-z]{3,9})\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let source = text as NSString
        // Replace from the end so earlier ranges stay valid.
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            let weekdayToken = source.substring(with: match.range(at: 0)).split(whereSeparator: \.isWhitespace)[0]
            let day = source.substring(with: match.range(at: 2))
            let monthToken = source.substring(with: match.range(at: 3))
            guard let month = monthNames.firstIndex(where: { $0.hasPrefix(monthToken.prefix(3).lowercased()) }),
                let dayNumber = Int(day)
            else { continue }
            let oldWeekday = String(weekdayToken.prefix(3)).lowercased()
            func date(_ y: Int) -> Date? {
                let parts = DateComponents(year: y, month: month + 1, day: dayNumber)
                guard parts.isValidDate(in: calendar), let value = calendar.date(from: parts)
                else { return nil }
                return value
            }
            func weekday(_ value: Date) -> String {
                weekdayNames[calendar.component(.weekday, from: value) - 1]
            }
            let oldYear = [year - 1, year].first { y in date(y).map { weekday($0).hasPrefix(oldWeekday) } ?? false }
            // An unknown original year keeps the previous behaviour: the target year.
            guard let moved = date(oldYear.map { $0 + 1 } ?? year) else { continue }  // 29 Feb in a non-leap year
            let longWeekday = weekdayToken.trimmingCharacters(in: .punctuationCharacters).count > 3
            let longMonth = monthNames.contains(monthToken.lowercased())
            formatter.dateFormat = (longWeekday ? "EEEE" : "EEE") + " d " + (longMonth ? "MMMM" : "MMM")
            result = (result as NSString).replacingCharacters(in: match.range, with: formatter.string(from: moved))
        }
        // Plain years: both years a list can span move on by one ("1 Jan 2027" → "1 Jan 2028").
        if let years = try? NSRegularExpression(pattern: "\\b(\(year - 1)|\(year))\\b") {
            let current = result as NSString
            for match in years.matches(in: result, range: NSRange(location: 0, length: current.length)).reversed() {
                let value = Int(current.substring(with: match.range))! + 1
                result = (result as NSString).replacingCharacters(in: match.range, with: String(value))
            }
        }
        return result
    }

    /// Duplicate with fresh identities, remapping cross-list references within the copy only.
    static func copies(of sources: [NestList], keeping selected: Set<UUID>, title: String, year: Int?) -> [NestList] {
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
            copy.title =
                index == 0 ? title : (year == nil ? "\(original.title) copy" : redated(original.title, year: year))
            if copy.kind == .template { copy.kind = .checklist }
            copy.pinned = false
            copy.archived = nil
            copy.items = original.items.compactMap { row in
                guard let newID = itemIDs[row.id] else { return nil }
                var item = row
                item.id = newID
                item.checked = false
                item.linkedItemID = row.linkedItemID.flatMap { itemIDs[$0] }
                item.section = redated(row.section, year: year)
                item.detail = redated(row.detail, year: year)
                item.source = ""
                return item
            }
            return copy
        }
    }

    static func matches(day: String, item: ListItem) -> Bool {
        let pattern = #"\b\d{1,2}\s+[a-z]{3}"#
        guard let value = day.listKey.listMatch(pattern) else { return false }
        return item.detail.listKey.listMatch(pattern) == value
    }

    static func time(in detail: String) -> String {
        detail.listMatch(#"\b(?:[01]?\d|2[0-3]):[0-5]\d\b"#) ?? ""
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
                    id: item.id, text: "Pack \(item.title) for overnight trips.",
                    source: "\(list.title) and \(other.title)")
            }
        }
        return nil
    }

    static func packingItem(from memory: Memory) -> String? {
        guard !memory.personal, memory.text.listKey.hasPrefix("pack ") else { return nil }
        let name = memory.text
            .replacingOccurrences(of: #"(?i)^pack\s+(?:the\s+)?"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+(?:for|on|when)\s+.*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .punctuationCharacters).listTrimmed
        guard let first = name.first, name.count <= 80 else { return nil }
        return first.uppercased() + name.dropFirst()
    }
}
