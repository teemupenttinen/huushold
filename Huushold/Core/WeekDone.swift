import Foundation

/// One thing done during a week: a task, or a routine on one day.
struct WeekDeed: Identifiable, Hashable {
    enum What: Hashable { case task(UUID), routine(UUID) }
    var what: What
    var at: Date
    var title: String
    /// An SF Symbol, for the window it lights.
    var icon: String
    /// Who did it. Both when it was done together, and empty when it isn't known.
    var who: [String]
    /// How long the cleaning takes. Nil for a task.
    var minutes: Int? = nil
    /// A task that doesn't come round again soon, so nobody has to remember it any more.
    var gone = false

    /// Monday 0 to Sunday 6.
    var day: Int { Routine.weekday(of: at) }
    var id: String {
        switch what {
        case .task(let id): "task-\(id.uuidString)"
        case .routine(let id): "routine-\(id.uuidString)-\(Day.text(at))"
        }
    }
}

/// A week from Monday to Sunday, whichever day the phone starts its week on. It's counted from what was done, any number
/// of days will do, and it never compares the two.
struct WeekDone: Identifiable, Equatable {
    /// How fresh the home would be at the end of the week without this week's cleaning, and how fresh it is with it.
    struct Fresh: Equatable {
        var without: Double
        var with: Double
    }

    var monday: Date
    var deeds: [WeekDeed]
    /// What the two kept of it.
    var kept: WeekRecord? = nil
    /// Nil when it can't be known from the history.
    var fresh: Fresh? = nil

    var id: String { Day.text(monday) }
    /// The days something got done.
    var lit: [Int] { Set(deeds.map(\.day) + (kept?.lit ?? [])).sorted() }
    var moment: String { (kept?.moment ?? "").trimmed }
    var number: Int { Self.number(of: monday) }
    var cleaned: [WeekDeed] { deeds.filter { $0.minutes != nil } }
    /// What nobody has to keep in mind any more.
    var gone: [WeekDeed] { deeds.filter(\.gone) }

    func deeds(on day: Int) -> [WeekDeed] { deeds.filter { $0.day == day } }
    func date(of day: Int) -> Date { Day.calendar.date(byAdding: .day, value: day, to: monday) ?? monday }
    /// What lit each window: the first thing with a sign of its own, or else a tick.
    var icons: [Int: String] {
        Dictionary(deeds.map { ($0.day, $0.icon) }, uniquingKeysWith: { first, next in first == "checkmark" ? next : first })
    }
    /// On how many days this person got started with cleaning, alone or together.
    func starts(of name: String) -> Int { Set(cleaned.filter { $0.who.contains(name) }.map(\.day)).count }

    /// What could have stayed with them: what both were at, first of all. Only things that really happened.
    func moments(_ events: [DayEvent]) -> [String] {
        let end = Self.end(of: monday)
        let past = events.filter { $0.start >= monday && $0.start < end }
        let shared = past.filter { $0.members.count > 1 }.map(\.title)
        let together = deeds.filter { $0.who.count > 1 }.map(\.title)
        let others = past.filter { $0.members.count < 2 }.map(\.title)
        var seen = Set<String>()
        let all = (Array(shared.prefix(2)) + Array(together.prefix(2)) + others).map(\.trimmed)
        return Array(all.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.prefix(3))
    }

    // MARK: Which week

    static func start(of date: Date) -> Date {
        let day = Day.calendar.startOfDay(for: date)
        return Day.calendar.date(byAdding: .day, value: -Routine.weekday(of: day), to: day) ?? day
    }

    /// The next Monday.
    static func end(of monday: Date) -> Date { Day.calendar.date(byAdding: .day, value: 7, to: monday) ?? monday }

    static func number(of monday: Date) -> Int { Calendar(identifier: .iso8601).component(.weekOfYear, from: monday) }

    /// The Monday of the week Home brings up: the one ending from Sunday evening on, and until Friday.
    static func offered(_ now: Date = .now) -> Date? {
        let monday = start(of: now)
        switch Routine.weekday(of: now) {
        case 0...4: return Day.calendar.date(byAdding: .day, value: -7, to: monday)
        case 6 where Day.calendar.component(.hour, from: now) >= 18: return monday
        default: return nil
        }
    }

    // MARK: Counting it

    /// One week with everything about it.
    static func week(_ board: Board, from monday: Date, now: Date = .now) -> WeekDone {
        var week = WeekDone(monday: monday, deeds: deeds(board, from: monday, to: end(of: monday)))
        week.kept = board.weeks[id: week.id]
        if !week.cleaned.isEmpty { week.fresh = freshness(board, from: monday, now: now) }
        return week
    }

    /// The weeks with a light in them, latest first: those that can still be counted, and those kept earlier.
    static func weeks(_ board: Board, count: Int = 12, now: Date = .now) -> [WeekDone] {
        guard let latest = offered(now) ?? Day.calendar.date(byAdding: .day, value: -7, to: start(of: now)) else { return [] }
        let mondays = (0..<count).compactMap { Day.calendar.date(byAdding: .day, value: -7 * $0, to: latest) }
        guard let first = mondays.last else { return [] }
        let all = Dictionary(grouping: deeds(board, from: first, to: end(of: latest))) { start(of: $0.at) }
        let earlier = board.weeks.compactMap { Day.date($0.id) }.filter { $0 < first }
        return (mondays + earlier.sorted(by: >)).map { monday in
            WeekDone(monday: monday, deeds: all[monday] ?? [], kept: board.weeks[id: Day.text(monday)])
        }
        .filter { !$0.lit.isEmpty }
    }

    /// What was done between two moments, in order.
    static func deeds(_ board: Board, from start: Date, to end: Date) -> [WeekDeed] {
        let names = [board.household.first, board.household.second]
        var found: [WeekDeed] = []
        for task in board.tasks where !task.personal {
            guard let at = task.completed, at >= start, at < end else { continue }
            let icon = board.duty(of: task)?.icon ?? "checkmark"
            found.append(
                WeekDeed(
                    what: .task(task.id), at: at, title: task.title, icon: icon, who: task.doers(among: names),
                    gone: !task.comesBackSoon))
        }
        for round in RoutineRound.all(board, since: start) where round.at >= start && round.at < end {
            let deed = WeekDeed(
                what: .routine(round.routine), at: round.at, title: round.title, icon: round.icon, who: round.who,
                minutes: round.minutes)
            // Once a day is enough, also when both ticked it before their phones had synced.
            if let index = found.firstIndex(where: { $0.id == deed.id }) {
                let hands = Set(found[index].who + deed.who)
                found[index].who = names.filter { hands.contains($0) }
            } else {
                found.append(deed)
            }
        }
        return found.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    // MARK: Freshness

    private enum Past { case known(Routine), absent, unknown }

    /// A routine as it was at a moment: the version before the first change after that.
    private static func version(of routine: Routine, at moment: Date, in changes: [HistoryEntry]) -> Past {
        guard let change = changes.first(where: { $0.at > moment }) else {
            // Done since without a trace in the history.
            if let done = routine.lastDone, done > moment { return .unknown }
            return .known(routine)
        }
        if change.kind == .added { return .absent }
        guard case .routine(let before)? = History.decode(change.before) else { return .unknown }
        return .known(before)
    }

    /// The average over the routines there were the whole week. Nil when even one of them can't be known.
    private static func freshness(_ board: Board, from monday: Date, now: Date) -> Fresh? {
        let last = min(now, end(of: monday).addingTimeInterval(-1))
        let changes = Dictionary(grouping: board.history.filter { $0.at >= monday && $0.clash != true }, by: \.record)
        var without = 0.0
        var with = 0.0
        var count = 0.0
        for routine in board.routines {
            let own = (changes["home-routine-\(routine.id)"] ?? []).sorted { $0.at < $1.at }
            let before = version(of: routine, at: monday.addingTimeInterval(-1), in: own)
            let after = version(of: routine, at: last, in: own)
            switch (before, after) {
            case (.unknown, _), (_, .unknown): return nil
            case (.known(let old), .known(let new)) where !new.paused:
                var skipped = new
                skipped.lastDone = old.lastDone
                without += freshness(skipped, at: last)
                with += freshness(new, at: last)
                count += 1
            default: continue
            }
        }
        return count > 0 ? Fresh(without: without / count, with: with / count) : nil
    }

    private static func freshness(_ routine: Routine, at date: Date) -> Double {
        guard let from = [routine.lastDone, routine.started].compactMap({ $0 }).max() else { return 0 }
        return max(0, 1 - Double(max(0, Day.between(from, date))) / Double(routine.spacing))
    }
}

extension NestTask {
    /// Everyone who had a hand in it: whoever finished it, and whoever ticked a step before that.
    func doers(among names: [String]) -> [String] {
        guard completed != nil else { return [] }
        let ticked = Set(autoDone ?? [])
        let hands = Set([doer] + steps.filter { $0.done && !ticked.contains($0.id) }.compactMap(\.doneBy))
        return names.filter { hands.contains($0) }
    }

    /// Back within weeks, so it can't be forgotten yet.
    var comesBackSoon: Bool {
        if case .days = repeats { return true }
        return false
    }
}

/// One time a routine was done, found in the history. A routine itself only knows the latest.
struct RoutineRound: Equatable {
    var routine: UUID
    var at: Date
    var title: String
    var icon: String
    var minutes: Int
    var who: [String]

    private init(_ routine: Routine, at: Date, who: [String]) {
        self.routine = routine.id
        self.at = at
        title = routine.title
        icon = routine.symbol
        minutes = routine.minutes
        self.who = who
    }

    static func all(_ board: Board, since start: Date) -> [RoutineRound] {
        let names = [board.household.first, board.household.second]
        let prefix = "home-routine-"
        let changes = board.history.filter { $0.at >= start && $0.record.hasPrefix(prefix) && $0.kind != .removed && $0.clash != true }
        var found: [RoutineRound] = []
        for change in changes.sorted(by: { $0.at < $1.at }) {
            guard let id = UUID(uuidString: String(change.record.dropFirst(prefix.count))) else { continue }
            let who = doers(change.author, among: names)
            if case .routine(let after)? = History.decode(change.after) {
                var before: Date?
                if case .routine(let old)? = History.decode(change.before) { before = old.lastDone }
                // Several edits by one person within two minutes are one entry, so the times are compared, not the words.
                guard after.lastDone != before else { continue }
                if let done = after.lastDone, done > before ?? .distantPast {
                    if !found.contains(where: { $0.routine == id && $0.near(done, 1) }) { found.append(RoutineRound(after, at: done, who: who)) }
                } else if let before {
                    // Put back as it was.
                    found.removeAll { $0.routine == id && $0.near(before, 1) }
                }
            } else if let title = History.didTitle(change.summary) {
                // After a month only the words are left.
                let now = board.routines[id: id] ?? Routine(id: id, title: title, room: "", owner: "", minutes: 0)
                found.append(RoutineRound(now, at: change.at, who: who))
            }
        }
        for routine in board.routines {
            guard let done = routine.lastDone, done >= start else { continue }
            // An entry without its versions may be a couple of minutes off.
            if !found.contains(where: { $0.routine == routine.id && $0.near(done, 180) }) {
                found.append(RoutineRound(routine, at: done, who: []))
            }
        }
        return found
    }

    private func near(_ date: Date, _ seconds: TimeInterval) -> Bool { abs(at.timeIntervalSince(date)) < seconds }

    /// What the AI ticked was done by the one who said so: "Huushold AI for Anna".
    private static func doers(_ author: String, among names: [String]) -> [String] {
        names.contains(author) ? [author] : names.filter { author.contains($0) }
    }
}

extension Routine {
    /// What it looks like in a window of the week's house.
    var symbol: String {
        let text = "\(title) \(room)".lowercased()
        let signs: [(String, [String])] = [
            ("bed.double", ["sheet", "lakan", "bed", "makuu"]),
            ("tshirt", ["laundry", "pyyk"]),
            ("wind", ["vacuum", "imuro"]),
            ("shower", ["shower", "toilet", "bath", "suihku", "vessa", "kylp", "wc"]),
            ("frying.pan", ["kitchen", "keittiö", "oven", "uuni", "fridge", "jääkaap"]),
            ("sofa", ["living", "olohuone", "floor", "lattia"]),
        ]
        return signs.first { $0.1.contains { text.contains($0) } }?.0 ?? "sparkles"
    }
}

extension History {
    /// "did “%@”" as this app writes it in either language. The other phone may use another one.
    private static let didWords: [String] = ["en", "fi"].map { language in
        let texts = Bundle.main.path(forResource: language, ofType: "lproj").flatMap { Bundle(path: $0) }
        let format = texts?.localizedString(forKey: "did %@", value: "did %@", table: nil) ?? "did %@"
        return format.components(separatedBy: "%@")[0]
    }

    /// The routine's name in an entry that says it was done. Nil in any other entry.
    static func didTitle(_ summary: String) -> String? {
        guard let words = didWords.first(where: { !$0.isEmpty && summary.hasPrefix($0) }) else { return nil }
        return summary.dropFirst(words.count).trimmingCharacters(in: CharacterSet(charactersIn: "“”\"").union(.whitespaces))
    }
}

extension NestStore {
    /// Changes what's kept of a week. Only the record as it is now is changed, so what the other one kept stays.
    private func keep(_ week: WeekDone, in next: inout Board, _ change: (inout WeekRecord) -> Void) {
        var record = next.weeks[id: week.id] ?? WeekRecord(id: week.id)
        record.lit = Set(record.lit + week.lit).sorted()
        change(&record)
        next.weeks[id: week.id] = record
    }

    /// Keeps the week, and what stayed with them of it as a memory too. The memory is the same on both phones.
    func keep(_ week: WeekDone, moment: String) {
        let moment = moment.trimmed
        let before = board.weeks[id: week.id]?.moment ?? ""
        var next = board
        keep(week, in: &next) { $0.moment = moment }
        if !moment.isEmpty, moment != before {
            let id = AheadSuggestion.taskID("week|\(week.id)")
            if next.memories[id: id] == nil {
                next.memories.append(Memory(id: id, text: moment, source: String(localized: "Week \(week.number)"), added: .now))
            } else {
                next.memories[id: id]?.text = moment
            }
        }
        board = next
    }

    func isThanked(_ deed: WeekDeed, in week: WeekDone) -> Bool {
        if case .task(let id) = deed.what, board.tasks[id: id]?.thankedBy != nil { return true }
        return board.weeks[id: week.id]?.thanks.contains(deed.id) ?? false
    }

    /// Thanks for something the other one did, or takes them back. The task shows them too.
    func thank(_ deed: WeekDeed, in week: WeekDone, _ on: Bool) {
        guard deed.who.contains(partner) else { return }
        var next = board
        keep(week, in: &next) { record in
            record.thanks.removeAll { $0 == deed.id }
            if on { record.thanks.append(deed.id) }
        }
        if case .task(let id) = deed.what, !on, next.tasks[id: id]?.thankedBy == me { next.tasks[id: id]?.thankedBy = nil }
        board = next
        if case .task(let id) = deed.what, on { thank(id) }
    }
}
