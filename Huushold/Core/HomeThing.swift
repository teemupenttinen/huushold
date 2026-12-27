import Foundation

/// One short list on Home. A single extra row takes as much room as “Show all”.
struct HomeSection<Item> {
    let items: [Item]
    let hiddenCount: Int

    init(_ items: [Item], showing count: Int) {
        self.items = items
        let extra = items.count - count
        hiddenCount = extra > 1 ? extra : 0
    }

    func rows(expanded: Bool = false) -> ArraySlice<Item> {
        items.dropLast(expanded ? 0 : hiddenCount)
    }
}

extension HomeSection where Item == Routine {
    var totalMinutes: Int { items.totalMinutes }
}

/// Open work has separate previews. Finished work shares one timeline.
enum HomeThing: Hashable {
    case task(UUID), routine(UUID)

    private static let homeLimit = 3

    static func tasks(_ board: Board, for me: String, adding: Bool = false, now: Date = .now) -> HomeSection<NestTask> {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let soon = calendar.date(byAdding: .day, value: 4, to: today)!
        let open = board.tasks.filter { $0.completed == nil }
        // Due by today, then work in progress, then upcoming tasks. A step can make a task mine.
        let mine = open.filter { $0.concerns(me) }
            .map { task -> (task: NestTask, rank: Int, due: Date) in
                let begun = task.steps.contains(where: \.done)
                let rank: Int
                switch task.due {
                case let due? where due < tomorrow: rank = begun ? 0 : 1
                case _ where begun: rank = 2
                case let due? where due < soon: rank = 3
                case nil: rank = 4
                default: rank = 5
                }
                return (task, rank, task.due ?? .distantFuture)
            }
            .sorted { ($0.rank, $0.due, $0.task.created) < ($1.rank, $1.due, $1.task.created) }
            .map(\.task)
        let known = Set(mine.map(\.id))
        let all = mine + open.filter { !known.contains($0.id) }

        // Keep newly typed lines visible, even when the preview was already full.
        let recent = open.filter { $0.previous == nil && now.timeIntervalSince($0.created) < 600 }
            .sorted { $0.created > $1.created }.prefix(adding ? .max : homeLimit)
        let first = Set(all.prefix(homeLimit).map(\.id)).union(recent.map(\.id))
        let shown = all.filter { first.contains($0.id) }
        return HomeSection(shown + all.filter { !first.contains($0.id) }, showing: shown.count)
    }

    static func routines(_ board: Board, for me: String) -> HomeSection<Routine> {
        let due = board.routines.filter(\.due)
        let mine = due.filter { $0.owner == me }.sorted { ($0.lastDone ?? .distantPast) < ($1.lastDone ?? .distantPast) }
        return HomeSection(mine + due.filter { $0.owner != me }, showing: homeLimit)
    }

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
