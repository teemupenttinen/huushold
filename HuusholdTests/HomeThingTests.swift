import XCTest

@testable import Huushold

@MainActor
final class HomeThingTests: XCTestCase {
    private func day(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: .now)! }

    func testTodayGroupUsesProgressOrTimeWithoutRepeatingTheDay() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var task = NestTask(title: "Pack", owner: "Anna", due: today)
        XCTAssertNil(TaskRow.todayDetail(task))
        let afternoon = try XCTUnwrap(calendar.date(bySettingHour: 14, minute: 30, second: 0, of: today))
        task.due = afternoon
        XCTAssertEqual(TaskRow.todayDetail(task), afternoon.formatted(.dateTime.hour().minute()))
        task.steps = [WorkStep(title: "Shoes", owner: "Anna", done: true), WorkStep(title: "Towel", owner: "Mikko")]
        XCTAssertEqual(TaskRow.todayDetail(task), String(localized: "\(1) of \(2) done"))
        task.completed = .now
        XCTAssertNil(TaskRow.todayDetail(task))
        task.completed = nil
        task.due = day(1)
        XCTAssertNil(TaskRow.todayDetail(task))
    }

    func testEachSectionPrioritizesMyWorkAndKeepsThePartnersReachable() {
        var board = Board()
        let begun = WorkStep(title: "Begun", owner: "Anna", done: true)
        let hers = WorkStep(title: "Hers", owner: "Anna")
        let his = WorkStep(title: "His", owner: "Mikko")
        board.tasks = [
            NestTask(title: "Far", owner: "Anna", due: day(30)),
            NestTask(title: "Undated", owner: "Anna"),
            NestTask(title: "Soon", owner: "Anna", due: day(2)),
            NestTask(title: "Begun", owner: "Anna", steps: [begun, hers]),
            NestTask(title: "Late", owner: "Anna", due: day(-3)),
            NestTask(title: "Today and begun", owner: "Anna", due: .now, steps: [begun]),
            NestTask(title: "Mikko's", owner: "Mikko", due: .now),
            NestTask(title: "Waits for Mikko", owner: "Anna", due: .now, steps: [begun, his]),
            NestTask(title: "A step of hers in Mikko's", owner: "Mikko", due: day(1), steps: [his, hers]),
            NestTask(title: "Finished", owner: "Anna", due: .now, completed: .now),
        ]
        for index in board.tasks.indices { board.tasks[index].created = day(-1) }
        board.routines = [
            Routine(title: "Shower", room: "Bathroom", owner: "Anna"),
            Routine(title: "Sheets", room: "Bedroom", owner: "Mikko"),
            Routine(title: "Counters", room: "Kitchen", owner: "Anna", lastDone: .now),
            Routine(title: "Paused", room: "Kitchen", owner: "Anna", paused: true),
        ]
        let tasks = HomeThing.tasks(board, for: "Anna")
        XCTAssertEqual(tasks.items.map(\.title), [
            "Today and begun", "Late", "Begun", "A step of hers in Mikko's", "Soon", "Undated", "Far",
            "Mikko's", "Waits for Mikko",
        ])
        let routines = HomeThing.routines(board, for: "Anna")
        XCTAssertEqual(routines.rows().map(\.title), ["Shower", "Sheets"])
        XCTAssertEqual(routines.totalMinutes, 20, "paused and already finished routines do not count")
        XCTAssertEqual(HomeThing.routines(board, for: "Mikko").rows().first?.title, "Sheets")
    }

    func testHomeShowsAFewAndFoldsTheRest() {
        var board = Board()
        let old = Date.now.addingTimeInterval(-86400)
        board.tasks = (1...5).map { NestTask(title: "\($0)", owner: "Anna", created: old.addingTimeInterval(Double($0))) }
            + [NestTask(title: "Mikko's", owner: "Mikko", created: old)]
        var home = HomeThing.tasks(board, for: "Anna")
        XCTAssertEqual(home.rows().map(\.title), ["1", "2", "3"])
        XCTAssertEqual(home.rows(expanded: true).suffix(3).map(\.title), ["4", "5", "Mikko's"])
        board.tasks.append(NestTask(title: "New", owner: "Mikko"))
        home = HomeThing.tasks(board, for: "Anna")
        XCTAssertEqual(home.rows().map(\.title), ["1", "2", "3", "New"], "what's just added doesn't vanish")
        XCTAssertEqual(HomeThing.tasks(board, for: "Anna", now: .now.addingTimeInterval(3600)).hiddenCount, 4)
        board.tasks = Array(board.tasks.prefix(4))
        home = HomeThing.tasks(board, for: "Anna")
        XCTAssertEqual(home.rows().count, 4, "a line for one more would save nothing")
        XCTAssertEqual(home.hiddenCount, 0)
    }

    func testBusySectionsFoldIndependentlyAndCountAllDueMinutes() {
        let old = day(-5)
        var board = Board()
        board.tasks = (1...5).map { NestTask(title: "Task \($0)", owner: "Anna", created: old) }
        board.routines = (1...5).map { Routine(title: "Turn \($0)", room: "Kitchen", owner: "Mikko", minutes: $0 * 5) }
        let tasks = HomeThing.tasks(board, for: "Anna")
        let routines = HomeThing.routines(board, for: "Anna")
        XCTAssertEqual(tasks.hiddenCount, 2)
        XCTAssertEqual(routines.hiddenCount, 2)
        XCTAssertEqual(routines.rows().map(\.title), ["Turn 1", "Turn 2", "Turn 3"])
        XCTAssertEqual(routines.rows(expanded: true).count, 5)
        XCTAssertEqual(routines.totalMinutes, 75)
        board.routines[0].lastDone = .now
        let remaining = HomeThing.routines(board, for: "Anna")
        XCTAssertEqual(remaining.totalMinutes, 70)
        XCTAssertEqual(remaining.rows().count, 4)
        XCTAssertEqual(HomeThing.tasks(board, for: "Anna").rows(), tasks.rows())
    }

    func testAnEmptyBoardHasNothingToOffer() {
        XCTAssertTrue(HomeThing.tasks(Board(), for: "Anna").rows().isEmpty)
        let routines = HomeThing.routines(Board(), for: "Anna")
        XCTAssertTrue(routines.rows().isEmpty)
        XCTAssertEqual(routines.totalMinutes, 0)
    }

    func testDoneTodayIsOnlyToday() {
        let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        let earlier = now.addingTimeInterval(-3600)
        let yesterday = now.addingTimeInterval(-24 * 3600)
        var board = Board()
        board.tasks = [
            NestTask(title: "Now", owner: "Mikko", completed: now), NestTask(title: "Yesterday", owner: "Anna", completed: yesterday),
            NestTask(title: "Open", owner: "Anna"),
        ]
        board.routines = [
            Routine(title: "Earlier", room: "Kitchen", owner: "Anna", lastDone: earlier),
            Routine(title: "Before", room: "Kitchen", owner: "Anna", lastDone: yesterday),
            Routine(title: "Never", room: "Kitchen", owner: "Anna"),
        ]
        XCTAssertEqual(HomeThing.done(board, on: now), [.task(board.tasks[0].id), .routine(board.routines[0].id)])
    }
}
