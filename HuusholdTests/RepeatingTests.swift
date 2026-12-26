import XCTest

@testable import Huushold

@MainActor
final class RepeatingTests: XCTestCase {
    private func at(_ day: Int, _ hour: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    private func bins(due: Date?, every days: Int = 7) -> NestTask {
        NestTask(
            title: "Bins out", owner: "Anna", due: due, steps: [WorkStep(title: "Glass", owner: "Anna")], thankedBy: "Mikko", repeatDays: days,
            comments: [TaskComment(author: "Mikko", text: "Full")])
    }

    func testTheNextRoundIsFreshAndDueAfterTheDayItWasDone() throws {
        let task = bins(due: at(2, 18))
        // On time, early, a little late and very late. The clocks change on 29 March in Finland.
        for (done, due) in [(at(2, 19), at(9, 18)), (at(1), at(9, 18)), (at(8, 23), at(9, 18)), (at(9, 8), at(16, 18)), (at(25), at(30, 18))] {
            XCTAssertEqual(task.next(after: done)?.due, due)
        }
        let next = try XCTUnwrap(task.next(after: at(2, 19)))
        XCTAssertNotEqual(next.id, task.id)
        XCTAssertEqual(next.id, task.nextID, "both phones make the same one")
        XCTAssertEqual(next.previous, task.id)
        XCTAssertNotEqual(next.nextID, next.id)
        XCTAssertEqual(next.repeatDays, 7)
        XCTAssertNil(next.completed)
        XCTAssertNil(next.comments)
        XCTAssertNil(next.thankedBy)
        XCTAssertEqual(bins(due: nil, every: 3).next(after: at(2, 19))?.due, at(5), "without a date, counted from the day it was done")
        XCTAssertNil(bins(due: at(2), every: 0).next(after: at(2)))
    }

    func testMonthsKeepTheirDay() throws {
        func date(_ month: Int, _ day: Int) -> Date {
            Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day, hour: 9))!
        }
        var rent = NestTask(title: "Rent", owner: "Anna", due: date(1, 31))
        rent.repeats = .months(1)
        var due: [Date?] = []
        for _ in 0..<4 {
            rent = try XCTUnwrap(rent.next(after: rent.due!))
            due.append(rent.due)
        }
        XCTAssertEqual(due, [date(2, 28), date(3, 31), date(4, 30), date(5, 31)])
        // Moved to another day by hand, that day counts.
        rent.due = date(6, 12)
        XCTAssertEqual(rent.next(after: date(6, 12))?.due, date(7, 12))
        XCTAssertEqual(rent.next(after: date(6, 3))?.due, date(7, 12), "early")
        XCTAssertEqual(rent.next(after: date(9, 12))?.due, date(10, 12), "late")
        XCTAssertEqual(rent.next(after: date(9, 10))?.due, date(9, 12), "late, with one still ahead")
        rent.repeats = .months(12)
        XCTAssertEqual(rent.next(after: date(6, 12))?.due, Calendar.current.date(byAdding: .year, value: 1, to: date(6, 12)))
    }

    func testRhythmsReadAsPeopleSayThem() {
        let names = [TaskRhythm.never, .days(1), .days(3), .days(7), .days(14), .months(1), .months(3), .months(12)].map(\.name)
        XCTAssertEqual(
            names, ["Never", "Every day", "Every 3 days", "Every week", "Every 2 weeks", "Every month", "Every 3 months", "Every year"])
    }

    func testFinishingBringsTheTaskBackAndReopeningTakesThatBack() throws {
        let store = NestStore(ephemeral: true)
        let task = bins(due: .now)
        store.board.tasks = [task]
        store.complete(task, quietly: true)
        store.complete(task, quietly: true)
        XCTAssertEqual(store.board.tasks.count, 2)
        let next = try XCTUnwrap(store.board.tasks[id: task.nextID])
        XCTAssertFalse(next.steps[0].done)
        XCTAssertTrue(store.board.tasks[id: task.id]!.steps[0].done)
        store.reopen(task.id)
        XCTAssertEqual(store.board.tasks.map(\.id), [task.id])

        store.complete(task, quietly: true)
        store.board.tasks[id: task.nextID]?.notes = "Changed"
        store.reopen(task.id)
        XCTAssertEqual(store.board.tasks.count, 2, "one someone has changed stays")
        store.complete(task, quietly: true)
        XCTAssertEqual(store.board.tasks.count, 2)
        XCTAssertEqual(store.board.tasks[id: task.nextID]?.notes, "Changed")
    }

    func testAskFinishesARepeatingTaskAndUndoTakesBothBack() throws {
        let store = NestStore(ephemeral: true)
        let task = bins(due: .now)
        store.board.tasks = [task]
        let run = AgentRun(store: store, personal: false)
        let notes = run.context(question: "", attachedList: nil, attachedTask: nil)
        let line = try XCTUnwrap(notes.split(separator: "\n").first { $0.contains("“Bins out”") })
        let ref = String(line.split(separator: " ")[0])
        XCTAssertTrue(run.perform("complete_task", arguments: #"{"task":"\#(ref)"}"#).contains("the next one is t"))
        XCTAssertEqual(store.board.tasks.count, 2)
        let reply = ChatLine(author: "Huushold", text: "Done.", personal: false, assistant: true, actions: run.log())
        store.board.messages.append(reply)
        store.undoActions(of: reply.id)
        XCTAssertEqual(store.board.tasks, [task])
    }
}
