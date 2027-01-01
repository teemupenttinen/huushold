import Foundation
import Observation

/// A task of the other one's that's worth bringing up now, and why.
struct HelpReason: Identifiable, Equatable {
    let task: NestTask
    let duty: Duty?
    let text: String
    /// The most useful has the lowest.
    let rank: Int
    var id: UUID { task.id }
}

extension NestTask {
    func openSteps(of name: String) -> [WorkStep] { steps.filter { !$0.done && $0.owner == name } }
}

extension Board {
    private func otherOne(than me: String) -> String { me == household.first ? household.second : household.first }

    /// Nil when there's nothing to do for it: it's in hand, somebody has taken it on, or its owner wants no help.
    /// It's still open for both to see.
    func helpReason(_ task: NestTask, for me: String, now: Date = .now) -> HelpReason? {
        let asked = task.help == .ask
        let duty = self.duty(of: task)
        guard task.completed == nil, task.helping == nil, task.owner == otherOne(than: me), task.help != .own else { return nil }
        guard duty?.own != true, asked || task.doing != true else { return nil }
        // Everyday tasks aren't pushed to the other one, unless help would be welcome or it's stuck.
        guard duty != nil || asked || task.waiting != nil else { return nil }
        // Already in on it.
        guard task.openSteps(of: me).isEmpty else { return nil }

        let waited = task.waiting.map { Day.between($0, now) } ?? 0
        let left = task.due.map { Day.between(now, $0) }
        let heavy = duty?.heavy == true
        var parts: [String] = []
        if asked { parts.append(String(localized: "\(task.owner) would like help")) }
        if waited >= 5 { parts.append(String(localized: "No reply in \(waited) days")) }
        if let why = task.why?.trimmed, !why.isEmpty { parts.append(why) }
        if let left, left <= 21 { parts.append(Self.time(left)) }
        guard !parts.isEmpty || heavy else { return nil }

        let base = asked ? 0 : waited >= 5 ? 20 : 40 + (left ?? 50)
        return HelpReason(task: task, duty: duty, text: parts.prefix(2).joined(separator: " · "), rank: base - (heavy ? 15 : 0))
    }

    private static func time(_ left: Int) -> String {
        switch left {
        case ..<0: String(localized: "Overdue")
        case 0: String(localized: "Today")
        case 1: String(localized: "Tomorrow")
        default: String(localized: "\(left) days left")
        }
    }

    /// The other one's tasks where a hand is useful, the most useful first.
    func helpfulTasks(for me: String, except later: Set<UUID> = [], now: Date = .now) -> [HelpReason] {
        tasks.filter { !later.contains($0.id) }.compactMap { helpReason($0, for: me, now: now) }
            .sorted { ($0.rank, $0.task.created) < ($1.rank, $1.task.created) }
    }

    /// Routines the other one said weigh on them this week.
    func heavyRoutines(for me: String, except later: Set<UUID> = [], now: Date = .now) -> [Routine] {
        let other = otherOne(than: me)
        return routines.filter {
            $0.owner == other && $0.helping == nil && !$0.paused && !$0.doneToday && $0.isHeavy(at: now) && !later.contains($0.id)
        }
    }

    /// What weighs on this person now, by name. A routine somebody took for them is still theirs.
    func heavyThings(of name: String, now: Date = .now) -> [String] {
        duties.filter { $0.owner == name && $0.heavy }.map(\.title)
            + routines.filter { ($0.helping ?? $0.owner) == name && $0.isHeavy(at: now) }.map(\.title)
    }

    /// What this person said in the last seven days.
    func freshWeekNote(by name: String, now: Date = .now) -> WeekNote? {
        weekNote(by: name).flatMap { now.timeIntervalSince($0.at) < 7 * 24 * 3600 ? $0 : nil }
    }

    /// Everything unfinished in a responsibility, soonest first.
    func openTasks(in duty: UUID) -> [NestTask] {
        tasks.filter { $0.duty == duty && $0.completed == nil }
            .sorted { ($0.due ?? .distantFuture, $0.created) < ($1.due ?? .distantFuture, $1.created) }
    }

    /// This person's own things the other one has taken on, whole or in part.
    func helpedTasks(of me: String) -> [NestTask] {
        let other = otherOne(than: me)
        return tasks.filter { $0.completed == nil && ($0.helping == me || ($0.owner == me && !$0.openSteps(of: other).isEmpty)) }
    }
}

/// Taking something on for the other one, and what was put off. What's put off stays on this iPhone.
@MainActor @Observable
final class Helping {
    /// What the last tap took, with what it takes to undo it.
    struct Done {
        /// The task, the routine, or the responsibility the new task is in.
        var about: UUID
        var text: String
        fileprivate var before: Before
    }
    fileprivate enum Before {
        case task(NestTask)
        case step(WorkStep, task: UUID)
        case piece(NestTask)
        case routine(Routine)
    }

    private(set) var done: Done?
    /// When something was put off, by its id.
    private var later: [String: Double]
    @ObservationIgnored private let defaults: UserDefaults?
    private static let key = "help.later"

    /// Without `defaults` nothing is kept.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        later = defaults?.dictionary(forKey: Self.key) as? [String: Double] ?? [:]
    }

    // MARK: Not now

    /// It may come up again in a week.
    func postpone(_ id: UUID, now: Date = .now) {
        later = later.filter { Self.isRecent($0.value, now) }
        later[id.uuidString] = now.timeIntervalSince1970
        defaults?.set(later, forKey: Self.key)
    }
    func postponed(at now: Date = .now) -> Set<UUID> {
        Set(later.filter { Self.isRecent($0.value, now) }.keys.compactMap { UUID(uuidString: $0) })
    }
    private static func isRecent(_ time: Double, _ now: Date) -> Bool { now.timeIntervalSince1970 - time < 7 * 24 * 3600 }

    // MARK: Taking

    /// The whole task, with the steps its owner had left. The responsibility stays theirs.
    func take(task id: UUID, in store: NestStore) {
        guard !store.isDisplay, let before = store.board.tasks[id: id], before.completed == nil, before.helping == nil,
            before.owner != store.me
        else { return }
        var task = before
        for index in task.steps.indices where !task.steps[index].done && task.steps[index].owner == before.owner {
            task.steps[index].owner = store.me
        }
        task.owner = store.me
        task.helping = before.owner
        if task.doing == true { task.doing = nil }
        store.board.tasks[id: id] = task
        done = Done(about: id, text: String(localized: "You’re on “\(task.title)”. \(before.owner) can see it."), before: .task(before))
    }

    /// One step. The rest of the task stays with its owner.
    func take(step id: UUID, of task: UUID, in store: NestStore) {
        guard !store.isDisplay, let step = store.board.tasks[id: task]?.steps[id: id], !step.done, step.owner != store.me else { return }
        store.board.tasks[id: task]?.steps[id: id]?.owner = store.me
        done = Done(about: task, text: String(localized: "You’re on “\(step.title)”. \(step.owner) can see it."), before: .step(step, task: task))
    }

    /// Something that helps, from a responsibility's page. It becomes a task.
    func take(piece title: String, of id: UUID, in store: NestStore) {
        guard !store.isDisplay, let duty = store.board.duties[id: id], duty.owner != store.me else { return }
        let task = NestTask(title: title, owner: store.me, duty: id, helping: duty.owner)
        store.board.tasks.append(task)
        done = Done(about: id, text: String(localized: "You’re on “\(title)”. \(duty.owner) can see it."), before: .piece(task))
    }

    /// A routine for this time only: once it's done, the next turn is theirs again.
    func take(routine id: UUID, in store: NestStore) {
        guard !store.isDisplay, let before = store.board.routines[id: id], before.helping == nil, before.owner != store.me else { return }
        var routine = before
        routine.owner = store.me
        routine.helping = before.owner
        store.board.routines[id: id] = routine
        done = Done(
            about: id, text: String(localized: "You’re on “\(routine.title)” this time. \(before.owner) can see it."), before: .routine(before))
    }

    // MARK: Undo

    /// Gives back what the last tap took. What somebody changed since stays.
    func undo(in store: NestStore) {
        guard let last = done else { return }
        done = nil
        if !putBack(last.before, in: store) {
            store.message = String(localized: "This has changed since, so there’s nothing to do here any more.")
        }
    }

    private func putBack(_ before: Before, in store: NestStore) -> Bool {
        let me = store.me
        switch before {
        case .task(let old):
            guard var task = store.board.tasks[id: old.id], task.completed == nil, task.owner == me, task.helping == old.owner
            else { return false }
            task.owner = old.owner
            task.helping = nil
            task.doing = old.doing
            let taken = Set(old.openSteps(of: old.owner).map(\.id))
            for index in task.steps.indices where taken.contains(task.steps[index].id) && !task.steps[index].done && task.steps[index].owner == me {
                task.steps[index].owner = old.owner
            }
            store.board.tasks[id: old.id] = task
        case .step(let old, let id):
            guard let step = store.board.tasks[id: id]?.steps[id: old.id], !step.done, step.owner == me else { return false }
            store.board.tasks[id: id]?.steps[id: old.id]?.owner = old.owner
        case .piece(let made):
            guard store.board.tasks[id: made.id] == made else { return false }
            store.board.tasks[id: made.id] = nil
        case .routine(let old):
            guard var routine = store.board.routines[id: old.id], routine.owner == me, routine.helping == old.owner else { return false }
            routine.owner = old.owner
            routine.helping = nil
            store.board.routines[id: old.id] = routine
        }
        return true
    }

    func clearDone() { if done != nil { done = nil } }
}

extension NestStore {
    /// The phone on the wall is nobody, so it isn't asked to help.
    var helpful: [HelpReason] { isDisplay ? [] : board.helpfulTasks(for: me, except: helping.postponed()) }
    var heavyRoutines: [Routine] { isDisplay ? [] : board.heavyRoutines(for: me, except: helping.postponed()) }

    /// Says what weighs this week. Only this person's own are marked, one field at a time.
    func tellWeek(heavy duties: Set<UUID>, routines: Set<UUID>, words: String, now: Date = .now) {
        var next = board
        for index in next.duties.indices where next.duties[index].owner == me && !next.duties[index].own {
            next.duties[index].heavy = duties.contains(next.duties[index].id)
        }
        for index in next.routines.indices where next.routines[index].owner == me && next.routines[index].helping == nil {
            let routine = next.routines[index]
            if !routines.contains(routine.id) {
                next.routines[index].heavy = nil
            } else if routine.heavy.map({ Day.between($0, now) != 0 }) ?? true {
                next.routines[index].heavy = now
            }
        }
        if let note = next.weekNote(by: me) {
            if note.words != words { next.weekNotes[id: note.id]?.words = words }
            if note.words != words || Day.between(note.at, now) != 0 { next.weekNotes[id: note.id]?.at = now }
        } else {
            next.weekNotes.append(WeekNote(by: me, words: words, at: now))
        }
        board = next
    }
}
