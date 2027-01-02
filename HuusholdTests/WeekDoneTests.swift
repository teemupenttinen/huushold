import XCTest

@testable import Huushold

@MainActor
final class WeekDoneTests: XCTestCase {
    /// Monday 7 December 2026.
    private let monday = Day.date("2026-12-07")!

    private func at(_ day: Int, _ hour: Int) -> Date {
        Day.calendar.date(byAdding: .hour, value: hour, to: Day.calendar.date(byAdding: .day, value: day, to: monday)!)!
    }

    private func board() -> Board {
        var board = Board()
        board.household.first = "Anna"
        board.household.second = "Mikko"
        return board
    }

    private func entry(_ before: Routine, _ after: Routine, by author: String, at date: Date) throws -> HistoryEntry {
        HistoryEntry(
            at: date, author: author, record: "home-routine-\(after.id)", kind: .edited, summary: "",
            before: try JSONEncoder().encode(BoardCodec.Piece.routine(before)),
            after: try JSONEncoder().encode(BoardCodec.Piece.routine(after)), personal: false)
    }

    func testAWeekStartsOnMondayAndIsOfferedFromSundayEveningToFriday() {
        XCTAssertEqual(WeekDone.start(of: at(6, 23)), monday)
        XCTAssertNil(WeekDone.offered(at(6, 17)))
        XCTAssertEqual(WeekDone.offered(at(6, 18)), monday)
        XCTAssertEqual(WeekDone.offered(at(7, 8)), monday)
        XCTAssertEqual(WeekDone.offered(at(11, 8)), monday)
        XCTAssertNil(WeekDone.offered(at(12, 8)))
        XCTAssertEqual(WeekDone.number(of: monday), 50)
    }

    func testTasksLightTheirDays() {
        var board = self.board()
        var together = NestTask(title: "Pack", owner: "Anna", completed: at(2, 10))
        together.completedBy = "Anna"
        together.steps = [WorkStep(title: "Bags", owner: "Mikko", done: true, doneBy: "Mikko")]
        var weekly = NestTask(title: "Bins", owner: "Mikko", completed: at(4, 10))
        weekly.repeats = .days(7)
        let secret = NestTask(title: "Gift", owner: "Anna", personal: true, completed: at(5, 10))
        let later = NestTask(title: "Next week", owner: "Anna", completed: at(7, 10))
        board.tasks = [together, weekly, secret, later]
        let week = WeekDone.week(board, from: monday, now: at(7, 9))
        XCTAssertEqual(week.lit, [2, 4])
        XCTAssertEqual(week.deeds(on: 2).first?.who, ["Anna", "Mikko"])
        XCTAssertEqual(week.gone.map(\.title), ["Pack"])
        XCTAssertNil(week.fresh)
    }

    func testARoutineIsCountedOnceADay() throws {
        var board = self.board()
        let old = Routine(title: "Vacuum", room: "Hall", owner: "Anna", minutes: 15, lastDone: at(-5, 12))
        var first = old
        first.lastDone = at(1, 18)
        var second = first
        second.lastDone = at(6, 18)
        board.routines = [second]
        board.history = [try entry(first, second, by: "Mikko", at: at(6, 18)), try entry(old, first, by: "Anna", at: at(1, 18))]
        let week = WeekDone.week(board, from: monday, now: at(7, 9))
        XCTAssertEqual(week.lit, [1, 6])
        XCTAssertEqual(week.deeds.map(\.who), [["Anna"], ["Mikko"]])
        XCTAssertEqual(week.starts(of: "Anna"), 1)
        let fresh = try XCTUnwrap(week.fresh)
        XCTAssertEqual(fresh.with, 1, accuracy: 0.001)
        XCTAssertEqual(fresh.without, 0, accuracy: 0.001)
    }

    func testWhatCannotBeKnownIsLeftOut() {
        var board = self.board()
        board.routines = [Routine(title: "Vacuum", room: "Hall", owner: "Anna", lastDone: at(3, 18))]
        let week = WeekDone.week(board, from: monday, now: at(7, 9))
        XCTAssertEqual(week.lit, [3])
        XCTAssertEqual(week.deeds.first?.who, [])
        XCTAssertNil(week.fresh)
    }

    func testEarlierWeeksCombineWhatWasKeptAndWhatWasDone() {
        var board = self.board()
        board.tasks = [NestTask(title: "Call", owner: "Anna", completed: at(0, 10))]
        board.weeks = [WeekRecord(id: "2026-11-30", lit: [2], moment: "Snow"), WeekRecord(id: "2026-07-06", lit: [1])]
        let weeks = WeekDone.weeks(board, now: at(8, 9))
        XCTAssertEqual(weeks.map(\.id), ["2026-12-07", "2026-11-30", "2026-07-06"])
        XCTAssertEqual(weeks[1].moment, "Snow")
    }

    func testKeepingAndThankingLeaveTheOthersAlone() throws {
        let store = NestStore(ephemeral: true)
        store.board.weeks = []
        var task = NestTask(title: "Boots", owner: store.partner, completed: at(3, 10))
        task.completedBy = store.partner
        store.board.tasks.append(task)
        let week = WeekDone.week(store.board, from: monday)
        store.board.weeks.append(WeekRecord(id: week.id, lit: [5], thanks: ["task-other"]))
        let deed = try XCTUnwrap(week.deeds.first { $0.what == .task(task.id) })
        store.thank(deed, in: week, true)
        XCTAssertTrue(store.isThanked(deed, in: week))
        let memories = store.board.memories.count
        store.keep(week, moment: " First snow ")
        store.keep(week, moment: "First snow")
        let record = try XCTUnwrap(store.board.weeks[id: week.id])
        XCTAssertEqual(record.lit, [3, 5])
        XCTAssertEqual(record.moment, "First snow")
        XCTAssertEqual(record.thanks, ["task-other", deed.id])
        XCTAssertEqual(store.board.memories.count, memories + 1)
        store.thank(deed, in: week, false)
        XCTAssertFalse(store.isThanked(deed, in: week))
    }
}
