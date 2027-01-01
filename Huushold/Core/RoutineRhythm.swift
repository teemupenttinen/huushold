import Foundation

// When a routine comes round: in words, as the next day, and as the moments of its reminder.
extension Routine {
    /// Such as “Ma, To klo 20.00”, “Päivittäin” or “14 päivän välein”.
    var rhythmText: String {
        guard let remind else { return daysText }
        return String(localized: "\(daysText) at \(Self.clock(remind))")
    }
    /// The same without the time.
    var daysText: String {
        if isDaily { return String(localized: "Daily") }
        if let weekdays { return weekdays.map(Self.dayShort).joined(separator: ", ") }
        return String(localized: "Every \(interval) days")
    }

    var isDaily: Bool { weekdays.map { $0.count == 7 } ?? (interval == 1) }

    /// A time of day as the iPhone writes it. `minutes` counts from midnight.
    static func clock(_ minutes: Int) -> String {
        (Notice.moment(minutes, on: .now) ?? .now).formatted(.dateTime.hour().minute())
    }
    /// “Ma”. Monday is 0, as in `days`.
    static func dayShort(_ day: Int) -> String { date(of: day).formatted(.dateTime.weekday(.abbreviated)).sentenceCased }
    static func dayName(_ day: Int) -> String { date(of: day).formatted(.dateTime.weekday(.wide)).sentenceCased }
    private static func date(of day: Int) -> Date {
        // 5 January 2026 was a Monday.
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 5 + day, hour: 12)) ?? .now
    }

    /// A new one counts from today, so it isn't due at once. With weekdays it counts from the day before,
    /// because one added on its own day is meant for today too.
    mutating func begin(at now: Date = .now) {
        started = weekdays == nil ? now : Calendar.current.date(byAdding: .day, value: -1, to: now)
    }

    /// The day it's next due, or the day it has been due since.
    func dueDay(at now: Date = .now) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ days: Int, from date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }
        let from = [lastDone, started].compactMap { $0 }.max()
        guard let weekdays else { return from.map { day(interval, from: calendar.startOfDay(for: $0)) } ?? today }
        func isOn(_ date: Date) -> Bool { weekdays.contains(Self.weekday(of: date)) }
        let latest = (0..<7).map { day(-$0, from: today) }.first(where: isOn) ?? today
        guard let from, from >= latest else { return latest }
        return (1...7).map { day($0, from: today) }.first(where: isOn) ?? today
    }

    /// When this phone reminds of it. Until it's done, the same reminder comes again the next day, one at a time.
    /// The days after that are planned only when the turn stays with the same person.
    func reminders(at now: Date = .now, days: Int = 14) -> [Date] {
        guard let remind, !paused else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let due = dueDay(at: now)
        var moments: [Date] = []
        /// Today's time may have passed already.
        func add(_ day: Date, after: Int = 0) {
            if let at = Notice.moment(remind, on: day, after: after), at > now, !moments.contains(at) { moments.append(at) }
        }
        let first = max(due, today)
        add(first)
        add(first, after: 1)
        if let weekdays, !alternating, helping == nil {
            for ahead in 0..<days {
                guard let day = calendar.date(byAdding: .day, value: ahead, to: today), day > first else { continue }
                if weekdays.contains(Self.weekday(of: day)) { add(day) }
            }
        }
        return moments.sorted()
    }

    /// There's still some left, so it can wait a week. The day it was last changed stays as it was.
    mutating func wait(at now: Date = .now) {
        // A weekday one simply skips this time.
        started = weekdays != nil ? now : Calendar.current.date(byAdding: .day, value: 7 - interval, to: Calendar.current.startOfDay(for: now))
    }

    /// What's bought when it runs out: “WC-raikastin” from “Vaihda WC-raikastin”.
    var thing: String {
        for start in ["vaihda uusi ", "vaihda ", "osta ", "lisää ", "change the ", "change ", "replace the ", "replace ", "buy ", "refill the ", "refill "]
        where title.lowercased().hasPrefix(start) {
            let rest = String(title.dropFirst(start.count)).trimmed
            if !rest.isEmpty { return rest.sentenceCased }
        }
        return title
    }
}

/// The routines as a week: what's done every day, what belongs to a weekday, and what goes by the number of days.
struct CleaningPlan {
    let daily: [Routine]
    let weekly: [Routine]
    /// The next one first, and those on a pause last.
    let rest: [Routine]

    init(_ routines: [Routine], now: Date = .now) {
        daily = routines.filter(\.isDaily)
        weekly = routines.filter { !$0.isDaily && $0.weekdays != nil }
        let others = routines.filter { !$0.isDaily && $0.weekdays == nil }.map { (routine: $0, due: $0.dueDay(at: now)) }
        rest = others.sorted {
            $0.routine.paused == $1.routine.paused ? ($0.due, $0.routine.title) < ($1.due, $1.routine.title) : $1.routine.paused
        }.map(\.routine)
    }

    func on(_ day: Int) -> [Routine] { weekly.filter { $0.weekdays?.contains(day) == true } }
    /// The weekday ones in a week, without what's done every day.
    var minutes: Int {
        weekly.filter { !$0.paused }.reduce(0) { $0 + $1.minutes * ($1.weekdays?.count ?? 0) }
    }
}

extension Board {
    /// The note things to buy go to.
    var groceries: NestList? { openLists.first { $0.kind == .groceries && !$0.personal } }

    /// Whether this already waits to be bought.
    func isOnGroceries(_ thing: String) -> Bool {
        groceries?.checks.contains { !$0.checked && $0.title.listKey == thing.listKey } ?? false
    }

    /// Adds it once. What was ticked off last time is wanted again rather than listed twice.
    mutating func addToGroceries(_ thing: String) {
        guard !isOnGroceries(thing) else { return }
        let item = ListItem(title: thing)
        guard let list = groceries else {
            lists.insert(NestList(title: String(localized: "Groceries"), kind: .groceries, pinned: true, items: [item]), at: 0)
            return
        }
        if let old = list.checks.first(where: { $0.title.listKey == thing.listKey }) {
            lists[id: list.id]?.items[id: old.id]?.checked = false
        } else {
            lists[id: list.id]?.items.append(item)
        }
    }
}
