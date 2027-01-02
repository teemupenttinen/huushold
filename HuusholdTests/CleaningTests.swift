import UserNotifications
import XCTest

@testable import Huushold

@MainActor
final class CleaningTests: XCTestCase {
    private let calendar = Calendar.current
    private func store(_ routines: [Routine] = []) -> NestStore {
        let store = NestStore(ephemeral: true)
        store.board.routines = routines
        return store
    }
    private func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: .now)! }
    /// Wednesday 23 December 2026 in local time, or a day near it.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 23) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func mine(_ store: NestStore, _ change: (inout Routine) -> Void = { _ in }) -> Routine {
        var routine = Routine(title: "Clean the bathroom", room: "Bathroom", owner: store.me, interval: 7)
        routine.remind = 1200
        change(&routine)
        store.board.routines = [routine]
        return routine
    }

    // MARK: Rhythm

    func testRhythmInWords() {
        var routine = Routine(title: "Dust", room: "Home", owner: "Anna", interval: 14)
        XCTAssertEqual(routine.rhythmText, String(localized: "Every \(14) days"))
        routine.interval = 1
        XCTAssertEqual(routine.rhythmText, String(localized: "Daily"))
        routine.days = [3, 0]
        XCTAssertEqual(routine.rhythmText, "\(Routine.dayShort(0)), \(Routine.dayShort(3))")
        routine.remind = 1200
        XCTAssertTrue(routine.rhythmText.contains(Routine.clock(1200)))
        XCTAssertTrue(routine.rhythmText.hasPrefix(routine.daysText))
        routine.days = Array(0...6)
        XCTAssertTrue(routine.isDaily)
        XCTAssertEqual(routine.daysText, String(localized: "Daily"))
    }

    func testTheNextDay() {
        var routine = Routine(title: "Dust", room: "Home", owner: "Anna", interval: 7)
        XCTAssertEqual(routine.dueDay(at: at(10)), at(0), "without a day to count from it's due")
        routine.lastDone = at(18, day: 20)
        XCTAssertEqual(routine.dueDay(at: at(10)), at(0, day: 27))
        routine.days = [0, 3]
        XCTAssertEqual(routine.dueDay(at: at(10)), at(0, day: 21), "Monday's was missed and waits")
        routine.lastDone = at(18, day: 21)
        XCTAssertEqual(routine.dueDay(at: at(10)), at(0, day: 24))
        routine.lastDone = at(18, day: 24)
        XCTAssertEqual(routine.dueDay(at: at(19, day: 24)), at(0, day: 28))
    }

    func testANewOneOnItsOwnDayIsForToday() {
        var routine = Routine(title: "Dust", room: "Home", owner: "Anna")
        routine.begin()
        XCTAssertFalse(routine.due)
        routine.days = [Routine.weekday(of: .now)]
        routine.begin()
        XCTAssertTrue(routine.due)
        routine.days = [(Routine.weekday(of: .now) + 1) % 7]
        routine.begin()
        XCTAssertFalse(routine.due)
    }

    // MARK: Reminders

    func testOnlyMyOwnAreReminded() {
        let store = store()
        let routine = mine(store)
        XCTAssertFalse(RoutineNotices.plan(store, now: .now).isEmpty)
        store.board.routines[id: routine.id]?.owner = store.partner
        XCTAssertTrue(RoutineNotices.plan(store, now: .now).isEmpty)
        store.board.routines[id: routine.id]?.owner = store.me
        store.board.routines[id: routine.id]?.pause(true)
        XCTAssertTrue(RoutineNotices.plan(store, now: .now).isEmpty)
        _ = mine(store) { $0.remind = nil }
        XCTAssertTrue(RoutineNotices.plan(store, now: .now).isEmpty)
    }

    func testAMissedOneComesAgainTheNextDay() {
        var routine = Routine(title: "Dust", room: "Home", owner: "Anna", interval: 7)
        routine.remind = 1200
        routine.lastDone = at(12, day: 1)
        XCTAssertEqual(routine.reminders(at: at(10)), [at(20), at(20, day: 24)])
        XCTAssertEqual(routine.reminders(at: at(21)), [at(20, day: 24)], "today's time has passed")
        routine.lastDone = at(9)
        XCTAssertEqual(routine.reminders(at: at(10)), [at(20, day: 30), at(20, day: 31)], "none for what's done")
    }

    func testWeekdaysArePlannedForTwoWeeks() {
        var routine = Routine(title: "Dust", room: "Home", owner: "Anna")
        routine.days = [2]
        routine.remind = 1200
        routine.lastDone = at(12, day: 16)
        XCTAssertEqual(routine.reminders(at: at(10)), [at(20), at(20, day: 24), at(20, day: 30)])
        routine.alternating = true
        XCTAssertEqual(routine.reminders(at: at(10)), [at(20), at(20, day: 24)], "the turn after this is the other's")
    }

    func testDoneFromTheLockScreenCountsOnce() {
        let store = store()
        let routine = mine(store) { $0.alternating = true }
        RoutineNotices.act("routine.done", .routine, about: routine.id.uuidString, in: store)
        XCTAssertEqual(store.board.routines[0].owner, store.partner)
        XCTAssertTrue(store.board.routines[0].doneToday)
        RoutineNotices.act("routine.done", .routine, about: routine.id.uuidString, in: store)
        XCTAssertEqual(store.board.routines[0].owner, store.partner, "a second tap doesn't skip a turn")
        XCTAssertTrue(RoutineNotices.isOver(.routine, about: routine.id.uuidString, at: .now, in: store))
    }

    func testAnAlertIsOverWhenItsDoneOrANewerOneHasCome() {
        let store = store()
        let routine = mine(store) { $0.remind = 0 }
        let about = routine.id.uuidString
        XCTAssertFalse(RoutineNotices.isOver(.routine, about: about, at: .now, in: store))
        XCTAssertTrue(RoutineNotices.isOver(.routine, about: about, at: ago(1), in: store))
        XCTAssertTrue(RoutineNotices.isOver(.routine, about: UUID().uuidString, at: .now, in: store))
        store.finishRoutine(routine)
        XCTAssertTrue(RoutineNotices.isOver(.routine, about: about, at: .now, in: store))
    }

    func testStillSomeLeftMovesItAWeekOn() {
        let store = store()
        let last = ago(30)
        let routine = mine(store) { ($0.interval, $0.refill, $0.lastDone) = (28, true, last) }
        XCTAssertEqual(RoutineNotices.plan(store, now: .now).first?.category, .refill)
        RoutineNotices.act("routine.left", .refill, about: routine.id.uuidString, in: store)
        let waiting = store.board.routines[0]
        XCTAssertEqual(waiting.dueDay(), calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: .now)))
        XCTAssertEqual(waiting.lastDone, last)
        XCTAssertFalse(waiting.due)
    }

    func testGroceriesGetItOnce() {
        let store = store()
        store.board.lists = [NestList(title: "Groceries", kind: .groceries, items: [ListItem(title: "Air freshener", checked: true)])]
        let routine = mine(store) { ($0.title, $0.refill) = ("Change the air freshener", true) }
        for _ in 0..<2 { RoutineNotices.act("routine.groceries", .refill, about: routine.id.uuidString, in: store) }
        XCTAssertEqual(store.board.lists[0].items.map(\.title), ["Air freshener"])
        XCTAssertFalse(store.board.lists[0].items[0].checked)
        XCTAssertTrue(RoutineNotices.plan(store, now: .now).isEmpty, "it waits to be bought")
        XCTAssertTrue(store.board.routines[0].due, "buying isn't changing it")

        store.board.lists = []
        store.board.addToGroceries("Filter")
        store.board.addToGroceries("Filter")
        XCTAssertEqual(store.board.lists.map(\.kind), [.groceries])
        XCTAssertEqual(store.board.lists[0].items.count, 1)
    }

    func testTheThingToBuy() {
        func thing(_ title: String) -> String { Routine(title: title, room: "", owner: "").thing }
        XCTAssertEqual(thing("Vaihda WC-raikastin"), "WC-raikastin")
        XCTAssertEqual(thing("Change the filter"), "Filter")
        XCTAssertEqual(thing("Dishwasher salt"), "Dishwasher salt")
    }

    // MARK: Ready-made

    func testReadyRoutinesFitInBothLanguages() {
        for (title, id) in [
            ("Siivoa kylpyhuone", "bathroom"), ("Clean the bathroom", "bathroom"), ("Käy jääkaappi läpi", "fridge"), ("Go through the fridge", "fridge"),
            ("Pese suihku", "shower"), ("Clean the shower", "shower"), ("Vaihda lakanat", "sheets"), ("Change the sheets", "sheets"),
        ] { XCTAssertEqual(ReadyRoutines.ready(for: title)?.id, id, title) }
        XCTAssertNil(ReadyRoutines.guide(for: "Call grandma"))
        for ready in ReadyRoutines.all where !ready.title.isEmpty {
            XCTAssertEqual(ReadyRoutines.ready(for: ready.title)?.id, ready.id, "its own name finds it")
            XCTAssertFalse(ready.guide.steps.isEmpty)
        }
    }

    func testWhatIsThereIsNotOffered() throws {
        let offered = ReadyRoutines.missing(from: [])
        let fridge = try XCTUnwrap(offered.first { $0.id == "fridge" })
        XCTAssertEqual(fridge.days, [3])
        let routine = fridge.routine(for: "Anna")
        XCTAssertEqual(routine.minutes, 10)
        XCTAssertNotNil(routine.guide)
        XCTAssertEqual(ReadyRoutines.missing(from: [routine]).count, offered.count - 1)
    }

    func testEditingInstructionsKeepsWhatTheOtherWrote() {
        let original = Guide(take: ["Cloth"], steps: [GuideStep(title: "Wipe")], own: "")
        var routine = Routine(title: "Dust", room: "Home", owner: "Anna")
        routine.guide = original
        routine.guide?.own = "On the top shelf"
        routine.guide?.kid = "Helps"
        var edited = original
        edited.take = ["Cloth", "Bucket"]
        routine.apply(edited, changedFrom: original)
        XCTAssertEqual(routine.guide?.take, ["Cloth", "Bucket"])
        XCTAssertEqual(routine.guide?.own, "On the top shelf")
        XCTAssertEqual(routine.guide?.kid, "Helps")
    }

    func testAcidNeverGoesOnStone() {
        XCTAssertEqual(Cleaner.acid.use(on: .stone).verdict, .no)
        XCTAssertEqual(Cleaner.dish.use(on: .tiles).verdict, .yes)
        for cleaner in Cleaner.allCases {
            for surface in Surface.allCases { XCTAssertFalse(cleaner.use(on: surface).why.isEmpty) }
        }
    }

    // MARK: The plan and others that read the rhythm

    func testThePlan() {
        func routine(_ title: String, _ days: [Int]?, _ interval: Int = 7) -> Routine {
            var routine = Routine(title: title, room: "", owner: "Anna", minutes: 10, interval: interval)
            (routine.days, routine.lastDone) = (days, .now)
            return routine
        }
        var paused = routine("Paused", [0])
        paused.pause(true)
        let plan = CleaningPlan([
            routine("Round", Array(0...6)), routine("Dishes", nil, 1), routine("Floors", [0, 5]), paused, routine("Late", nil, 28), routine("Soon", nil, 14),
        ])
        XCTAssertEqual(plan.daily.map(\.title), ["Round", "Dishes"])
        XCTAssertEqual(plan.on(0).map(\.title), ["Floors", "Paused"])
        XCTAssertEqual(plan.minutes, 20)
        XCTAssertEqual(plan.rest.map(\.title), ["Soon", "Late"])
    }

    func testWidgetsAndIdeasKnowTheWeekdays() {
        let store = store()
        let routine = mine(store) { $0.days = [Routine.weekday(of: self.ago(1))] }
        XCTAssertEqual(WidgetFeed.board(store).todo.first { $0.id == routine.id }?.due, routine.dueDay())
        var moved = routine
        moved.days = [Routine.weekday(of: .now)]
        XCTAssertNotEqual(IdeaChange.stamp(routine), IdeaChange.stamp(moved))
    }
}
