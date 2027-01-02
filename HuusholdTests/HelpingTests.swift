import XCTest

@testable import Huushold

@MainActor
final class HelpingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)
    private func day(_ count: Int) -> Date { Day.calendar.date(byAdding: .day, value: count, to: now)! }

    /// A store with nothing in it but the two people.
    private func home() -> NestStore {
        let store = NestStore(ephemeral: true)
        store.board.tasks = []
        store.board.routines = []
        store.board.duties = []
        store.board.weekNotes = []
        return store
    }

    func testAskingComesFirstThenWaitingThenWhatIsDueSoon() {
        let store = home()
        let other = store.partner
        let duty = Duty(title: "Hobbies", owner: other)
        store.board.duties = [duty]
        store.board.tasks = [
            NestTask(title: "Later", owner: other, due: day(10), duty: duty.id),
            NestTask(title: "Soon", owner: other, due: day(1), duty: duty.id),
            NestTask(title: "Waits", owner: other, duty: duty.id, waiting: day(-6)),
            NestTask(title: "Asks", owner: other, help: .ask),
            NestTask(title: "No hurry", owner: other, duty: duty.id),
        ]
        XCTAssertEqual(store.board.helpfulTasks(for: store.me, now: now).map(\.task.title), ["Asks", "Waits", "Soon", "Later"])
        XCTAssertEqual(store.board.helpfulTasks(for: store.me, now: now).map(\.rank), [0, 20, 41, 50])
        // Nothing of one's own is offered to oneself.
        XCTAssertTrue(store.board.helpfulTasks(for: other, now: now).isEmpty)
    }

    func testAHeavyResponsibilityComesSooner() {
        let store = home()
        let duty = Duty(title: "Hobbies", owner: store.partner, heavy: true)
        let task = NestTask(title: "No hurry", owner: store.partner, duty: duty.id)
        store.board.duties = [duty]
        store.board.tasks = [task]
        XCTAssertEqual(store.board.helpReason(task, for: store.me, now: now)?.rank, 75)
        XCTAssertEqual(store.board.helpReason(task, for: store.me, now: now)?.text, "")
    }

    func testWhatIsInHandIsLeftAlone() {
        let store = home()
        let (me, other) = (store.me, store.partner)
        let duty = Duty(title: "Hobbies", owner: other)
        let own = Duty(title: "Car", owner: other, own: true)
        store.board.duties = [duty, own]
        let tasks = [
            NestTask(title: "Alone", owner: other, due: day(0), duty: own.id),
            NestTask(title: "Myself", owner: other, due: day(0), duty: duty.id, help: .own),
            NestTask(title: "Doing", owner: other, due: day(0), duty: duty.id, doing: true),
            NestTask(title: "Everyday", owner: other, due: day(0)),
            NestTask(title: "Taken", owner: other, due: day(0), duty: duty.id, helping: me),
            NestTask(title: "Done", owner: other, due: day(0), completed: now, duty: duty.id),
            NestTask(title: "Mine", owner: me, due: day(0), duty: duty.id),
            NestTask(title: "Half", owner: other, due: day(0), steps: [WorkStep(title: "Part", owner: me)], duty: duty.id),
        ]
        for task in tasks { XCTAssertNil(store.board.helpReason(task, for: me, now: now), task.title) }
        // What's open is still on the responsibility's page, whatever help is wanted.
        store.board.tasks = tasks
        XCTAssertEqual(store.board.openTasks(in: own.id).map(\.title), ["Alone"])
        XCTAssertTrue(store.board.openTasks(in: duty.id).contains { $0.title == "Myself" })
    }

    func testTakingATaskTakesItsStepsAndUndoGivesThemBack() {
        let store = home()
        let (me, other) = (store.me, store.partner)
        let steps = [
            WorkStep(title: "Open", owner: other), WorkStep(title: "Done", owner: other, done: true), WorkStep(title: "Mine already", owner: me),
        ]
        let task = NestTask(title: "Shoes", owner: other, steps: steps, help: .ask, doing: true)
        store.board.tasks = [task]
        store.helping.take(task: task.id, in: store)
        let taken = store.board.tasks[0]
        XCTAssertEqual(taken.owner, me)
        XCTAssertEqual(taken.helping, other)
        XCTAssertNil(taken.doing)
        XCTAssertEqual(taken.steps.map(\.owner), [me, other, me])
        XCTAssertEqual(store.board.helpedTasks(of: other).map(\.id), [task.id])

        // What changed since stays.
        store.board.tasks[0].notes = "Size 32"
        store.helping.undo(in: store)
        var expected = task
        expected.notes = "Size 32"
        XCTAssertEqual(store.board.tasks, [expected])
        XCTAssertNil(store.helping.done)
    }

    func testUndoLeavesWhatSomebodyChangedSince() {
        let store = home()
        let task = NestTask(title: "Shoes", owner: store.partner, help: .ask)
        store.board.tasks = [task]
        store.helping.take(task: task.id, in: store)
        store.board.tasks[0].completed = now
        store.helping.undo(in: store)
        XCTAssertEqual(store.board.tasks[0].owner, store.me)
        XCTAssertNotNil(store.board.tasks[0].completed)
        XCTAssertNotNil(store.message)
    }

    func testTakingAStepLeavesTheTaskWithItsOwner() {
        let store = home()
        let other = store.partner
        let task = NestTask(title: "Party", owner: other, steps: [WorkStep(title: "Cake", owner: other), WorkStep(title: "Guests", owner: other)])
        store.board.tasks = [task]
        store.helping.take(step: task.steps[0].id, of: task.id, in: store)
        XCTAssertEqual(store.board.tasks[0].owner, other)
        XCTAssertNil(store.board.tasks[0].helping)
        XCTAssertEqual(store.board.tasks[0].steps.map(\.owner), [store.me, other])
        XCTAssertEqual(store.board.helpedTasks(of: other).count, 1)
        store.helping.undo(in: store)
        XCTAssertEqual(store.board.tasks, [task])
    }

    func testAPieceBecomesATaskAndUndoRemovesItOnlyUntouched() {
        let store = home()
        let duty = Duty(title: "Hobbies", owner: store.partner, pieces: ["Pack the bag"])
        store.board.duties = [duty]
        store.helping.take(piece: "Pack the bag", of: duty.id, in: store)
        XCTAssertEqual(store.board.tasks.map(\.duty), [duty.id])
        XCTAssertEqual(store.board.tasks.map(\.helping), [store.partner])
        store.helping.undo(in: store)
        XCTAssertTrue(store.board.tasks.isEmpty)

        store.helping.take(piece: "Pack the bag", of: duty.id, in: store)
        store.board.tasks[0].notes = "And the shoes"
        store.helping.undo(in: store)
        XCTAssertEqual(store.board.tasks.count, 1)
    }

    func testAHeavyRoutineIsTakenForThisTimeOnly() {
        let store = home()
        var routine = Routine(title: "Bathroom", room: "Bathroom", owner: store.partner)
        routine.heavy = now
        store.board.routines = [routine]
        XCTAssertEqual(store.board.heavyRoutines(for: store.me, now: now).map(\.id), [routine.id])
        XCTAssertTrue(store.board.heavyRoutines(for: store.partner, now: now).isEmpty)
        XCTAssertTrue(store.board.heavyRoutines(for: store.me, now: day(8)).isEmpty)

        store.helping.take(routine: routine.id, in: store)
        XCTAssertEqual(store.board.routines[0].owner, store.me)
        XCTAssertEqual(store.board.routines[0].helping, store.partner)
        XCTAssertEqual(store.board.heavyThings(of: store.partner, now: now), ["Bathroom"])
        XCTAssertTrue(store.board.heavyThings(of: store.me, now: now).isEmpty)
        store.helping.undo(in: store)
        XCTAssertEqual(store.board.routines, [routine])
    }

    func testNotNowIsForgottenInAWeek() throws {
        let name = "HelpingTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let id = UUID()
        Helping(defaults: defaults).postpone(id, now: now)
        XCTAssertEqual(Helping(defaults: defaults).postponed(at: day(6)), [id])
        XCTAssertTrue(Helping(defaults: defaults).postponed(at: day(8)).isEmpty)
    }

    func testTheWeekMarksOnlyOnesOwn() {
        let store = home()
        let (me, other) = (store.me, store.partner)
        let mine = Duty(title: "Mine", owner: me)
        let theirs = Duty(title: "Theirs", owner: other)
        let routine = Routine(title: "Bathroom", room: "Bathroom", owner: me)
        store.board.duties = [mine, theirs]
        store.board.routines = [routine]
        store.tellWeek(heavy: [mine.id, theirs.id], routines: [routine.id], words: "Long days", now: now)
        XCTAssertEqual(store.board.duties.map(\.heavy), [true, false])
        XCTAssertEqual(store.board.routines[0].heavy, now)
        XCTAssertEqual(store.board.heavyThings(of: me, now: now), ["Mine", "Bathroom"])
        XCTAssertEqual(store.board.freshWeekNote(by: me, now: day(6))?.words, "Long days")
        XCTAssertNil(store.board.freshWeekNote(by: me, now: day(7)))

        // The same note is used the next time.
        store.tellWeek(heavy: [], routines: [], words: "", now: day(7))
        XCTAssertEqual(store.board.weekNotes.count, 1)
        XCTAssertEqual(store.board.duties.map(\.heavy), [false, false])
        XCTAssertNil(store.board.routines[0].heavy)
        XCTAssertEqual(store.board.freshWeekNote(by: me, now: day(7))?.words, "")
    }

    func testTheHomesDisplayIsNobody() {
        let store = home()
        let task = NestTask(title: "Shoes", owner: store.partner, help: .ask)
        store.board.tasks = [task]
        XCTAssertEqual(store.helpful.count, 1)
        store.isDisplay = true
        XCTAssertTrue(store.helpful.isEmpty)
        store.helping.take(task: task.id, in: store)
        XCTAssertEqual(store.board.tasks, [task])
    }
}
