import Foundation
import Observation

/// Brings up what comes round again, early enough to act on, and at most two things a day.
/// What has been shown and answered stays on this iPhone.
@MainActor @Observable
final class LookingAhead {
    static let perDay = 2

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
        /// The AI's suggestions and the day they were made.
        var written: [AheadSuggestion] = []
        /// What the AI found already taken care of.
        var covered: [String] = []
        var writtenOn = ""
    }

    /// On screen now.
    private(set) var suggestions: [AheadSuggestion] = []
    /// Waiting for the AI's version.
    private(set) var writing = false
    private(set) var problem: String?
    private(set) var state: State
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var failed: Date?

    init(file: URL?) {
        self.file = file
        state = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Work out what to show. `write` asks the AI, once a day.
    func update(
        _ store: NestStore, events: [DayEvent]? = nil, now: Date = .now, write: ((AheadInput) async throws -> AheadAnswer)? = nil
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
        if let write, state.writtenOn != today, failed.map({ now.timeIntervalSince($0) > 3600 }) ?? true {
            let all = Horizon.all(store, events: events, now: now)
            writing = true
            problem = nil
            do {
                let answer = try await write(AheadInput(coming: ready(all, store, now), events: events, declined: state.declined, now: now))
                // The household may have been left or changed while waiting.
                if state.home == Self.home(store) {
                    (state.written, state.covered, state.writtenOn) = (answer.suggestions, answer.covered, today)
                    // What was up already makes room, unless it was answered.
                    // Not `removeAll`: `isOpen` reads `state`, which can't be read while it's being changed.
                    state.today = state.today.filter { !isOpen($0, now) }
                    failed = nil
                }
            } catch is CancellationError {
            } catch {
                failed = now
                problem = error.localizedDescription
            }
            writing = false
        }
        guard store.started else { return suggestions = [] }
        prepare(store, now: now)
        show(store, events, now, useAI: write != nil)
        save()
    }

    private static func home(_ store: NestStore) -> String { "\(store.demo)|\(store.board.household.first)|\(store.board.household.second)" }

    private func prepare(_ store: NestStore, now: Date) {
        let today = Day.text(now)
        if state.home != Self.home(store) { state = State(home: Self.home(store)) }
        if state.day != today {
            state.day = today
            state.today = []
            state.later = state.later.filter { $0.value > today }
            state.answered = state.answered.filter { $0.value >= today }
        }
    }

    /// Those whose time has come, with nothing done about them yet.
    private func ready(_ all: [Coming], _ store: NestStore, _ now: Date) -> [Coming] {
        all.filter { $0.isTime(now) && isOpen($0.key, now) && !Horizon.isCovered($0, among: all, in: store) }
    }

    private func isOpen(_ key: String, _ now: Date) -> Bool {
        state.answered[key] == nil && (state.later[key] ?? "") <= Day.text(now)
    }

    private func show(_ store: NestStore, _ events: [DayEvent], _ now: Date, useAI: Bool) {
        let all = Horizon.all(store, events: events, now: now)
        let ready = ready(all, store, now)
        let today = Day.calendar.startOfDay(for: now)
        var list: [AheadSuggestion] = []
        if useAI, state.writtenOn == state.day {
            list = state.written.filter { suggestion in
                guard suggestion.date >= today, isOpen(suggestion.id, now) else { return false }
                // One about a known date goes when that date does. Others need what they were found in.
                if all.contains(where: { $0.key == suggestion.id }) { return ready.contains { $0.key == suggestion.id } }
                return suggestion.id.hasPrefix("ai|") && store.board.tasks[id: AheadSuggestion.taskID(suggestion.id)] == nil
                    && (suggestion.link.map(store.exists) ?? true)
            }
            list += ready.filter { item in !state.covered.contains(item.key) && !list.contains { $0.id == item.key } }
                .map { AheadSuggestion($0, store: store, now: now) }
        } else {
            list = ready.map { AheadSuggestion($0, store: store, now: now) }
        }
        for suggestion in list where state.today.count < Self.perDay && !state.today.contains(suggestion.id) {
            state.today.append(suggestion.id)
        }
        suggestions = state.today.compactMap { key in list.first { $0.id == key } }
    }

    // MARK: Answers

    /// One tap: the task, with an owner.
    func take(_ suggestion: AheadSuggestion, owner: String, in store: NestStore) {
        let id = AheadSuggestion.taskID(suggestion.id)
        let owner = suggestion.personal ? store.me : owner
        let area = store.board.areas.first { suggestion.kind.areaIcons.contains($0.icon) }?.title ?? "Household"
        if store.board.tasks[id: id] == nil {
            let day = "\(suggestion.title), \(suggestion.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))"
            store.board.tasks.append(
                NestTask(
                    id: id, title: suggestion.task, owner: owner, personal: suggestion.personal, area: area,
                    notes: [day, suggestion.notes].filter { !$0.isEmpty }.joined(separator: "\n"),
                    due: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: suggestion.by),
                    steps: suggestion.steps.map { WorkStep(title: $0, owner: owner) }))
        }
        answer(suggestion)
    }

    /// Nothing needed this time. For a saved date, the partner isn't asked either.
    func decline(_ suggestion: AheadSuggestion, in store: NestStore) {
        if case .date? = suggestion.link?.kind, let id = suggestion.link?.id, !suggestion.id.hasPrefix("ai|") {
            store.board.dates[id: id]?.skipped = Day.text(suggestion.date)
        }
        state.declined = (state.declined + ["\(suggestion.title): \(suggestion.task)"]).suffix(20)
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
