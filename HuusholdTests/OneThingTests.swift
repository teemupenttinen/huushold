import XCTest

@testable import Huushold

@MainActor
final class OneThingTests: XCTestCase {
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
        let titles = OneThing.order(board, for: "Anna").map { thing -> String in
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
        func title(_ thing: OneThing) -> String {
            if case .task(let id) = thing { board.tasks[id: id]!.title } else { "" }
        }
        board.tasks = (1...5).map { NestTask(title: "\($0)", owner: "Anna", created: old.addingTimeInterval(Double($0))) }
            + [NestTask(title: "Mikko's", owner: "Mikko", created: old)]
        var home = OneThing.home(board, for: "Anna")
        XCTAssertEqual(home.shown.map(title), ["1", "2", "3"])
        XCTAssertEqual(home.rest.map(title), ["4", "5", "Mikko's"])
        board.tasks.append(NestTask(title: "New", owner: "Mikko"))
        home = OneThing.home(board, for: "Anna")
        XCTAssertEqual(home.shown.map(title), ["1", "2", "3", "New"], "what's just added doesn't vanish")
        XCTAssertEqual(OneThing.home(board, for: "Anna", now: .now.addingTimeInterval(3600)).rest.count, 4)
        board.tasks = Array(board.tasks.prefix(4))
        home = OneThing.home(board, for: "Anna")
        XCTAssertEqual(home.shown.count, 4, "a line for one more would save nothing")
        XCTAssertTrue(home.rest.isEmpty)
    }

    func testAnEmptyBoardHasNothingToOffer() {
        XCTAssertEqual(OneThing.order(Board(), for: "Anna"), [])
    }

    func testThePartOfATaskThatsLeft() {
        var task = NestTask(title: "Book", owner: "Anna")
        XCTAssertEqual(task.part(for: "Anna"), .whole)
        XCTAssertEqual(task.part(for: "Mikko"), .partner)
        task.begin(with: "  Open the laptop ", for: "Anna")
        XCTAssertEqual(task.steps.map(\.title), ["Open the laptop"])
        XCTAssertEqual(task.part(for: "Anna"), .step(task.steps[0]))
        task.steps[0].done = true
        XCTAssertEqual(task.part(for: "Anna"), .check, "a ticked first step doesn't finish the task by itself")
        task.begin(with: "Call them", for: "Anna")
        task.begin(with: "Find the number", for: "Anna")
        task.begin(with: "   ", for: "Anna")
        XCTAssertEqual(task.steps.map(\.title), ["Open the laptop", "Find the number", "Call them"])
    }

    func testSmallerStepsTakeThePlaceOfTheBigOne() {
        let done = WorkStep(title: "Done", owner: "Anna", done: true)
        let big = WorkStep(title: "Big", owner: "Anna")
        let last = WorkStep(title: "Last", owner: "Mikko")
        var task = NestTask(title: "Task", owner: "Anna", steps: [done, big, last])
        task.split(big.id, into: ["One", " ", "Two"], for: "Anna")
        XCTAssertEqual(task.steps.map(\.title), ["Done", "One", "Two", "Last"])
        let before = task
        task.split(big.id, into: ["Again"], for: "Anna")
        task.split(done.id, into: ["Again"], for: "Anna")
        task.split(nil, into: ["Again"], for: "Anna")
        XCTAssertEqual(task, before, "what's done, gone or already split stays as it is")
        var whole = NestTask(title: "Whole", owner: "Anna")
        whole.split(nil, into: ["One", "Two"], for: "Anna")
        XCTAssertEqual(whole.steps.map(\.title), ["One", "Two"])
    }

    func testTheTimeLeftIsInWholeMinutes() {
        let now = Date.now
        XCTAssertEqual(OneThing.left(until: now.addingTimeInterval(300), now: now), "About 5 minutes left")
        XCTAssertEqual(OneThing.left(until: now.addingTimeInterval(61), now: now), "About 2 minutes left")
        XCTAssertEqual(OneThing.left(until: now.addingTimeInterval(20), now: now), "Less than a minute left")
    }

    func testOnlyThisTaskIsSentAndTheAnswerIsChecked() throws {
        let step = WorkStep(title: "Email the teacher", owner: "Anna")
        let task = NestTask(
            title: "Book the meeting", owner: "Anna", notes: "Before Friday", steps: [WorkStep(title: "Check dates", owner: "Anna", done: true), step],
            comments: [TaskComment(author: "Mikko", text: "Not on Thursday")])
        let input = try XCTUnwrap(SmallSteps.body(task, step: step)["input"] as? String)
        XCTAssertEqual(
            input, "Task: Book the meeting\nDescription: Before Friday\nAlready done: Check dates\nSplit this: Email the teacher")
        XCTAssertEqual(try SmallSteps.decode(#"{"steps":["Open mail"," ","Write","Read","Send","Extra"]}"#), ["Open mail", "Write", "Read", "Send"])
        XCTAssertThrowsError(try SmallSteps.decode(#"{"steps":[]}"#))
        XCTAssertThrowsError(try SmallSteps.decode("no"))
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
        XCTAssertEqual(OneThing.done(board, on: now), [.task(board.tasks[0].id), .routine(board.routines[0].id)])
    }
}
