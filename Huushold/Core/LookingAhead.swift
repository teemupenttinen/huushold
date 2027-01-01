import Foundation
import Observation

/// Brings up what comes round again, early enough to act on, and what the AI finds worth doing. A few things a day at most.
/// What has been shown and answered stays on this iPhone.
@MainActor @Observable
final class LookingAhead {
    static let perDay = 2
    /// With the AI's, which also cover this week.
    static let perDayWithAI = 3

    struct State: Codable, Equatable {
        /// Whose household this is about. Another one starts afresh.
        var home = ""
        var day = ""
        /// Brought up today, answered or not.
        var today: [String] = []
        var later: [String: String] = [:]
        /// Taken or turned down here, with the day it was about.
        var answered: [String: String] = [:]
        /// Turned down, for the AI to learn from.
        var declined: [String] = []
        /// Taken up, for the same reason. Optional so what was saved before still loads.
        var accepted: [String]? = nil
        /// The AI's suggestions and the day they were made.
        var written: [AheadSuggestion] = []
        /// What the AI found already taken care of.
        var covered: [String] = []
        var writtenOn = ""
        /// The open tasks the AI had then. Others are new. Optional so what was saved before still loads.
        var known: Set<UUID>? = nil
    }

    /// On screen now.
    private(set) var suggestions: [AheadSuggestion] = []
    /// Waiting for the AI's version.
    private(set) var writing = false
    private(set) var problem: String?
    private(set) var state: State
    /// What the last tap did, with what it takes to undo it.
    struct Done {
        var text: String
        var log: AgentLog
        var suggestion: String
        /// Its line among what was taken up.
        var learned = ""
    }
    private(set) var done: Done?
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var failed: Date?
    /// Asked for by hand: look again whatever the day has already brought.
    @ObservationIgnored private var wanted = false

    init(file: URL?) {
        self.file = file
        state = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Shared tasks that are still open. The next round of a repeating one is nothing new.
    private static func openTasks(_ store: NestStore) -> Set<UUID> {
        Set(store.board.tasks.filter { $0.completed == nil && !$0.personal && $0.previous == nil }.map(\.id))
    }

    /// Work out what to show. `write` asks the AI, once a day and when the app is `opened` with new tasks.
    func update(
        _ store: NestStore, events: [DayEvent]? = nil, now: Date = .now, opened: Bool = false, write: ((AheadInput) async throws -> AheadAnswer)? = nil
    ) async {
        guard store.started else { return suggestions = [] }
        let events = events ?? Horizon.events(store, now: now)
        prepare(store, now: now)
        let today = Day.text(now)
        if writing {
            // The AI's version is on its way. Until then only what's been dealt with goes.
            let all = Horizon.all(store, events: events, now: now)
            return suggestions.removeAll { item in all.contains { $0.key == item.id && Horizon.isCovered($0, among: all, in: store) } }
        }
        // As they are now. One added while the AI is reading is new the next time.
        let wanted = wanted
        self.wanted = false
        let tasks = Self.openTasks(store)
        let isNew = opened && !tasks.isSubset(of: state.known ?? [])
        if let write, wanted || (state.writtenOn != today || isNew) && failed.map({ now.timeIntervalSince($0) > 3600 }) ?? true {
            let all = Horizon.all(store, events: events, now: now)
            writing = true
            problem = nil
            do {
                let answer = try await write(AheadInput(coming: ready(all, store, now), events: events, declined: state.declined, accepted: state.accepted ?? [], now: now))
                // The household may have been left or changed while waiting.
                if state.home == Self.home(store) {
                    (state.written, state.covered, state.writtenOn) = (answer.suggestions, answer.covered, today)
                    state.known = tasks.union(state.known ?? [])
                    // What was up already makes room, unless it was answered. For new tasks, those answered do too.
                    // Not `removeAll`: `isOpen` reads `state`, which can't be read while it's being changed.
                    state.today = isNew || wanted ? [] : state.today.filter { !isOpen($0, now) }
                    failed = nil
                }
            } catch is CancellationError {
            } catch {
                failed = now
                problem = error.localizedDescription
            }
            writing = false
        } else if wanted {
            // Those dealt with make room for the next ones.
            state.today = []
        }
        guard store.started else { return suggestions = [] }
        prepare(store, now: now)
        show(store, events, now, useAI: write != nil)
        save()
    }

    // Invalidate pre-household-only suggestions and feedback, which could include private dates.
    private static func home(_ store: NestStore) -> String { "household|\(store.demo)|\(store.board.household.first)|\(store.board.household.second)" }

    private func prepare(_ store: NestStore, now: Date) {
        let today = Day.text(now)
        if state.home != Self.home(store) { state = State(home: Self.home(store)) }
        if state.day != today {
            state.day = today
            state.today = []
            done = nil
            state.later = state.later.filter { $0.value > today }
            state.answered = state.answered.filter { $0.value >= today }
        }
    }

    /// Those whose time has come, with nothing done about them yet.
    private func ready(_ all: [Coming], _ store: NestStore, _ now: Date) -> [Coming] {
        all.filter { $0.isTime(now) && isOpen($0.key, now) && !Horizon.isCovered($0, among: all, in: store) }
    }

    /// Not answered, nor put off past this day.
    func isOpen(_ key: String, _ now: Date) -> Bool {
        state.answered[key] == nil && (state.later[key] ?? "") <= Day.text(now)
    }

    private func show(_ store: NestStore, _ events: [DayEvent], _ now: Date, useAI: Bool) {
        let all = Horizon.all(store, events: events, now: now)
        let ready = ready(all, store, now)
        let today = Day.calendar.startOfDay(for: now)
        var list: [AheadSuggestion] = []
        if useAI, state.writtenOn == state.day {
            list = state.written.compactMap { suggestion in
                guard suggestion.date >= today, isOpen(suggestion.id, now) else { return nil }
                // One about a known date goes when that date does. Others need what they were found in.
                if all.contains(where: { $0.key == suggestion.id }) {
                    guard ready.contains(where: { $0.key == suggestion.id }) else { return nil }
                    return suggestion.options == nil ? suggestion : Self.stillOpen(suggestion, in: store, now: now)
                }
                guard suggestion.id.hasPrefix("ai|"), suggestion.link.map(store.exists) ?? true,
                    suggestion.event.map({ key in events.contains { AheadSuggestion.eventKey($0) == key } }) ?? true
                else { return nil }
                return Self.stillOpen(suggestion, in: store, now: now)
            }
            list += ready.filter { item in !state.covered.contains(item.key) && !list.contains { $0.id == item.key } }
                .map { AheadSuggestion($0, store: store, now: now) }
            // This week's ideas don't crowd out a date whose time has come.
            if let known = list.firstIndex(where: { item in ready.contains { $0.key == item.id } }), known > 1 {
                list.insert(list.remove(at: known), at: 1)
            }
        } else {
            list = ready.map { AheadSuggestion($0, store: store, now: now) }
        }
        let limit = useAI && state.writtenOn == state.day ? Self.perDayWithAI : Self.perDay
        for suggestion in list where state.today.count < limit && !state.today.contains(suggestion.id) {
            state.today.append(suggestion.id)
        }
        suggestions = state.today.compactMap { key in list.first { $0.id == key } }
    }

    /// The suggestion with only the changes that still make sense, or nil when someone has seen to it.
    private static func stillOpen(_ suggestion: AheadSuggestion, in store: NestStore, now: Date) -> AheadSuggestion? {
        guard let options = suggestion.options else {
            let tasks = store.board.tasks
            let same = tasks.contains { $0.completed == nil && $0.title.lowercased() == suggestion.task.lowercased() }
            return same || tasks[id: AheadSuggestion.taskID(suggestion.id)] != nil ? nil : suggestion
        }
        var suggestion = suggestion
        let open = IdeaChange.open(options, in: store, now: now)
        suggestion.options = open
        return open.isEmpty ? nil : suggestion
    }

    /// Have the next update look once more today. If the AI can't be reached, what was there stays.
    func again() { wanted = true }

    // MARK: Answers

    /// One tap: the changes, made as Ask Huushold would.
    func choose(_ option: [IdeaChange], of suggestion: AheadSuggestion, in store: NestStore) {
        let changes = option.compactMap { $0.current(in: store) }
        guard changes.count == option.count else {
            store.message = String(localized: "This has changed since, so there’s nothing to do here any more.")
            return answer(suggestion)
        }
        let run = AgentRun(store: store)
        let all = changes.allSatisfy { $0.make(run, in: store) }
        answer(suggestion)
        // The choice made, not the ones left: that's what says something about the two.
        let learned = "\(suggestion.title): \(changes.map(\.summary).joined(separator: ", "))"
        done = run.log().map {
            Done(text: (all ? changes.map(\.result) : $0.lines).joined(separator: ". "), log: $0, suggestion: suggestion.id, learned: learned)
        }
        if done != nil { learn(learned) }
        if !all { store.message = String(localized: "Not all of this could be done. \(run.lines.joined(separator: ". "))") }
    }

    /// Take back what the last tap did, and bring the suggestion back.
    func undo(in store: NestStore) {
        guard let last = done else { return }
        done = nil
        if store.revert(last.log) {
            state.answered[last.suggestion] = nil
            if let index = state.accepted?.lastIndex(of: last.learned) { state.accepted?.remove(at: index) }
        }
        save()
    }

    func clearDone() { if done != nil { done = nil } }

    /// One tap: the task, with an owner.
    func take(_ suggestion: AheadSuggestion, owner: String, in store: NestStore, now: Date = .now) {
        let id = AheadSuggestion.taskID(suggestion.id)
        if store.board.tasks[id: id] == nil {
            // One without a day of its own has nothing to say here.
            let day = suggestion.id.hasSuffix("|any")
                ? "" : "\(suggestion.title), \(suggestion.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))"
            // Today's nine o'clock may be gone. An alert needs a time ahead.
            var due = suggestion.timed == true ? suggestion.by : Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: suggestion.by)
            if let time = due, time <= now { due = TaskEditor.nextHour(after: now) }
            let task = NestTask(
                id: id, title: suggestion.task, owner: owner,
                notes: [day, suggestion.notes].filter { !$0.isEmpty }.joined(separator: "\n"),
                due: due, steps: suggestion.steps.map { WorkStep(title: $0, owner: owner) })
            store.board.tasks.append(task)
            // Not a reason to ask the AI again.
            state.known?.insert(id)
            answer(suggestion)
            let change = AgentLog.Change(
                kind: .task, id: id, index: store.board.tasks.count - 1, after: AgentLog.encode(store.board.tasks[id: id]))
            let text = owner == store.me ? String(localized: "Added “\(task.title)”") : String(localized: "Added “\(task.title)” for \(owner)")
            let learned = "\(suggestion.title): \(task.title)"
            done = Done(text: text, log: AgentLog(lines: [text], changes: [change]), suggestion: suggestion.id, learned: learned)
            learn(learned)
        } else {
            answer(suggestion)
        }
    }

    private func learn(_ line: String) {
        state.accepted = ((state.accepted ?? []) + [line]).suffix(20)
        save()
    }

    /// Nothing needed this time. For a saved date, the partner isn't asked either.
    func decline(_ suggestion: AheadSuggestion, in store: NestStore) {
        if case .date? = suggestion.link?.kind, let id = suggestion.link?.id, !suggestion.id.hasPrefix("ai|") {
            store.board.dates[id: id]?.skipped = Day.text(suggestion.date)
        }
        state.declined = (state.declined + ["\(suggestion.title): \(suggestion.offer)"]).suffix(20)
        answer(suggestion)
    }

    func postpone(_ suggestion: AheadSuggestion, now: Date = .now) {
        let left = Day.between(now, suggestion.date)
        let days = left > 10 ? 7 : 1
        state.later[suggestion.id] = Day.text(Day.calendar.date(byAdding: .day, value: days, to: now)!)
        suggestions.removeAll { $0.id == suggestion.id }
        save()
    }

    private func answer(_ suggestion: AheadSuggestion) {
        done = nil
        state.answered[suggestion.id] = Day.text(suggestion.date)
        suggestions.removeAll { $0.id == suggestion.id }
        save()
    }

    /// Bring a saved date up again after all.
    func reopen(_ id: UUID, in store: NestStore) {
        store.board.dates[id: id]?.skipped = nil
        state.answered = state.answered.filter { !$0.key.hasPrefix("date|\(id)") }
        save()
    }
}
