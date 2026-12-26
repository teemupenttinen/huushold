import Foundation

/// A task or routine among the things to do on Home.
enum HomeThing: Hashable {
    case task(UUID), routine(UUID)

    /// What this person could do now, the most fitting first: due by today, their routines, things already begun,
    /// then what's coming up. Nothing that waits for the partner.
    static func order(_ board: Board, for me: String, now: Date = .now) -> [HomeThing] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let soon = calendar.date(byAdding: .day, value: 4, to: today)!
        let tasks = board.tasks.filter { $0.completed == nil && $0.concerns(me) }
            .map { task -> (thing: HomeThing, rank: Int, due: Date, created: Date) in
                let begun = task.steps.contains(where: \.done)
                let rank: Int
                switch task.due {
                case let due? where due < tomorrow: rank = begun ? 0 : 1
                case _ where begun: rank = 3
                case let due? where due < soon: rank = 4
                case nil: rank = 5
                default: rank = 6
                }
                return (.task(task.id), rank, task.due ?? .distantFuture, task.created)
            }
        let routines = board.routines.filter { $0.due && $0.owner == me }
            .map { (thing: HomeThing.routine($0.id), rank: 2, due: Date.distantFuture, created: $0.lastDone ?? .distantPast) }
        return (tasks + routines).sorted { ($0.rank, $0.due, $0.created) < ($1.rank, $1.due, $1.created) }.map(\.thing)
    }

    /// What Home shows: the first few of their own, and the rest behind one line. Something just added also shows,
    /// so it doesn't seem to vanish. One left over is shown too, as the line would take the same room.
    static func home(_ board: Board, for me: String, adding: Bool = false, now: Date = .now) -> (shown: [HomeThing], rest: [HomeThing]) {
        let mine = order(board, for: me, now: now)
        let known = Set(mine)
        let others = board.tasks.filter { $0.completed == nil }.map { HomeThing.task($0.id) } + board.routines.filter(\.due).map { .routine($0.id) }
        let all = mine + others.filter { !known.contains($0) }
        let new = board.tasks.filter { $0.completed == nil && $0.previous == nil && now.timeIntervalSince($0.created) < 600 }
            .sorted { $0.created > $1.created }.prefix(adding ? .max : homeLimit).map { HomeThing.task($0.id) }
        let first = Set(mine.prefix(homeLimit)).union(new)
        let rest = all.filter { !first.contains($0) }
        return rest.count == 1 ? (all, []) : (all.filter(first.contains), rest)
    }
    static let homeLimit = 3

    /// What either of them finished on this day, tasks and routines, the latest first.
    static func done(_ board: Board, on day: Date = .now) -> [HomeThing] {
        let tasks = board.tasks.map { (thing: HomeThing.task($0.id), at: $0.completed) }
        let routines = board.routines.map { (thing: HomeThing.routine($0.id), at: $0.lastDone) }
        return (tasks + routines).compactMap { entry in entry.at.map { (thing: entry.thing, at: $0) } }
            .filter { Calendar.current.isDate($0.at, inSameDayAs: day) }
            .sorted { $0.at > $1.at }.map(\.thing)
    }
}

extension NestTask {
    /// Whether this person has something to do on it now. If not, it waits for the partner.
    func concerns(_ me: String) -> Bool {
        steps.contains { !$0.done && $0.owner == me } || (owner == me && steps.allSatisfy(\.done))
    }
}
