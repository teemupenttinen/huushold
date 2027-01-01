import Foundation

/// What the phone on the wall shows, from the board and the time. It's nobody's: nothing here depends on who's looking.
enum DisplayBoard {
    enum Part: Equatable { case day, evening, night }

    /// Something that waits for a reply, and for how many days it has.
    struct Waiting: Identifiable, Equatable {
        var id: UUID
        var title: String
        var days: Int
    }

    /// The evening looks at tomorrow. At night it's dark, when that's chosen.
    static func part(at now: Date, dim: Bool) -> Part {
        let hour = Calendar.current.component(.hour, from: now)
        if dim && (hour >= 22 || hour < 6) { return .night }
        return hour >= 18 ? .evening : .day
    }

    /// Whether the day shown is the next one. After midnight it's already today.
    static func showsTomorrow(at now: Date) -> Bool { Calendar.current.component(.hour, from: now) >= 18 }

    /// From the start of the day shown to its end.
    static func day(at now: Date) -> DateInterval {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let start = showsTomorrow(at: now) ? calendar.date(byAdding: .day, value: 1, to: today) ?? today : today
        return DateInterval(start: start, end: max(start, calendar.date(byAdding: .day, value: 1, to: start) ?? start))
    }

    private static func open(_ board: Board, hidden: [UUID]) -> [NestTask] {
        board.tasks.filter { task in
            task.completed == nil && !task.personal && !(task.duty.map { hidden.contains($0) } ?? false)
        }
    }

    static func doing(_ board: Board, hidden: [UUID]) -> [NestTask] { open(board, hidden: hidden).filter { $0.doing == true } }

    /// Messages show who they went to and what they're about, never what they say.
    static func waiting(_ board: Board, hidden: [UUID], now: Date) -> [Waiting] {
        func days(_ since: Date) -> Int {
            let calendar = Calendar.current
            return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: since), to: calendar.startOfDay(for: now)).day ?? 0)
        }
        let tasks = open(board, hidden: hidden).compactMap { task in
            task.waiting.map { Waiting(id: task.id, title: task.title, days: days($0)) }
        }
        let letters = board.letters.compactMap { letter -> Waiting? in
            guard letter.waiting, let sent = letter.sent, !(letter.duty.map { hidden.contains($0) } ?? false) else { return nil }
            let title = [letter.to, letter.about].map(\.trimmed).filter { !$0.isEmpty }.joined(separator: ": ")
            return Waiting(id: letter.id, title: title.isEmpty ? letter.name : title, days: days(sent))
        }
        return tasks + letters
    }

    /// One small thing a day: the quickest of what's due. The first one, when several are as quick.
    static func cleaning(_ board: Board, at now: Date) -> Routine? {
        board.routines.filter { $0.isDue(at: now) }.enumerated()
            .min { ($0.element.minutes, $0.offset) < ($1.element.minutes, $1.offset) }?.element
    }

    /// The days of this week something got done, Monday 0 to Sunday 6.
    static func lit(_ board: Board, now: Date) -> Set<Int> {
        let calendar = Calendar.current
        guard let monday = calendar.date(byAdding: .day, value: -Routine.weekday(of: now), to: calendar.startOfDay(for: now)) else { return [] }
        let done = board.tasks.filter { !$0.personal }.compactMap(\.completed) + board.routines.compactMap(\.lastDone)
        return Set(done.filter { $0 >= monday && $0 <= now }.map { Routine.weekday(of: $0) })
    }

    /// What to bring, from a line such as "Bring: library books" in an event's notes. Nothing else of the notes is shown.
    static func bring(in notes: String) -> String? {
        for line in notes.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map { String($0).trimmed }
            guard parts.count == 2, ["bring", "mukaan"].contains(parts[0].lowercased()), !parts[1].isEmpty else { continue }
            return parts[1]
        }
        return nil
    }

    /// Long enough that several tries to sync have failed.
    static func isStale(_ synced: Date?, at now: Date) -> Bool { synced.map { now.timeIntervalSince($0) > 15 * 60 } ?? true }
}

/// What a tick on the display changed, for Undo.
struct DisplayTick: Equatable {
    var routine: UUID
    /// Nil when they did it together.
    var who: String?
    var at: Date
    /// Whose turn it became.
    var next: String
    var lastDone: Date?
    var owner: String
    var helping: String?
    var heavy: Date?

    /// Still the latest time it was done, and today.
    func holds(for routine: Routine, at now: Date) -> Bool {
        guard routine.id == self.routine, let last = routine.lastDone else { return false }
        return abs(last.timeIntervalSince(at)) < 1 && Calendar.current.isDate(at, inSameDayAs: now)
    }
}

extension HomeSetup.Display {
    /// Guests see the kitchen too, so responsibilities about health start out hidden.
    static func starting(in board: Board) -> Self {
        Self(hidden: board.duties.filter { $0.icon.hasPrefix("heart") }.map(\.id))
    }
}

extension NestStore {
    // MARK: The home's display

    /// The invitation has gone out.
    func inviteDisplay() {
        guard board.setup?.display == nil else { return }
        var setup = board.setup ?? HomeSetup()
        setup.display = .starting(in: board)
        board.setup = setup
    }

    /// On the display itself, once the home is on it.
    func displayJoined() {
        guard isDisplay, started, board.setup?.display?.stage != .on else { return }
        var setup = board.setup ?? HomeSetup()
        var display = setup.display ?? .starting(in: board)
        display.stage = .on
        setup.display = display
        board.setup = setup
    }

    func changeDisplay(_ change: (inout HomeSetup.Display) -> Void) {
        guard var setup = board.setup, var display = setup.display else { return }
        change(&display)
        setup.display = display
        board.setup = setup
    }

    func removeDisplay() { board.setup?.display = nil }

    /// The phone is somebody's own after all. It was paired as the other adult's, so that's whose it becomes.
    func becomeOwnPhone() {
        // First, so that this phone doesn't take the removal as its own.
        isDisplay = false
        removeDisplay()
    }

    /// The display was removed from the home, so this phone forgets it.
    func leaveRemovedDisplay() async {
        // Checked twice, so a change still on its way isn't taken for a removal.
        for _ in 0..<2 {
            await settled()
            await refresh()
            guard !Task.isCancelled, isDisplay, started, board.setup?.display == nil else { return }
            try? await Task.sleep(for: .seconds(3))
        }
        await settled()
        guard !Task.isCancelled, isDisplay, board.setup?.display == nil else { return }
        await leaveHousehold(keepCopy: false)
        if !cloud.isParticipant { isDisplay = false }
    }

    private func settled() async {
        while syncing && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
    }

    /// A tick on the display, for whoever did it. Nil means together. History says the same, never the display.
    @discardableResult
    func finishOnDisplay(_ id: UUID, by name: String?, at date: Date = .now) -> DisplayTick? {
        // Already done on another phone: counting it twice would also skip a turn.
        guard var routine = board.routines[id: id], routine.isDue(at: date) else { return nil }
        let first = board.household.first
        let second = board.household.second
        var tick = DisplayTick(
            routine: id, who: name, at: date, next: routine.owner, lastDone: routine.lastDone, owner: routine.owner,
            helping: routine.helping, heavy: routine.heavy)
        routine.lastDone = date
        if let helping = routine.helping {
            // Taken for this time only, so the next turn is theirs whose it was.
            routine.owner = helping
            routine.helping = nil
        } else if routine.alternating, let name {
            routine.owner = name == first ? second : first
        }
        routine.heavy = nil
        tick.next = routine.owner
        self.actor = name ?? String(localized: "\(first) & \(second)")
        defer { self.actor = nil }
        board.routines[id: id] = routine
        return tick
    }

    /// Takes the tick back. What someone changed on their own phone since stays.
    func undoOnDisplay(_ tick: DisplayTick) {
        guard var routine = board.routines[id: tick.routine], tick.holds(for: routine, at: tick.at) else { return }
        routine.lastDone = tick.lastDone
        if routine.owner == tick.next {
            routine.owner = tick.owner
            routine.helping = tick.helping
        }
        if routine.heavy == nil { routine.heavy = tick.heavy }
        self.actor = tick.who ?? String(localized: "\(board.household.first) & \(board.household.second)")
        defer { self.actor = nil }
        board.routines[id: tick.routine] = routine
    }
}
