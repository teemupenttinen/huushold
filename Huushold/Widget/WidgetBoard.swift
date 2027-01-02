import Foundation

/// What the widgets show: a small copy of the household part of the board, which the app writes and the
/// widgets read. Private items are never in it, since anyone can see a Home or Lock Screen. Events come from
/// the calendars chosen on this iPhone, without their places and notes.
struct WidgetBoard: Codable, Equatable {
    enum Kind: String, Codable { case task, routine, item }

    struct Row: Codable, Equatable, Identifiable {
        var kind: Kind
        var id: UUID
        var title: String
        var detail = ""
        var owner: String? = nil
        /// When a task is due, or from when a routine is.
        var due: Date? = nil
        /// Ticked in a widget. The row stays a moment, so a slip can be taken back.
        var doneAt: Date? = nil

        func shows(at now: Date) -> Bool {
            doneAt.map { now < $0.addingTimeInterval(WidgetBoard.lingers) } ?? true
        }
    }

    struct Note: Codable, Equatable, Identifiable {
        var id: UUID
        var title: String
        var icon: String
        /// The open entries, up to `limit`.
        var rows: [Row]
        /// Open entries beyond those in `rows`.
        var more = 0

        var left: Int { rows.filter { $0.doneAt == nil }.count + more }
        func rows(at now: Date) -> [Row] { rows.filter { $0.shows(at: now) } }
        var url: URL { URL(string: "huushold://list/\(id.uuidString)")! }
    }

    /// An event from a calendar chosen on this iPhone.
    struct Event: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var allDay = false
        /// The household members invited.
        var members: [String] = []
        /// The calendar's color.
        var rgb = 0xFFA17D
    }

    static let limit = 40
    static let lingers: TimeInterval = 10
    static let todayURL = URL(string: "huushold://today")!
    static let calendarURL = URL(string: "huushold://calendar")!

    /// The household's first member, whose initial has the warm color.
    var first: String
    var todo: [Row]
    var notes: [Note]
    /// What's coming up. Nil when no calendar is chosen on this iPhone.
    var events: [Event]? = nil

    /// What isn't over yet, day by day, with all-day events first. One that's already going on counts as today's.
    func events(at now: Date) -> [Event]? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ event: Event) -> Date { max(today, calendar.startOfDay(for: event.start)) }
        return events?.filter { $0.end > now }.sorted {
            (day($0), $0.allDay ? 0 : 1, $0.start) < (day($1), $1.allDay ? 0 : 1, $1.start)
        }
    }

    /// What to do at a moment: overdue and today's tasks, routines whose turn it is, the coming week,
    /// tasks without a date, and then what's further ahead.
    func todo(at now: Date) -> [Row] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let week = calendar.date(byAdding: .day, value: 7, to: today)!
        func rank(_ row: Row) -> Int {
            guard let due = row.due else { return 3 }
            if row.kind == .routine { return 1 }
            return due < tomorrow ? 0 : due < week ? 2 : 4
        }
        return todo.filter { $0.shows(at: now) && ($0.kind != .routine || $0.due! < tomorrow) }
            .enumerated().sorted {
                let (a, b) = (rank($0.element), rank($1.element))
                if a != b { return a < b }
                if a != 1, let first = $0.element.due, let second = $1.element.due, first != second { return first < second }
                return $0.offset < $1.offset
            }.map(\.element)
    }

    /// Open tasks due by the end of the day, and routines whose turn it is.
    func dueCount(at now: Date) -> Int {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        return todo.filter { $0.doneAt == nil && ($0.due ?? .distantFuture) < tomorrow }.count
    }

    /// When what's shown changes by itself: a ticked row leaves, an event ends, or a new day starts.
    func moments(after now: Date) -> [Date] {
        let ticked = (todo + notes.flatMap(\.rows)).compactMap(\.doneAt).map { $0.addingTimeInterval(Self.lingers) }
        let today = Calendar.current.startOfDay(for: now)
        let days = (1...3).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
        let ends = (events ?? []).map(\.end).filter { $0 < days.last ?? now }
        return [now] + Set(ticked + days + ends).filter { $0 > now }.sorted()
    }

    /// Show a tick right away, before the app has saved it.
    mutating func apply(_ tick: WidgetTick) {
        let doneAt = tick.done ? tick.at : nil
        if let index = todo.firstIndex(where: { $0.id == tick.id }) { todo[index].doneAt = doneAt }
        for note in notes.indices {
            if let index = notes[note].rows.firstIndex(where: { $0.id == tick.id }) { notes[note].rows[index].doneAt = doneAt }
        }
    }

    /// For the widget gallery.
    static let sample = WidgetBoard(
        first: "Anna",
        todo: [
            Row(kind: .task, id: UUID(), title: String(localized: "Book the dentist", bundle: AppLanguage.texts), detail: String(localized: "Health", bundle: AppLanguage.texts), owner: "Anna", due: .now),
            Row(kind: .routine, id: UUID(), title: String(localized: "Change the sheets", bundle: AppLanguage.texts), detail: String(localized: "Bedroom", bundle: AppLanguage.texts), owner: "Mikko", due: .now),
            Row(kind: .task, id: UUID(), title: String(localized: "Return the library books", bundle: AppLanguage.texts), detail: String(localized: "School", bundle: AppLanguage.texts), owner: "Mikko"),
            Row(kind: .task, id: UUID(), title: String(localized: "Plan the summer trip", bundle: AppLanguage.texts), detail: String(localized: "Trips", bundle: AppLanguage.texts), owner: "Anna"),
        ],
        notes: [
            Note(
                id: UUID(), title: String(localized: "Groceries", bundle: AppLanguage.texts), icon: "basket",
                rows: [
                    (String(localized: "Clementines", bundle: AppLanguage.texts), "6"), (String(localized: "Oat milk", bundle: AppLanguage.texts), String(localized: "2 cartons", bundle: AppLanguage.texts)),
                    (String(localized: "Coffee beans", bundle: AppLanguage.texts), "500 g"), (String(localized: "Rye bread", bundle: AppLanguage.texts), ""),
                ]
                    .map { Row(kind: .item, id: UUID(), title: $0.0, detail: $0.1) })
        ],
        events: [
            Event(
                id: "concert", title: String(localized: "Ella’s winter concert", bundle: AppLanguage.texts),
                start: .now.addingTimeInterval(3600), end: .now.addingTimeInterval(7200), members: ["Anna", "Mikko"]),
            Event(
                id: "dinner", title: String(localized: "Dinner at Liisa’s", bundle: AppLanguage.texts),
                start: sampleDay(2).addingTimeInterval(18.5 * 3600), end: sampleDay(2).addingTimeInterval(21 * 3600), members: ["Anna", "Mikko"]),
            Event(
                id: "cottage", title: String(localized: "Cottage weekend", bundle: AppLanguage.texts),
                start: sampleDay(4), end: sampleDay(6), allDay: true, members: ["Anna", "Mikko"]),
        ])

    private static func sampleDay(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: .now))!
    }
}

/// Something ticked, or unticked, in a widget.
struct WidgetTick: Codable, Equatable {
    var kind: WidgetBoard.Kind
    var id: UUID
    var done: Bool
    var at = Date()
}

/// The folder the app and its widgets share.
struct WidgetFolder: Sendable {
    let url: URL

    static let shared = AppGroup.url.map(WidgetFolder.init)

    private var board: URL { url.appending(path: "widget-board.json") }

    func read() -> WidgetBoard? {
        (try? Data(contentsOf: board)).flatMap { try? JSONDecoder().decode(WidgetBoard.self, from: $0) }
    }

    /// Nil removes it, for when there is no household on this iPhone.
    func write(_ value: WidgetBoard?) {
        guard let value, let data = try? JSONEncoder().encode(value) else {
            try? FileManager.default.removeItem(at: board)
            return
        }
        // Readable on the Lock Screen, once the iPhone has been unlocked after a restart.
        try? data.write(to: board, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Each tick is a file of its own, so the app and a widget never write to the same one.
    func add(_ tick: WidgetTick) throws {
        try JSONEncoder().encode(tick).write(
            to: url.appending(path: "tick-\(UUID().uuidString).json"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The ticks waiting for the app, oldest first. They are removed.
    func takeTicks() -> [WidgetTick] {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("tick-") }.compactMap { file in
            defer { try? FileManager.default.removeItem(at: file) }
            return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(WidgetTick.self, from: $0) }
        }.sorted { $0.at < $1.at }
    }
}
