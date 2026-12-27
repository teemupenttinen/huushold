import CryptoKit
import Foundation

/// A day that needs something done before it, such as a birthday or the car inspection.
struct KeyDate: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case birthday, inspection, insurance, passport, holiday, other
        var id: String { rawValue }
    }

    var id = UUID()
    var title: String
    var kind: Kind = .birthday
    /// "2027-01-14". The same day in every time zone, and one value when two phones' changes are merged.
    var day: String
    /// Comes round again after this many years. Zero is once.
    var years = 1
    /// How many days before it's brought up.
    var lead = Kind.birthday.lead
    /// Good to know when acting on it, such as sizes and wishes.
    var notes = ""
    var personal = false
    var added = Date()
    /// The occurrence someone said needs nothing.
    var skipped: String? = nil

    var date: Date {
        get { Day.date(day) ?? .distantPast }
        set { day = Day.text(newValue) }
    }

    /// This occurrence or the next, today included. Nil once a single one is past.
    func next(from now: Date = .now) -> Date? {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        guard let first = Day.date(day) else { return nil }
        guard years > 0 else { return first >= today ? first : nil }
        var turn = 0
        var date = first
        while date < today {
            turn += years
            guard let later = calendar.date(byAdding: .year, value: turn, to: first) else { return nil }
            date = later
        }
        return date
    }

    /// The age at an occurrence, when the day was saved with the year of birth.
    func turns(on date: Date) -> Int? {
        let calendar = Day.calendar
        guard kind == .birthday, let first = Day.date(day), calendar.component(.year, from: first) < calendar.component(.year, from: added)
        else { return nil }
        return calendar.dateComponents([.year], from: first, to: date).year
    }

    /// The editor previews the same occurrence Home will consider, even for an unsaved date.
    func occurrence(from now: Date) -> Coming? {
        guard !personal, let next = next(from: now) else { return nil }
        return Coming(
            key: "date|\(id)|\(Day.text(next))", source: .date(id), kind: kind, title: title, date: next,
            lead: lead, turns: turns(on: next), notes: notes, skipped: skipped == Day.text(next))
    }
}

/// Whole days as text.
enum Day {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
    static func text(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    static func date(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
            Self.text(date) == text
        else { return nil }
        return date
    }
    static func between(_ start: Date, _ end: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }
}

extension KeyDate.Kind {
    var name: String {
        switch self {
        case .birthday: String(localized: "Birthday")
        case .inspection: String(localized: "Car inspection")
        case .insurance: String(localized: "Insurance")
        case .passport: String(localized: "Passport or ID")
        case .holiday: String(localized: "School holiday")
        case .other: String(localized: "Something else")
        }
    }
    var icon: String {
        switch self {
        case .birthday: "gift"
        case .inspection: "car"
        case .insurance: "umbrella"
        case .passport: "person.text.rectangle"
        case .holiday: "backpack"
        case .other: "calendar"
        }
    }
    var example: String {
        switch self {
        case .birthday: String(localized: "Ella’s birthday")
        case .inspection: String(localized: "Car inspection")
        case .insurance: String(localized: "Home insurance")
        case .passport: String(localized: "Ella’s passport")
        case .holiday: String(localized: "Winter holiday")
        case .other: String(localized: "What is it?")
        }
    }
    /// Days before it's brought up.
    var lead: Int {
        switch self {
        case .birthday: 21
        case .inspection, .insurance: 30
        case .passport: 90
        case .holiday: 42
        case .other: 14
        }
    }
    /// Days before by which what it takes should be done.
    var margin: Int {
        switch self {
        case .birthday: 4
        case .inspection, .insurance, .other: 7
        case .passport: 45
        case .holiday: 21
        }
    }
    var years: Int {
        switch self {
        case .birthday, .inspection, .insurance: 1
        case .passport: 5
        case .holiday, .other: 0
        }
    }
    /// How it's written in calendars and memories, in English, Finnish and Swedish.
    fileprivate var pattern: String? {
        switch self {
        case .birthday: #"\b(?:birthdays?|b-?day|born|synttär\w*|syntymäpäiv\w*|syntynyt|täyttää\s+(?:vuosia|\d+)|födelsedag\w*)\b"#
        case .inspection: #"\b(?:(?:car|vehicle|mot) (?:inspection|test)|inspection|\w*katsastu\w*|besiktning\w*)\b"#
        case .insurance: #"\b(?:\w*insurance|\w*vakuutu\w*|\w*försäkring\w*)\b"#
        case .passport: #"\b(?:passports?|passi(?:n|t|en)?|id card|identity card|henkilökor\w*|driving licen[cs]e|driver’?s licen[cs]e|ajokor\w*|pass(?:et)?)\b"#
        case .holiday: #"\b(?:school (?:holidays?|break)|half[- ]term|(?:winter|autumn|spring|summer|ski|christmas) (?:holidays?|break)|\w*loma|\w*lov(?:et)?)\b"#
        case .other: nil
        }
    }
    func matches(_ text: String) -> Bool {
        pattern.map { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil } ?? false
    }
    static func named(in text: String) -> Self? { allCases.first { $0.matches(text) } }

    /// Whether a task looks like it takes care of one of these.
    func takenCareOf(by task: String) -> Bool {
        if self == .birthday, task.range(of: #"\b(?:gifts?|presents?|\w*lahja\w*|present\w*)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return matches(task)
    }
}

/// A day ahead that may need something: one the household saved, or one found in the calendar or a memory.
struct Coming: Equatable, Identifiable {
    enum Source: Hashable { case date(UUID), memory(UUID), event(String) }
    var id: String { key }
    /// The same on both partners' phones, so that both taking it makes one task.
    var key: String
    var source: Source
    var kind: KeyDate.Kind
    var title: String
    var date: Date
    var lead: Int
    var turns: Int? = nil
    var notes = ""
    /// This person's own birthday isn't theirs to plan.
    var mine = false
    /// Someone said it needs nothing this time.
    var skipped = false

    /// The first eligible local day. Home can still defer a suggestion or omit a task already covered.
    var suggestionStart: Date? {
        guard lead >= 0 else { return nil }
        return Day.calendar.date(byAdding: .day, value: -lead, to: date)
    }

    func isTime(_ now: Date) -> Bool {
        guard !mine, !skipped, let start = suggestionStart else { return false }
        return Day.calendar.startOfDay(for: start) <= now
    }

    func isBirthday(of name: String) -> Bool {
        guard kind == .birthday else { return false }
        let name = name.trimmed.lowercased()
        return !name.isEmpty
            && title.lowercased().components(separatedBy: CharacterSet.letters.inverted).contains { $0 == name || $0 == name + "n" || $0 == name + "s" }
    }

    /// The words that tell one from another, without "birthday" or "passport".
    var words: [String] { Self.words(title, kind) }
    static func words(_ text: String, _ kind: KeyDate.Kind) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count > 2 && !kind.matches($0) && !["the", "täyttää", "vuosia", "vuotta"].contains($0) }
    }
    /// "Ella" and "Ellan" are the same person.
    static func share(_ one: [String], _ other: [String]) -> Bool {
        one.contains { a in other.contains { b in a == b || a.count > 3 && b.count > 3 && a.prefix(4) == b.prefix(4) } }
    }
}

@MainActor
enum Horizon {
    /// How far ahead the calendar is read.
    static let days = 120

    static func events(_ store: NestStore, now: Date = .now) -> [DayEvent] {
        let today = Day.calendar.startOfDay(for: now)
        return CalendarFeed.shared.events(
            from: today, to: Day.calendar.date(byAdding: .day, value: days, to: today)!, members: [store.me, store.partner],
            sample: store.demo)
    }

    /// Everything known ahead, soonest first, each once.
    static func all(_ store: NestStore, events: [DayEvent], now: Date = .now) -> [Coming] {
        let board = store.board
        let today = Day.calendar.startOfDay(for: now)
        var found = board.dates.compactMap { $0.occurrence(from: now) }
        for event in events where event.start >= today {
            guard let kind = KeyDate.Kind.named(in: event.title) else { continue }
            let day = Day.text(event.start)
            found.append(
                Coming(
                    key: "event|\(event.title.trimmed.lowercased())|\(day)", source: .event(event.id), kind: kind,
                    title: event.title.trimmed, date: Day.calendar.startOfDay(for: event.start), lead: kind.lead))
        }
        for memory in board.memories where !memory.personal {
            for sentence in SharedFinder.sentences(in: memory.text) {
                guard let kind = KeyDate.Kind.named(in: sentence), let (date, title) = day(in: sentence, kind: kind, now: now) else { continue }
                found.append(
                    Coming(
                        key: "memory|\(memory.id)|\(Day.text(date))", source: .memory(memory.id), kind: kind, title: title, date: date,
                        lead: kind.lead))
                break
            }
        }

        var kept: [Coming] = []
        for var item in found where !kept.contains(where: { same($0, item) }) {
            item.mine = item.isBirthday(of: store.me)
            kept.append(item)
        }
        return kept.sorted { ($0.date, $0.key) < ($1.date, $1.key) }
    }

    private static func same(_ a: Coming, _ b: Coming) -> Bool {
        a.kind == b.kind && a.date == b.date && (a.words.isEmpty || b.words.isEmpty || Coming.share(a.words, b.words))
    }

    /// The day a remembered fact names. A birthday comes round again; anything else must be ahead.
    private static func day(in sentence: String, kind: KeyDate.Kind, now: Date) -> (Date, String)? {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        let past = calendar.date(from: DateComponents(year: 1900, month: 1, day: 1))!
        guard let when = SharedFinder.date(in: sentence, now: kind == .birthday ? past : now) else { return nil }
        var date = calendar.startOfDay(for: when.start)
        if kind == .birthday {
            let once = KeyDate(title: "", day: Day.text(date))
            guard let next = once.next(from: now) else { return nil }
            date = next
        }
        guard date >= today else { return nil }
        var title = SharedFinder.heading(of: sentence, without: when.range) ?? sentence
        title = trimVerb(title)
        if kind == .birthday, !kind.matches(title) { title = String(localized: "\(title)’s birthday") }
        return (date, String(title.prefix(80)))
    }

    static func trimVerb(_ title: String) -> String {
        let short = title.replacingOccurrences(
            of: #"\s+(?:is|was|was born|born|expires?|renews?|is due|due|starts?|is valid|valid|is valid until|on|uusitaan|vanhenee|alkaa|on syntynyt|syntynyt|on voimassa|voimassa)$"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        ).trimmed
        return short.isEmpty ? title : short
    }

    /// Whether an open or just finished task already takes care of it.
    static func isCovered(_ item: Coming, among all: [Coming], in store: NestStore) -> Bool {
        if store.board.tasks[id: AheadSuggestion.taskID(item.key)] != nil { return true }
        let start = item.date.addingTimeInterval(-Double(item.lead + 14) * 86_400)
        let alone = all.filter { $0.kind == item.kind && !$0.mine }.count == 1
        return store.board.tasks.contains { task in
            guard task.completed.map({ $0 > start }) ?? true, item.kind.takenCareOf(by: task.title) else { return false }
            let words = Coming.words(task.title, item.kind)
            return item.words.isEmpty || Coming.share(item.words, words) || (item.kind != .birthday && alone)
        }
    }
}

/// Something to act on in good time, with the task one tap makes of it.
struct AheadSuggestion: Codable, Equatable, Identifiable {
    /// The key of what it's about.
    var id: String
    var kind: KeyDate.Kind
    var title: String
    var date: Date
    /// What's coming and what's missing, as one would say it.
    var message: String
    var task: String
    var by: Date
    /// Whose it would naturally be, listed first.
    var owner: String? = nil
    var steps: [String] = []
    var notes = ""
    /// Where it was found, when it isn't one of the saved dates.
    var origin = ""
    var link: AgentLog.Link? = nil
    var ai = false
    /// Ready changes to choose from, in place of a new task. Optional so suggestions saved before these still load.
    var options: [[IdeaChange]]? = nil
    /// `by` has a time of its own, such as when to be somewhere.
    var timed: Bool? = nil
    /// The calendar event it's about, by title and day. When that's moved or gone, so is this.
    var event: String? = nil

    static func eventKey(_ event: DayEvent) -> String { "\(event.title.trimmed.lowercased())|\(Day.text(event.start))" }
    /// What it would do, in one line.
    var offer: String { options.map { $0.map { $0.map(\.summary).joined(separator: ", ") }.joined(separator: " or ") } ?? task }

    /// The same task on both phones, so that both tapping at once doesn't make two.
    static func taskID(_ key: String) -> UUID {
        let hash = Array(SHA256.hash(data: Data(("ahead|" + key).utf8)).prefix(16))
        return hash.withUnsafeBytes { NSUUID(uuidBytes: $0.bindMemory(to: UInt8.self).baseAddress!) as UUID }
    }

    static func distance(_ days: Int) -> String {
        switch days {
        case ...0: String(localized: "today")
        case 1: String(localized: "tomorrow")
        case ..<14: String(localized: "in \(days) days")
        case ..<60: String(localized: "in \((days + 3) / 7) weeks")
        default: String(localized: "in \((days + 15) / 30) months")
        }
    }

    /// The day by which it should be done: some time before, but never already gone.
    static func deadline(_ kind: KeyDate.Kind, _ date: Date, now: Date) -> Date {
        let calendar = Day.calendar
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let planned = calendar.date(byAdding: .day, value: -kind.margin, to: date) ?? date
        return min(max(planned, tomorrow), max(date, calendar.startOfDay(for: now)))
    }
}

extension AheadSuggestion {
    /// Worded on this iPhone, from the date alone.
    @MainActor init(_ item: Coming, store: NestStore, now: Date = .now) {
        let title = Horizon.trimVerb(item.title)
        let away = Self.distance(Day.between(now, item.date))
        // A Finnish iPhone names a contact's birthday "Ella täyttää vuosia".
        let finnish = item.kind == .birthday ? title.firstMatch(of: /^(.+?)\s+täyttää\s+(?:vuosia|(\d+))\b/.ignoresCase()) : nil
        let turns = item.turns ?? finnish?.2.flatMap { Int($0) }
        let person = finnish.map { String($0.1) } ?? title.replacingOccurrences(of: #"(?:’s|'s)?\s+(?:\d+\w*\s+)?birthday$"#, with: "", options: [.regularExpression, .caseInsensitive])
        let named = item.kind == .birthday && person != title && !person.isEmpty
        let (message, task): (String, String) =
            switch item.kind {
            case .birthday:
                (
                    named && turns != nil
                        ? String(localized: "\(person) turns \(turns!) \(away). There’s no task for a gift yet.")
                        : finnish != nil
                            ? String(localized: "\(person) has a birthday \(away). There’s no task for a gift yet.")
                            : String(localized: "\(title) is \(away). There’s no task for a gift yet."),
                    named ? String(localized: "Figure out a gift for \(person)") : String(localized: "Figure out a gift: \(title)")
                )
            case .inspection: (String(localized: "\(title) is due \(away). Nobody has booked it yet."), String(localized: "Book: \(title)"))
            case .insurance: (String(localized: "\(title) renews \(away). There’s still time to compare prices."), String(localized: "Compare prices: \(title)"))
            case .passport: (String(localized: "\(title) expires \(away). A new one can take weeks."), String(localized: "Renew: \(title)"))
            case .holiday: (String(localized: "\(title) starts \(away). Nobody has a plan for it yet."), String(localized: "Plan: \(title)"))
            case .other: (String(localized: "\(title) is \(away). Is there something to do first?"), String(localized: "Prepare for \(title)"))
            }
        self.init(
            id: item.key, kind: item.kind, title: item.title, date: item.date, message: message, task: task,
            by: Self.deadline(item.kind, item.date, now: now), owner: nil, notes: item.notes)
        place(item)
    }

    /// Where it was found.
    mutating func place(_ item: Coming) {
        switch item.source {
        case .date(let id): link = AgentLog.Link(kind: .date, id: id)
        case .memory(let id): (origin, link) = (String(localized: "From a memory"), AgentLog.Link(kind: .memory, id: id))
        case .event: origin = String(localized: "From your calendar")
        }
    }
}
