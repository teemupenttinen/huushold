import Foundation

/// What Siri says and does for Huushold, on the iPhone or through a HomePod. Anyone in the
/// room can hear the answers, so only household items are used, never private ones.
@MainActor
enum SpokenActions {
    struct Problem: LocalizedError, CustomLocalizedStringResourceConvertible {
        var text: String
        var errorDescription: String? { text }
        var localizedStringResource: LocalizedStringResource { "\(text)" }
    }

    static func ready(_ store: NestStore) throws {
        guard store.started else { throw Problem(text: String(localized: "Open Huushold on your iPhone and set up your household first.")) }
        guard !store.isDisplay else { throw Problem(text: String(localized: "This phone is the home’s display. Use your own phone for this.")) }
    }

    // MARK: Reminders

    static func addReminder(_ title: String, at due: Date, store: NestStore) throws -> NestTask {
        try ready(store)
        let task = NestTask(title: title, owner: store.me, due: due)
        store.board.tasks.insert(task, at: 0)
        // A failed save puts the board back as it was.
        guard store.board.tasks[id: task.id] != nil else { throw Problem(text: String(localized: "Huushold couldn’t save the reminder.")) }
        return task
    }

    static func confirmation(_ title: String, at due: Date, enabled: Bool, allowed: Bool, asked: Bool, now: Date = .now) -> String {
        let saved = String(localized: "Saved: \(title), \(when(due, now: now)).")
        if !enabled { return saved + String(localized: " Reminder alerts are turned off in Huushold, so your iPhone won’t alert you.") }
        if !asked { return saved + String(localized: " Open Huushold once and allow notifications to get the alert.") }
        if !allowed { return saved + String(localized: " Notifications are off for Huushold, so turn them on in Settings to get the alert.") }
        return saved
    }

    static func when(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        let time = date.formatted(.dateTime.hour().minute())
        switch days {
        case 0: return String(localized: "today at \(time)")
        case 1: return String(localized: "tomorrow at \(time)")
        case 2...6: return String(localized: "on \(date.formatted(.dateTime.weekday(.wide))) at \(time)")
        default:
            let day = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return String(localized: "spoken.date", defaultValue: "on \(day) at \(time)")
        }
    }

    // MARK: Lists

    /// The household lists you can add to by voice, groceries and pinned lists first.
    static func lists(_ store: NestStore) -> [NestList] {
        guard store.started else { return [] }
        func rank(_ list: NestList) -> Int { list.kind == .groceries ? 0 : list.pinned ? 1 : 2 }
        return store.board.openLists
            .filter { !$0.personal && [.checklist, .groceries, .packing].contains($0.kind) }
            .enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    static func add(_ spoken: String, to id: UUID, store: NestStore) throws -> String {
        try ready(store)
        guard var list = lists(store).first(where: { $0.id == id }) else {
            throw Problem(text: String(localized: "That note isn’t in Huushold any more."))
        }
        let titles = items(in: spoken, kind: list.kind)
        guard !titles.isEmpty else { throw Problem(text: String(localized: "I didn’t catch what to add.")) }
        for title in titles { ListPlanning.append(ListItem(title: title), to: &list.items, kind: list.kind) }
        store.board.lists[id: id] = list
        guard store.board.lists[id: id] == list else { throw Problem(text: String(localized: "Huushold couldn’t save the note.")) }
        return String(localized: "Added \(titles.formatted(.list(type: .and))) to \(list.title).")
    }

    /// "Milk, eggs and coffee" is three things. On a checklist "wrap and label the gifts"
    /// is one, so there "and" only separates after a comma.
    static func items(in spoken: String, kind: ListKind) -> [String] {
        var text = spoken.trimmed
        text = text.replacingOccurrences(of: #"^(?:please\s+)?(?:add|lisää)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        var separator = #"\s*[,;\n]\s*(?:(?:and|ja)\s+)?"#
        if kind != .checklist || text.contains(",") { separator += #"|\s+(?:and|ja)\s+|\s+&\s+"# }
        return text.replacingOccurrences(of: separator, with: "\n", options: [.regularExpression, .caseInsensitive])
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: " .!?")) }
            .filter { !$0.isEmpty }.map(\.sentenceCased)
    }

    // MARK: Today

    static func today(_ store: NestStore, now: Date = .now, limit: Int = 6) throws -> String {
        try ready(store)
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: start)!
        func whose(_ owner: String) -> String { owner == store.me ? "" : String(localized: ", for \(owner)") }
        let open = store.board.tasks.filter { !$0.personal && $0.completed == nil && ($0.due ?? .distantFuture) < tomorrow }
            .sorted { $0.due! < $1.due! }
        let late = open.filter { $0.due! < start }.map { String(localized: "\($0.title)\(whose($0.owner)), overdue") }
        let due = open.filter { $0.due! >= start }.map { task in
            let time = task.due == start ? "" : String(localized: " at \(task.due!.formatted(.dateTime.hour().minute()))")
            return "\(task.title)\(time)\(whose(task.owner))"
        }
        let chores = store.board.routines.filter(\.due).map { "\($0.title)\(whose($0.owner))" }
        let all = late + due + chores
        guard !all.isEmpty else { return String(localized: "Nothing is due today.") }
        var text = (all.count == 1 ? String(localized: "1 thing for today.") : String(localized: "\(all.count) things for today.")) + " " + all.prefix(limit).joined(separator: ". ") + "."
        if all.count > limit { text += " " + String(localized: "And \(all.count - limit) more in Huushold.") }
        return text
    }
}

/// Splits "take the cake out at six" into what and when. The system's date detector
/// handles most phrases, but not a bare hour or "in 20 minutes", so those come first.
enum SpokenReminder {
    static func parse(_ spoken: String, now: Date = .now) -> (title: String, due: Date?) {
        let text = spoken.trimmed.replacingOccurrences(
            of: #"^(?:please\s+)?(?:remind (?:me|us)\s+)?(?:to\s+)?(?:muistuta (?:minua|meitä)?\s*)?"#, with: "", options: [.regularExpression, .caseInsensitive])
        if let (range, due) = relative(text, now: now) { return (title(text, without: range), due) }
        if let found = finnish(text, now: now) { return (title(text, without: found.range), found.due) }
        let digits = numbered(text)
        if let (range, due) = detected(digits, now: now) { return (title(digits, without: range), due) }
        if let (range, due) = bareHour(digits, now: now) { return (title(digits, without: range), due) }
        return (text.trimmingCharacters(in: .punctuationCharacters).sentenceCased, nil)
    }

    private static let numbers = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty-five": 45, "fifty": 50,
        "a": 1, "an": 1, "a couple of": 2,
    ]
    private static let numberPattern = numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|")

    private static func groups(_ pattern: String, in text: String) -> (range: NSRange, groups: [String])? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
        else { return nil }
        let parts = (1..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : (text as NSString).substring(with: range).lowercased()
        }
        return (match.range, parts)
    }

    /// "in 20 minutes", "in half an hour", "in an hour and a half", "in two days".
    private static func relative(_ text: String, now: Date) -> (NSRange, Date)? {
        if let half = groups(#"\bin\s+half\s+an?\s+hour\b"#, in: text) {
            return (half.range, now.addingTimeInterval(1800))
        }
        guard
            let found = groups(
                #"\bin\s+(\d{1,3}|\#(numberPattern))\s+(minute|min|hour|day|week)s?\b(\s+and\s+a\s+half\b)?"#, in: text),
            let count = Int(found.groups[0]) ?? numbers[found.groups[0]]
        else { return nil }
        let half = found.groups[2].isEmpty ? 0 : 0.5
        switch found.groups[1] {
        case "hour": return (found.range, now.addingTimeInterval((Double(count) + half) * 3600))
        case "day", "week":
            let days = found.groups[1] == "week" ? count * 7 : count
            return Calendar.current.date(byAdding: .day, value: days, to: now).map { (found.range, $0) }
        default: return (found.range, now.addingTimeInterval((Double(count) + half) * 60))
        }
    }

    private static let finnishNumbers = [
        "yhden": 1, "kahden": 2, "kolmen": 3, "neljän": 4, "viiden": 5, "kuuden": 6, "seitsemän": 7, "kahdeksan": 8, "yhdeksän": 9,
        "kymmenen": 10, "viidentoista": 15, "kahdenkymmenen": 20, "puolen": 0.5,
    ]
    private static let finnishHours = [
        "yksi", "kaksi", "kolme", "neljä", "viisi", "kuusi", "seitsemän", "kahdeksan", "yhdeksän", "kymmenen", "yksitoista", "kaksitoista",
    ]
    private static let finnishDays = ["sunnuntaina", "maanantaina", "tiistaina", "keskiviikkona", "torstaina", "perjantaina", "lauantaina"]

    /// "20 minuutin päästä", "huomenna kello 18", "perjantaina klo 9.30", "kello kuusi", "huomenna".
    static func finnish(_ text: String, now: Date) -> (range: NSRange, due: Date, timed: Bool)? {
        let calendar = Calendar.current
        let words = finnishNumbers.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        if let found = groups(#"\b(?:(\d{1,3}|\#(words))\s+)?(minuutin|tunnin|päivän|viikon)\s+(?:päästä|kuluttua)\b"#, in: text) {
            let count = Double(found.groups[0]) ?? finnishNumbers[found.groups[0]] ?? 1
            switch found.groups[1] {
            case "minuutin": return (found.range, now.addingTimeInterval(count * 60), true)
            case "tunnin": return (found.range, now.addingTimeInterval(count * 3600), true)
            default:
                let days = Int(count) * (found.groups[1] == "viikon" ? 7 : 1)
                return calendar.date(byAdding: .day, value: days, to: now).map { (found.range, $0, false) }
            }
        }
        let day = #"(tänään|huomenna|ylihuomenna|\#(finnishDays.joined(separator: "|")))"#
        let time = #"(?:kello|klo)\s+(\d{1,2}|\#(finnishHours.joined(separator: "|")))(?:[.:](\d{2}))?"#
        guard let found = groups(#"\b(?:\#(day)(?:\s+\#(time))?|\#(time))\b"#, in: text) else { return nil }
        let clock = found.groups[1].isEmpty ? (found.groups[3], found.groups[4]) : (found.groups[1], found.groups[2])
        let hour = Int(clock.0) ?? finnishHours.firstIndex(of: clock.0).map { $0 + 1 }
        let minute = Int(clock.1) ?? 0
        guard !found.groups[0].isEmpty else {
            return hour.flatMap { upcoming($0, minute, now: now) }.map { (found.range, $0, true) }
        }
        let away: Int
        switch found.groups[0] {
        case "tänään": away = 0
        case "huomenna": away = 1
        case "ylihuomenna": away = 2
        default:
            let wanted = finnishDays.firstIndex(of: found.groups[0])! + 1
            away = (wanted - calendar.component(.weekday, from: now) + 6) % 7 + 1
        }
        // Without a time it's nine in the morning, as elsewhere.
        guard (hour ?? 9) < 24, minute < 60, let date = calendar.date(byAdding: .day, value: away, to: now),
            let due = calendar.date(bySettingHour: hour ?? 9, minute: minute, second: 0, of: date), due > now
        else { return nil }
        return (found.range, due, hour != nil)
    }

    /// "Imurointi lauantaisin kello kymmenen" or "vacuum every Saturday at 10": what, on which weekdays, and the minute of the day.
    /// Nil for anything else, such as a question or one day only.
    static func routine(_ spoken: String) -> (title: String, days: [Int], remind: Int?)? {
        let text = spoken.trimmed.replacingOccurrences(
            of: #"^(?:please\s+)?(?:add|lisää)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard !text.contains("?"), groups(#"^(what|when|who|which|how|do|does|is|are|mitä|mikä|mitkä|milloin|koska|kuka|ketkä|montako|onko)\b"#, in: text) == nil
        else { return nil }
        let finnish = ["maanantai", "tiistai", "keskiviikko", "torstai", "perjantai", "lauantai", "sunnuntai"]
        let english = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        let (fi, en) = (finnish.joined(separator: "|"), english.joined(separator: "|"))
        let name = #"(?:(?:\#(fi))(?:sin|isin)|(?:\#(en))s)"#
        let every = #"(?:(?:joka|every)\s+(?:\#(fi)|\#(en))(?:\s+(?:ja|and)\s+(?:\#(fi)|\#(en)))*)"#
        guard let when = groups(#"\b(?:on\s+)?(\#(name)(?:(?:\s*,\s*|\s+(?:ja|and)\s+)\#(name))*|\#(every))\b"#, in: text) else { return nil }
        let days = (0..<7).filter { when.groups[0].contains(finnish[$0]) || when.groups[0].contains(english[$0]) }
        var rest = (text as NSString).replacingCharacters(in: when.range, with: " ")
        var remind: Int?
        let hours = finnishHours + ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        if let clock = groups(#"\b(?:kello|klo|at)\s+(\d{1,2}|\#(hours.sorted { $0.count > $1.count }.joined(separator: "|")))(?:[.:](\d{2}))?(?:\s*([ap])\.?m\b\.?)?"#, in: rest) {
            let word = hours.firstIndex(of: clock.groups[0]).map { $0 % 12 + 1 }
            guard var hour = word ?? Int(clock.groups[0]), hour < 24, let minute = clock.groups[1].isEmpty ? 0 : Int(clock.groups[1]), minute < 60 else { return nil }
            if clock.groups[2] == "p", hour < 12 { hour += 12 } else if clock.groups[2] == "a", hour == 12 { hour = 0 }
            // A chore said to be at six, without more, is for the evening.
            if word != nil, clock.groups[2].isEmpty, hour < 7 { hour += 12 }
            remind = hour * 60 + minute
            rest = (rest as NSString).replacingCharacters(in: clock.range, with: " ")
        }
        let title = rest.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.!")).sentenceCased
        return title.isEmpty ? nil : (title, days, remind)
    }

    /// "at six" → "at 6" and "at half past six" → "at 6:30", which the detector reads after a day.
    private static func numbered(_ text: String) -> String {
        var result = text
        while let half = groups(#"\bat\s+(half|quarter)\s+past\s+(\d{1,2}|\#(numberPattern))\b"#, in: result),
            let hour = Int(half.groups[1]) ?? numbers[half.groups[1]]
        {
            result = (result as NSString).replacingCharacters(
                in: half.range, with: "at \(hour):\(half.groups[0] == "half" ? "30" : "15")")
        }
        while let word = groups(#"\bat\s+(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\b"#, in: result),
            let hour = numbers[word.groups[0]]
        {
            result = (result as NSString).replacingCharacters(in: word.range, with: "at \(hour)")
        }
        return result
    }

    private static func detected(_ text: String, now: Date) -> (NSRange, Date)? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let source = text as NSString
        let calendar = Calendar.current
        for match in detector.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            // "Tickets for Sunday" says what the tickets are for, not when to be reminded.
            if source.substring(to: match.range.location).lowercased().hasSuffix("for ") { continue }
            guard var date = match.date else { continue }
            let phrase = source.substring(with: match.range).lowercased()
            // A bare "6:30" can be either half of the day; the next one is meant.
            if let clock = groups(#"^(?:at\s+)?(\d{1,2})[:.](\d{2})$"#, in: phrase),
                let hour = Int(clock.groups[0]), let minute = Int(clock.groups[1])
            {
                guard let next = upcoming(hour, minute, now: now) else { continue }
                return (match.range, next)
            }
            // The detector gives a day without a time as noon. Huushold uses nine in the morning.
            let timed = phrase.range(of: #"\d[:.]\d|\bat\b|noon|midday|morning|afternoon|evening|night|\d\s*[ap]\.?m"#, options: .regularExpression)
            if timed == nil, calendar.component(.hour, from: date) == 12 {
                date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
            }
            if date <= now {
                // "At 6 pm" said in the evening means tomorrow. A past day needs a question.
                guard phrase.range(of: #"^(?:at\s+)?\d{1,2}(?:[:.]\d{2})?\s*[ap]\.?m\.?$|^(?:at\s+)?noon$"#, options: .regularExpression) != nil,
                    let next = calendar.date(byAdding: .day, value: 1, to: date), next > now
                else { continue }
                date = next
            }
            return (match.range, date)
        }
        return nil
    }

    private static func bareHour(_ text: String, now: Date) -> (NSRange, Date)? {
        guard let found = groups(#"\bat\s+(\d{1,2})(?:[:.](\d{2}))?(?:\s+o['’]?clock)?(?=[\s.,!?]*$)"#, in: text),
            let hour = Int(found.groups[0]), let due = upcoming(hour, Int(found.groups[1]) ?? 0, now: now)
        else { return nil }
        return (found.range, due)
    }

    /// The next time the clock shows this. "Six" is morning or evening, whichever comes first.
    private static func upcoming(_ hour: Int, _ minute: Int, now: Date) -> Date? {
        guard hour < 24, minute < 60 else { return nil }
        let hours = (1...12).contains(hour) ? [hour % 12, hour % 12 + 12] : [hour]
        return hours.compactMap {
            Calendar.current.nextDate(
                after: now, matching: DateComponents(hour: $0, minute: minute, second: 0), matchingPolicy: .nextTime)
        }.min()
    }

    private static func title(_ text: String, without range: NSRange) -> String {
        let source = text as NSString
        let before = source.substring(to: range.location).replacingOccurrences(
            of: #"\s+(?:at|on|by)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        let after = source.substring(from: range.location + range.length).replacingOccurrences(
            of: #"^[\s,]*(?:to\s+)?"#, with: "", options: [.regularExpression, .caseInsensitive])
        return [before, after].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?")) }
            .filter { !$0.isEmpty }.joined(separator: " ").sentenceCased
    }
}

extension String {
    var sentenceCased: String { prefix(1).uppercased() + dropFirst() }
}
