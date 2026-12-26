import XCTest

@testable import Huushold

@MainActor
final class HomeThingTests: XCTestCase {
    private func day(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: .now)! }

    func testOrderPutsWhatFitsNowFirstAndLeavesOutThePartners() {
        var board = Board()
        let begun = WorkStep(title: "Begun", owner: "Anna", done: true)
        let hers = WorkStep(title: "Hers", owner: "Anna")
        let his = WorkStep(title: "His", owner: "Mikko")
        let tasks = [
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
        board.tasks = tasks
        board.routines = [
            Routine(title: "Shower", room: "Bathroom", owner: "Anna"),
            Routine(title: "Sheets", room: "Bedroom", owner: "Mikko"),
            Routine(title: "Counters", room: "Kitchen", owner: "Anna", lastDone: .now),
            Routine(title: "Paused", room: "Kitchen", owner: "Anna", paused: true),
        ]
        let titles = HomeThing.order(board, for: "Anna").map { thing -> String in
            switch thing {
            case .task(let id): board.tasks[id: id]!.title
            case .routine(let id): board.routines[id: id]!.title
            }
        }
        XCTAssertEqual(titles, ["Today and begun", "Late", "Shower", "Begun", "A step of hers in Mikko's", "Soon", "Undated", "Far"])
    }

    func testHomeShowsAFewAndFoldsTheRest() {
        var board = Board()
        let old = Date.now.addingTimeInterval(-86400)
        func title(_ thing: HomeThing) -> String {
            if case .task(let id) = thing { board.tasks[id: id]!.title } else { "" }
        }
        board.tasks = (1...5).map { NestTask(title: "\($0)", owner: "Anna", created: old.addingTimeInterval(Double($0))) }
            + [NestTask(title: "Mikko's", owner: "Mikko", created: old)]
        var home = HomeThing.home(board, for: "Anna")
        XCTAssertEqual(home.shown.map(title), ["1", "2", "3"])
        XCTAssertEqual(home.rest.map(title), ["4", "5", "Mikko's"])
        board.tasks.append(NestTask(title: "New", owner: "Mikko"))
        home = HomeThing.home(board, for: "Anna")
        XCTAssertEqual(home.shown.map(title), ["1", "2", "3", "New"], "what's just added doesn't vanish")
        XCTAssertEqual(HomeThing.home(board, for: "Anna", now: .now.addingTimeInterval(3600)).rest.count, 4)
        board.tasks = Array(board.tasks.prefix(4))
        home = HomeThing.home(board, for: "Anna")
        XCTAssertEqual(home.shown.count, 4, "a line for one more would save nothing")
        XCTAssertTrue(home.rest.isEmpty)
    }

    func testAnEmptyBoardHasNothingToOffer() {
        XCTAssertEqual(HomeThing.order(Board(), for: "Anna"), [])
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
