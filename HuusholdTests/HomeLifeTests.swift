import XCTest

@testable import Huushold

@MainActor
final class HomeLifeTests: XCTestCase {
    private func day(_ days: Int, from now: Date = .now) -> Date { Calendar.current.date(byAdding: .day, value: days, to: now)! }

    func testEveryKindComesBackFromItsRecord() throws {
        var board = Board.example()
        let duty = Duty(title: "Hobbies", owner: "Anna", pieces: ["Pack the bag"], created: Date(timeIntervalSince1970: 1))
        board.duties = [duty]
        board.tasks[0].duty = duty.id
        board.tasks[0].help = .ask
        board.letters = [Letter(to: "Daycare", by: "Anna", ideas: [.init(who: "Mikko", text: "Thursday doesn’t work")], created: Date(timeIntervalSince1970: 2))]
        board.affairs = [Affair(group: .insurance, title: "Home insurance", price: 264, yearly: true, due: "2027-03-01", owner: "Mikko", added: Date(timeIntervalSince1970: 3))]
        board.people = [Person(name: "Ella", facts: [.init(name: "Size", value: "128")], added: Date(timeIntervalSince1970: 4))]
        board.weekNotes = [WeekNote(by: "Anna", words: "A full week", at: Date(timeIntervalSince1970: 5))]
        board.weeks = [WeekRecord(id: "2026-12-21", lit: [0, 2])]
        board.laundry = Laundry(owner: "Anna", days: [1, 3])
        board.setup = HomeSetup(display: .init())
        let rows = try BoardCodec.encode(board, previous: [])
        let opened = try BoardCodec.decode(rows)
        XCTAssertEqual(opened.duties, board.duties)
        XCTAssertEqual(opened.tasks.first { $0.id == board.tasks[0].id }?.help, .ask)
        XCTAssertEqual(opened.letters, board.letters)
        XCTAssertEqual(opened.affairs, board.affairs)
        XCTAssertEqual(opened.people, board.people)
        XCTAssertEqual(opened.weekNotes, board.weekNotes)
        XCTAssertEqual(opened.weeks, board.weeks)
        XCTAssertEqual(opened.laundry, board.laundry)
        XCTAssertEqual(opened.setup, board.setup)
        // Nothing is written again when nothing changed.
        XCTAssertEqual(Set(try BoardCodec.encode(opened, previous: rows).map(\.modified)), Set(rows.map(\.modified)))
    }

    func testTasksAndRoutinesSavedBeforeStillLoad() throws {
        let task = Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","owner":"Anna","personal":false,"area":"Household","notes":"","steps":[],"created":0,"repeatDays":0}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(NestTask.self, from: task).duty)
        let routine = Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","room":"Hall","owner":"Anna","minutes":5,"interval":3,"alternating":false,"paused":false}"#.utf8)
        XCTAssertTrue(try JSONDecoder().decode(Routine.self, from: routine).due)
    }

    func testAWeekdayRoutineIsDueFromItsDayUntilDone() {
        let now = Date.now
        let today = Routine.weekday(of: now)
        var routine = Routine(title: "Dust", room: "Hall", owner: "Anna", started: day(-20), days: [today])
        XCTAssertTrue(routine.isDue(at: now))
        routine.lastDone = now
        XCTAssertFalse(routine.isDue(at: now))
        XCTAssertFalse(routine.isDue(at: day(6)))
        XCTAssertTrue(routine.isDue(at: day(7)))
        // A missed one waits.
        XCTAssertTrue(routine.isDue(at: day(9)))
        routine.days = [(today + 1) % 7]
        routine.lastDone = day(-1)
        XCTAssertFalse(routine.isDue(at: now))
    }

    func testTakingARoutineOnceGivesTheNextTurnBack() {
        let store = NestStore(ephemeral: true)
        store.board.routines = [Routine(title: "Vacuum", room: "Hall", owner: store.me, heavy: .now, helping: store.partner)]
        store.finishRoutine(store.board.routines[0])
        XCTAssertEqual(store.board.routines[0].owner, store.partner)
        XCTAssertNil(store.board.routines[0].helping)
        XCTAssertNil(store.board.routines[0].heavy)
    }

    func testANoticeNamesWhatItsAbout() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let notice = Notice(category: .routine, about: UUID().uuidString, title: "Dust", body: "", at: at)
        let read = Notice.read(notice.id)
        XCTAssertEqual(read?.category, .routine)
        XCTAssertEqual(read?.about, notice.about)
        XCTAssertEqual(read?.at, at)
        XCTAssertNil(Notice.read("task-due-1"))
    }

    func testTheHomesDevicesStayOutOfTheHistory() throws {
        let store = NestStore(ephemeral: true)
        store.board.setup = HomeSetup(bridge: .init(name: "Computer", address: "http://localhost", token: "secret"))
        XCTAssertFalse(store.board.history.contains { $0.record.contains("setup") })
        store.board.duties = []  // The sample has some.
        store.board.duties = [Duty(title: "Hobbies", owner: store.me)]
        XCTAssertEqual(store.board.history.first?.kind, .added)
        XCTAssertTrue(History.restore(store.board.history[0], in: &store.board))
        XCTAssertTrue(store.board.duties.isEmpty)
    }
}
