import Foundation

/// One thing in a briefing, as it's read and as it's said.
struct BriefLine: Identifiable, Equatable {
    /// What it's about, so the same line stays the same when the home changes.
    var id: String
    /// An SF Symbol.
    var icon: String
    var title: String
    var text: String

    var spoken: String { text.isEmpty ? title : "\(title). \(text)" }
}

/// What the day holds, or tomorrow in the evening. Short enough for about a minute, and only what's true: nothing is
/// counted or hurried.
struct BriefingLines {
    var part: Briefing
    var board: Board
    var me: String
    var partner: String
    /// The events of the day it's about, all of it.
    var events: [DayEvent] = []
    /// Dates ahead, from `Horizon`.
    var coming: [Coming] = []
    var now = Date()

    /// The day it's about: today in the morning and tomorrow in the evening.
    var day: Date { Self.day(of: part, now: now) }

    static func day(of part: Briefing, now: Date) -> Date {
        let today = Day.calendar.startOfDay(for: now)
        return part == .morning ? today : Day.calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }

    @MainActor
    init(_ part: Briefing, in store: NestStore, now: Date = .now) {
        self.init(part: part, board: store.board, me: store.me, partner: store.partner, now: now)
        events = Self.events(on: day, in: store)
        coming = Horizon.all(store, events: [], now: now)
    }

    init(
        part: Briefing, board: Board, me: String, partner: String, events: [DayEvent] = [], coming: [Coming] = [], now: Date = .now
    ) {
        self.part = part
        self.board = board
        self.me = me
        self.partner = partner
        self.events = events
        self.coming = coming
        self.now = now
    }

    @MainActor
    static func events(on day: Date, in store: NestStore) -> [DayEvent] {
        let end = Day.calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return CalendarFeed.shared.events(from: day, to: end, members: [store.me, store.partner], sample: store.demo)
            .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    }

    var lines: [BriefLine] {
        var found = part == .evening ? [doneLine] : []
        found += eventLines
        let own: [BriefLine?] =
            part == .morning
            ? [listLine, waitingLine, cleaningLine, helpLine, doingLine, laundryLine] : [tonightLine, listLine, waitingLine, laundryLine]
        found += own.compactMap { $0 }
        found += dateLines
        guard !found.isEmpty else {
            return [
                BriefLine(
                    id: "calm", icon: "sun.max", title: String(localized: "A calm day"),
                    text: String(localized: "Nothing is waiting for you today."))
            ]
        }
        return Array(found.prefix(8))
    }

    /// How long it takes to hear, in whole minutes.
    static func minutes(_ lines: [BriefLine]) -> Int {
        let words = lines.reduce(0) { $0 + $1.spoken.split(separator: " ").count }
        return max(1, Int((Double(words) / 110).rounded()))
    }

    // MARK: The lines

    private var ahead: [DayEvent] { part == .morning ? events.filter { $0.end > now } : events }

    private var eventLines: [BriefLine] {
        ahead.prefix(4).map { event in
            var text = [Self.time(event), ListFormatter.localizedString(byJoining: event.members)]
                .filter { !$0.isEmpty }.joined(separator: ", ")
            if !text.isEmpty { text += "." }
            // In the evening it's with what's good to do tonight.
            if part == .morning, let things = Self.bring(event.notes) { text += " " + String(localized: "Bring: \(things).") }
            return BriefLine(id: "event-\(event.id)", icon: "calendar", title: event.title.trimmed, text: text.trimmed)
        }
    }

    /// This person's own, due by the day it's about.
    private var listLine: BriefLine? {
        let end = Day.calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let mine = undone.filter { task in
            guard task.owner == me, task.waiting == nil, let due = task.due else { return false }
            return due < end && (part == .morning || due >= day)
        }
        .sorted { ($0.due ?? end, $0.id.uuidString) < ($1.due ?? end, $1.id.uuidString) }
        guard !mine.isEmpty else { return nil }
        return BriefLine(
            id: "list", icon: "checkmark.circle", title: String(localized: "On your list"), text: Self.sentence(mine.map(\.title)))
    }

    private var waitingLine: BriefLine? {
        let first = undone.filter { $0.waiting != nil && $0.owner == me }.min { ($0.waiting ?? now) < ($1.waiting ?? now) }
        guard let waiting = first, let since = waiting.waiting else { return nil }
        let days = Day.between(since, now)
        let text: String =
            days < 1
            ? "\(waiting.title.trimmed)."
            : days == 1 ? String(localized: "\(waiting.title.trimmed): since yesterday.") : String(localized: "\(waiting.title.trimmed): \(days) days.")
        return BriefLine(id: "waiting", icon: "bubble.left", title: String(localized: "Waiting for a reply"), text: text)
    }

    /// One is enough, and the smallest one is the easiest to begin with.
    private var cleaningLine: BriefLine? {
        let due = board.routines.filter { $0.isDue(at: now) && $0.owner == me }
        guard let routine = due.min(by: { ($0.minutes, $0.title) < ($1.minutes, $1.title) }) else { return nil }
        return BriefLine(
            id: "cleaning", icon: "sparkles", title: String(localized: "One small thing"),
            text: "\(routine.title.trimmed), \(String(localized: "\(routine.minutes) min")).")
    }

    private var helpLine: BriefLine? {
        guard let task = theirs.first(where: { $0.help == .ask }) else { return nil }
        return BriefLine(
            id: "help", icon: "heart", title: String(localized: "\(partner) would like help"), text: "\(task.title.trimmed).")
    }

    private var doingLine: BriefLine? {
        let doing = theirs.filter { $0.doing == true && $0.help != .ask }
        guard !doing.isEmpty else { return nil }
        return BriefLine(
            id: "doing", icon: "person", title: String(localized: "\(partner) is on it"), text: Self.sentence(doing.map(\.title)))
    }

    private var laundryLine: BriefLine? {
        guard let laundry = board.laundry else { return nil }
        let text: String
        switch laundry.stage {
        case .washing:
            guard let ready = laundry.ready else { return nil }
            text =
                ready > now
                ? String(localized: "The machine is done at \(Self.clock(ready)).") : String(localized: "It’s ready to be hung up.")
        case .drying:
            let dry = laundry.hung?.addingTimeInterval(Double(laundry.dries) * 3600) ?? now
            text = dry > now ? String(localized: "It’s hanging to dry.") : String(localized: "It’s dry and ready to fold.")
        case .none:
            guard laundry.days.contains(Routine.weekday(of: day)) else { return nil }
            text = part == .morning ? String(localized: "Today is laundry day.") : String(localized: "Tomorrow is laundry day.")
        }
        return BriefLine(id: "laundry", icon: "tshirt", title: String(localized: "Laundry"), text: text)
    }

    private var dateLines: [BriefLine] {
        let soon = coming.filter { !$0.mine && !$0.skipped && $0.date >= day && Day.between(now, $0.date) <= 7 }
        return soon.prefix(2).map { date in
            BriefLine(
                id: "date-\(date.key)", icon: date.kind.icon, title: date.title.trimmed,
                text: "\(AheadSuggestion.distance(Day.between(now, date.date)).sentenceCased).")
        }
    }

    private var doneLine: BriefLine {
        let today = Day.calendar.startOfDay(for: now)
        let end = Day.calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let done = WeekDone.deeds(board, from: today, to: end).map(\.title)
        return BriefLine(
            id: "done", icon: "checkmark.circle", title: String(localized: "Today"),
            text: done.isEmpty
                ? String(localized: "It was an ordinary day, and that’s enough.")
                : String(localized: "You two got done: \(Self.sentence(done))"))
    }

    private var tonightLine: BriefLine? {
        let things = events.compactMap { Self.bring($0.notes) }
        guard !things.isEmpty else { return nil }
        return BriefLine(
            id: "tonight", icon: "backpack", title: String(localized: "Good to do tonight"),
            text: String(localized: "Set out for tomorrow: \(things.joined(separator: ", "))."))
    }

    private var undone: [NestTask] { board.tasks.filter { $0.completed == nil && !$0.personal } }
    private var theirs: [NestTask] { undone.filter { $0.owner == partner } }

    // MARK: Words

    /// At most three by name.
    static func sentence(_ titles: [String]) -> String {
        let named = titles.map(\.trimmed).filter { !$0.isEmpty }
        let text = named.prefix(3).joined(separator: ", ") + "."
        return named.count > 3 ? text + " " + String(localized: "And \(named.count - 3) more.") : text
    }

    static func clock(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }

    /// "At 17:00"
    private static func time(_ event: DayEvent) -> String {
        event.allDay ? String(localized: "All day") : String(localized: "At \(clock(event.start))")
    }

    /// What the event's notes say to take along, when they say it in so many words: "Bring: indoor shoes".
    static func bring(_ notes: String) -> String? {
        let words = ["bring along", "bring", "remember", "mukaan", "ota mukaan", "muista mukaan", "muista"]
        for line in notes.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let word = String(line[..<colon]).trimmed.lowercased()
            guard words.contains(word) else { continue }
            let things = String(line[line.index(after: colon)...]).trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
            if !things.isEmpty { return String(things.prefix(120)) }
        }
        return nil
    }

    /// The day in one line, for the lock screen. It's written days ahead, so it only says what is known by then.
    var notice: String {
        if let event = events.first(where: { !$0.allDay }) ?? events.first {
            let things = Self.bring(event.notes)
            let title = event.title.trimmed
            if event.allDay { return things.map { String(localized: "\(title). Bring: \($0).") } ?? "\(title)." }
            let time = Self.clock(event.start)
            return things.map { String(localized: "\(title) at \(time). Bring: \($0).") } ?? String(localized: "\(title) at \(time).")
        }
        if let listLine { return "\(listLine.title): \(listLine.text)" }
        return part == .morning
            ? String(localized: "Nothing in the calendar today.") : String(localized: "Nothing in the calendar tomorrow.")
    }
}

/// When a briefing comes, on this phone only.
extension Briefing {
    /// In minutes from midnight, until something else is chosen: 7:15 and 20:30.
    var usual: Int { self == .morning ? 435 : 1230 }
    var onKey: String { "briefing.\(rawValue).on" }
    var timeKey: String { "briefing.\(rawValue).at" }

    /// It doesn't come before it's been asked for.
    func isOn(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: onKey) }
    func time(_ defaults: UserDefaults = .standard) -> Int { defaults.object(forKey: timeKey) as? Int ?? usual }

    /// "7:15"
    static func clock(_ minutes: Int) -> String {
        BriefingLines.clock(Notice.moment(minutes, on: .now) ?? .now)
    }
}
