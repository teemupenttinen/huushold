import XCTest

@testable import Huushold

@MainActor
final class WidgetTests: XCTestCase {
    /// Wednesday 23 December 2026 in local time.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 23) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func store() -> NestStore { NestStore(ephemeral: true) }

    func testPrivateItemsNeverReachTheWidgets() throws {
        let store = store()
        store.board.tasks.append(NestTask(title: "Secret present", owner: store.me, personal: true, due: .now))
        store.board.lists.append(NestList(title: "Secret note", personal: true, items: [ListItem(title: "Secret ring")]))
        let json = String(decoding: try JSONEncoder().encode(WidgetFeed.board(store)), as: UTF8.self)
        XCTAssertTrue(json.contains("Book the daycare meeting"))
        XCTAssertFalse(json.contains("Secret"))
        XCTAssertFalse(json.contains("Gift ideas"))
    }

    func testWhatIsDueComesFirst() {
        func row(_ title: String, _ due: Date? = nil, _ kind: WidgetBoard.Kind = .task) -> WidgetBoard.Row {
            WidgetBoard.Row(kind: kind, id: UUID(), title: title, due: due)
        }
        let board = WidgetBoard(
            first: "Anna",
            todo: [
                row("Far", at(9, day: 31)), row("Undated"), row("Tomorrow", at(9, day: 24)), row("Routine", at(0), .routine),
                row("Today", at(18)), row("Overdue", at(9, day: 20)), row("Routine later", at(0, day: 25), .routine),
            ], notes: [])
        XCTAssertEqual(
            board.todo(at: at(12)).map(\.title), ["Overdue", "Today", "Routine", "Tomorrow", "Undated", "Far"])
        XCTAssertEqual(board.dueCount(at: at(12)), 3)
        // The next day needs nothing from the app.
        XCTAssertEqual(
            board.todo(at: at(1, day: 25)).map(\.title),
            ["Overdue", "Today", "Tomorrow", "Routine", "Routine later", "Far", "Undated"])
        XCTAssertEqual(board.moments(after: at(12)), [at(12), at(0, day: 24), at(0, day: 25), at(0, day: 26)])
    }

    func testEventsShowUntilTheyEnd() throws {
        func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> WidgetBoard.Event {
            WidgetBoard.Event(id: title, title: title, start: start, end: end, allDay: allDay)
        }
        var board = WidgetBoard(first: "Anna", todo: [], notes: [])
        XCTAssertNil(board.events(at: at(12)), "no calendar chosen")
        board.events = [
            event("Over", at(9), at(10)), event("Concert", at(17), at(18)), event("Trip", at(0, day: 22), at(0, day: 25), allDay: true),
            event("Breakfast", at(8, day: 24), at(9, day: 24)), event("Christmas Eve", at(0, day: 24), at(0, day: 25), allDay: true),
        ]
        XCTAssertEqual(board.events(at: at(12))?.map(\.title), ["Trip", "Concert", "Christmas Eve", "Breakfast"])
        XCTAssertEqual(board.events(at: at(18))?.first?.title, "Trip")
        XCTAssertEqual(board.events(at: at(18))?.contains { $0.title == "Concert" }, false)
        XCTAssertEqual(
            board.moments(after: at(12)), [at(12), at(18), at(0, day: 24), at(9, day: 24), at(0, day: 25), at(0, day: 26)])
    }

    func testEventsComeFromTheChosenCalendarsWithoutTheirNotes() throws {
        let picked = CalendarFeed.shared.selected
        CalendarFeed.shared.selected = []
        defer { CalendarFeed.shared.selected = picked }
        let store = store()
        let board = WidgetFeed.board(store)
        XCTAssertEqual(board.events?.contains { $0.title.contains("winter concert") }, true)
        let json = String(decoding: try JSONEncoder().encode(board), as: UTF8.self)
        XCTAssertFalse(json.contains("indoor shoes"))
        XCTAssertFalse(json.contains("School hall"))
    }

    func testACopyFromBeforeEventsStillOpens() throws {
        let old = Data(#"{"first":"Anna","todo":[],"notes":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(WidgetBoard.self, from: old).events)
    }

    func testGroceriesIsTheFirstNoteAndShowsWhatIsLeft() throws {
        let board = WidgetFeed.board(store())
        let first = try XCTUnwrap(board.notes.first)
        XCTAssertEqual(first.title, "Groceries")
        XCTAssertEqual(first.rows.map(\.title), ["Clementines", "Baby spinach", "Avocados", "Oat milk", "Coffee beans"])
        XCTAssertEqual(first.left, 5)
        XCTAssertFalse(board.notes.contains { $0.title.contains("schedule") }, "nothing to tick in it")
    }

    func testATickedEntryStaysAMomentAndCanBeTakenBack() throws {
        let store = store()
        var board = WidgetFeed.board(store)
        let id = board.notes[0].rows[0].id
        let tick = WidgetTick(kind: .item, id: id, done: true)
        board.apply(tick)
        WidgetFeed.apply(tick, to: store)
        XCTAssertEqual(store.board.lists.first { $0.kind == .groceries }?.items[id: id]?.checked, true)

        let after = WidgetFeed.board(store, previous: board)
        XCTAssertEqual(after.notes[0].rows.first?.id, id, "still there")
        XCTAssertEqual(after.notes[0].left, 4)
        XCTAssertFalse(after.notes[0].rows(at: tick.at.addingTimeInterval(11)).contains { $0.id == id }, "then it leaves")
        XCTAssertTrue(after.moments(after: tick.at).contains(tick.at.addingTimeInterval(10)))
        XCTAssertFalse(
            WidgetFeed.board(store, previous: board, now: tick.at.addingTimeInterval(11)).notes[0].rows.contains { $0.id == id })

        WidgetFeed.apply(WidgetTick(kind: .item, id: id, done: false), to: store)
        XCTAssertNil(WidgetFeed.board(store, previous: after).notes[0].rows[0].doneAt)
        XCTAssertEqual(WidgetFeed.board(store).notes[0].left, 5)
    }

    func testTickingATaskOrRoutineSavesItWithoutTheCelebration() throws {
        let store = store()
        let task = try XCTUnwrap(store.board.tasks.first { $0.completed == nil })
        let when = Date.now.addingTimeInterval(-600)
        WidgetFeed.apply(WidgetTick(kind: .task, id: task.id, done: true, at: when), to: store)
        XCTAssertEqual(store.board.tasks[id: task.id]?.completed, when)
        XCTAssertNil(store.finished)
        WidgetFeed.apply(WidgetTick(kind: .task, id: task.id, done: false), to: store)
        XCTAssertEqual(store.board.tasks[id: task.id], task)

        let routine = try XCTUnwrap(store.board.routines.first { $0.alternating && $0.due })
        let tick = WidgetTick(kind: .routine, id: routine.id, done: true)
        WidgetFeed.apply(tick, to: store)
        let next = store.board.routines[id: routine.id]
        XCTAssertEqual(next?.owner == routine.owner, false, "the other person's turn")
        WidgetFeed.apply(tick, to: store)
        XCTAssertEqual(store.board.routines[id: routine.id], next, "a second tick doesn't skip a turn")
    }

    func testAPrivateItemCannotBeTicked() {
        let store = store()
        let task = NestTask(title: "Mine", owner: store.me, personal: true)
        store.board.tasks.append(task)
        WidgetFeed.apply(WidgetTick(kind: .task, id: task.id, done: true), to: store)
        XCTAssertNil(store.board.tasks[id: task.id]?.completed)
    }

    func testTicksWaitInTheSharedFolderInOrder() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let folder = WidgetFolder(url: url)
        let first = WidgetTick(kind: .item, id: UUID(), done: true, at: at(12))
        let second = WidgetTick(kind: .item, id: first.id, done: false, at: at(12, 1))
        try folder.add(second)
        try folder.add(first)
        let board = WidgetFeed.board(store())
        folder.write(board)
        XCTAssertEqual(folder.takeTicks(), [first, second])
        XCTAssertEqual(folder.takeTicks(), [])
        XCTAssertEqual(folder.read()?.notes.map(\.title), board.notes.map(\.title))
        folder.write(nil)
        XCTAssertNil(folder.read())
    }

    func testAWidgetTapOpensItsPage() async throws {
        let store = store()
        let list = try XCTUnwrap(WidgetFeed.board(store).notes.first)
        store.open(list.url)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(store.path, [.list(list.id)])
        store.tab = .household
        store.open(WidgetBoard.todayURL)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(store.path, [])
        XCTAssertEqual(store.tab, .home)
        store.open(WidgetBoard.calendarURL)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(store.path, [.calendar])
    }
}
