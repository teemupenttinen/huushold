import SwiftUI
import WidgetKit

/// Keeps the widgets' copy of the board up to date, and saves what was ticked in them.
@MainActor
enum WidgetFeed {
    static func update(_ store: NestStore) {
        guard !store.ephemeral, let folder = WidgetFolder.shared else { return }
        let before = folder.read()
        // The display is nobody's phone, so its widgets show and tick nothing.
        let after = store.started && !store.isDisplay ? board(store, previous: before) : nil
        guard before != after else { return }
        folder.write(after)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Save the ticks waiting from the widgets.
    static func receive(_ store: NestStore) {
        guard !store.ephemeral, store.started, !store.isDisplay, let ticks = WidgetFolder.shared?.takeTicks(), !ticks.isEmpty else { return }
        for tick in ticks { apply(tick, to: store) }
        SpokenSync.send(store)
    }

    static func apply(_ tick: WidgetTick, to store: NestStore) {
        switch tick.kind {
        case .task:
            guard let task = store.board.tasks[id: tick.id], !task.personal else { return }
            if tick.done { store.complete(task, at: tick.at, quietly: true) } else { store.reopen(task.id) }
        case .routine:
            // Done already, for example by the partner: counting it twice would also skip a turn.
            guard tick.done, let routine = store.board.routines[id: tick.id], routine.due else { return }
            store.finishRoutine(routine, at: tick.at)
        case .item:
            guard let list = store.board.lists.first(where: { !$0.personal && $0.items[id: tick.id] != nil }) else { return }
            store.board.lists[id: list.id]?.items[id: tick.id]?.checked = tick.done
        }
    }

    /// `previous` has the rows just ticked, which stay in the widget for a moment.
    static func board(_ store: NestStore, previous: WidgetBoard? = nil, now: Date = .now) -> WidgetBoard {
        let ticked = Dictionary(
            ((previous?.todo ?? []) + (previous?.notes.flatMap(\.rows) ?? []))
                .filter { $0.doneAt != nil && $0.shows(at: now) }.map { ($0.id, $0) },
            uniquingKeysWith: { a, _ in a })

        var tasks = store.board.tasks.filter { !$0.personal && ($0.completed == nil || ticked[$0.id] != nil) }
            .map { task in
                WidgetBoard.Row(
                    kind: .task, id: task.id, title: task.title, detail: "", owner: task.owner, due: task.due,
                    doneAt: task.completed == nil ? nil : ticked[task.id]?.doneAt)
            }
        // The ones with a date first, so a long list without dates doesn't push them out.
        tasks = tasks.filter { $0.due != nil }.sorted { $0.due! < $1.due! } + tasks.filter { $0.due == nil }

        let routines = store.board.routines.filter { !$0.paused }.map { routine in
            // A routine just ticked keeps its row as it was: its next turn may be the other person's.
            if !routine.due, let row = ticked[routine.id] { return row }
            return WidgetBoard.Row(
                kind: .routine, id: routine.id, title: routine.title, detail: routine.room, owner: routine.owner,
                due: routine.dueDay(at: now))
        }

        let notes = SpokenActions.lists(store).map { list in
            let open = list.checks.filter { !$0.checked || ticked[$0.id] != nil }
            // An entry linked to another note goes by its title there, as on the note's page.
            let linked = list.linkedID.flatMap { store.board.lists[id: $0] }.flatMap { $0.personal ? nil : $0 }
            return WidgetBoard.Note(
                id: list.id, title: list.title, icon: list.kindIcon,
                rows: open.prefix(WidgetBoard.limit).map { item in
                    WidgetBoard.Row(
                        kind: .item, id: item.id, title: item.linkedItemID.flatMap { linked?.items[id: $0]?.title } ?? item.title,
                        detail: item.detail,
                        doneAt: item.checked ? ticked[item.id]?.doneAt : nil)
                },
                more: open.dropFirst(WidgetBoard.limit).filter { !$0.checked }.count)
        }
        return WidgetBoard(
            first: store.board.household.first, todo: Array(tasks.prefix(WidgetBoard.limit)) + routines, notes: notes,
            events: events(store, now: now))
    }

    private struct Source: Equatable {
        var revision: Int, selected: Set<String>, readable: Bool, sample: Bool, members: [String], day: Date
    }
    /// The board is copied on every change to it, also while typing, so the calendars are read again only when they
    /// or the day have changed.
    private static var read: (source: Source, events: [WidgetBoard.Event]?)?

    /// The coming month, for an iPhone where the app isn't opened for a while.
    private static func events(_ store: NestStore, now: Date) -> [WidgetBoard.Event]? {
        let feed = CalendarFeed.shared
        let day = Calendar.current.startOfDay(for: now)
        let source = Source(
            revision: feed.revision, selected: feed.selected, readable: feed.canRead, sample: store.demo,
            members: [store.me, store.partner], day: day)
        if let read, read.source == source { return read.events }
        var events: [WidgetBoard.Event]?
        if feed.isSetUp(sample: store.demo) {
            let end = Calendar.current.date(byAdding: .day, value: 30, to: day)!
            events = feed.events(from: day, to: end, members: source.members, sample: store.demo)
                .sorted { $0.start < $1.start }.prefix(WidgetBoard.limit)
                .map { event in
                    WidgetBoard.Event(
                        id: event.id, title: event.title, start: event.start, end: event.end, allDay: event.allDay,
                        members: event.members, rgb: rgb(event.color))
                }
        }
        read = (source, events)
        return events
    }

    private static func rgb(_ color: Color) -> Int {
        let color = color.resolve(in: EnvironmentValues())
        return [color.red, color.green, color.blue].reduce(0) { $0 << 8 | Int((min(max($1, 0), 1) * 255).rounded()) }
    }
}
