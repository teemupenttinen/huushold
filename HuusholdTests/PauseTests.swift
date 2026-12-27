import XCTest

@testable import Huushold

@MainActor
final class PauseTests: XCTestCase {
    private func ago(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: .now)! }

    func testANewRoutineStartsFresh() {
        let new = Routine(title: "Windows", room: "Hall", owner: "Anna", started: .now)
        XCTAssertEqual(new.freshness, 1)
        XCTAssertFalse(new.due)
        XCTAssertTrue(Routine(title: "Windows", room: "Hall", owner: "Anna", started: ago(7)).due)
        XCTAssertTrue(Routine(title: "Windows", room: "Hall", owner: "Anna").due, "one without a day to count from")
    }

    func testRoomCountsOnlyRemainingWorkAcrossOwners() {
        var sink = Routine(title: "Sink", room: "Bathroom", owner: "Mikko", minutes: 5, lastDone: ago(10))
        var shower = Routine(title: "Shower", room: "Bathroom", owner: "Anna", minutes: 15)
        let floor = Routine(title: "Floor", room: "Bathroom", owner: "Anna", minutes: 20, paused: true)
        let towels = Routine(title: "Towels", room: "Bathroom", owner: "Mikko", lastDone: ago(1))
        XCTAssertEqual(RoutineStatus([sink, shower, floor, towels]), .due(count: 2, minutes: 20))
        sink.lastDone = .now
        XCTAssertEqual(RoutineStatus([sink, shower, floor, towels]), .due(count: 1, minutes: 15))
        shower.lastDone = .now
        XCTAssertEqual(RoutineStatus([sink, shower, floor, towels]), .doneToday)
    }

    func testRoomDistinguishesPausedAndUnscheduledFromDoneToday() {
        let paused = Routine(title: "Vacuum", room: "Hall", owner: "Mikko", lastDone: .now, paused: true)
        let new = Routine(title: "Windows", room: "Hall", owner: "Anna", started: .now)
        XCTAssertEqual(RoutineStatus([paused]), .paused)
        XCTAssertEqual(RoutineStatus([paused, new]), .nothingDue)
        XCTAssertEqual(RoutineStatus([]), .nothingDue)
    }

    func testWeeklyRotationCanBeSkippedWithoutChangingRoutines() {
        let store = NestStore(ephemeral: true)
        let shower = Routine(title: "Shower", room: "Bathroom", owner: store.me)
        let original = [
            Routine(title: "Sink", room: "Bathroom", owner: store.partner),
            Routine(title: "Floor", room: "Hall", owner: store.me, paused: true),
            Routine(title: "Windows", room: "Hall", owner: store.me, alternating: true),
            shower,
        ]
        store.board.routines = original
        var rotation = WeeklyView.Rotation.offered
        XCTAssertEqual(rotation.routine(in: store), shower)
        rotation = .skipped
        XCTAssertNil(rotation.routine(in: store))
        rotation.accept(shower, in: store)
        XCTAssertEqual(store.board.routines, original)
    }

    func testWeeklyRotationKeepsTheConfirmationAndUndoesOnlyThatRoutine() throws {
        let store = NestStore(ephemeral: true)
        let shower = Routine(title: "Shower", room: "Bathroom", owner: store.me)
        var sink = Routine(title: "Sink", room: "Bathroom", owner: store.me)
        store.board.routines = [shower, sink]
        var rotation = WeeklyView.Rotation.offered
        rotation.accept(shower, in: store)
        let shown = try XCTUnwrap(rotation.routine(in: store))
        XCTAssertTrue(shown.alternating)
        XCTAssertEqual(shown.id, shower.id)
        XCTAssertEqual(shown.owner, store.me)

        sink.minutes = 5
        store.board.routines[id: sink.id] = sink
        rotation.undo(in: store)
        XCTAssertEqual(store.board.routines, [shower, sink])
        XCTAssertEqual(rotation.routine(in: store), shower)
    }

    func testWeeklyRotationDoesNotOverwriteAnEditOrUndoAfterTheFirstTurn() throws {
        let store = NestStore(ephemeral: true)
        let shower = Routine(title: "Shower", room: "Bathroom", owner: store.me)
        var edited = shower
        edited.minutes = 20
        store.board.routines = [edited]
        var rotation = WeeklyView.Rotation.offered
        rotation.accept(shower, in: store)
        XCTAssertEqual(store.board.routines, [edited])

        rotation.accept(edited, in: store)
        store.finishRoutine(try XCTUnwrap(rotation.routine(in: store)))
        XCTAssertNil(rotation.routine(in: store))
        rotation.undo(in: store)
        XCTAssertEqual(store.board.routines.first?.owner, store.partner)
        XCTAssertEqual(store.board.routines.first?.alternating, true)
        XCTAssertNotNil(store.board.routines.first?.lastDone)
    }

    func testDaysOnAPauseDontCount() {
        var routine = Routine(title: "Vacuum", room: "Hall", owner: "Anna", interval: 7, lastDone: ago(15))
        routine.pause(true, at: ago(12))
        XCTAssertFalse(routine.due)
        routine.pause(false)
        XCTAssertEqual(routine.elapsed, 3)
        XCTAssertEqual(routine.lastDone.map { Calendar.current.isDate($0, inSameDayAs: ago(15)) }, true, "it wasn't done since")
        // Again, and done meanwhile.
        routine.pause(true, at: ago(5))
        routine.lastDone = ago(2)
        routine.pause(false)
        XCTAssertEqual(routine.elapsed, 0)

        var older = Routine(title: "Old", room: "Hall", owner: "Anna", lastDone: ago(20), paused: true)
        older.pause(false)
        XCTAssertEqual(older.elapsed, 20, "paused before the day was kept")
    }

    func testPausingAllAndResumingLeavesThosePausedAlone() {
        let store = NestStore(ephemeral: true)
        var garden = Routine(title: "Mow", room: "Garden", owner: "Anna", lastDone: ago(90))
        garden.pause(true, at: ago(60))
        let vacuum = Routine(title: "Vacuum", room: "Hall", owner: "Mikko", lastDone: ago(3))
        store.board.routines = [garden, vacuum]
        store.pauseRoutines(true, at: ago(2))
        XCTAssertEqual(store.board.routines.map(\.paused), [true, true])
        XCTAssertNil(store.board.routines.freshness, "so no dust either")
        XCTAssertFalse(store.board.routines.contains(where: \.due))
        store.pauseRoutines(false)
        XCTAssertEqual(store.board.routines.map(\.paused), [true, false])
        XCTAssertEqual(store.board.routines[1].elapsed, 1)
        XCTAssertEqual(store.board.routines[0], garden)
    }

    func testRoutinesSavedBeforeStillLoad() throws {
        let json = #"{"id":"\#(UUID())","title":"Old","room":"Hall","owner":"Anna","minutes":10,"interval":7,"alternating":false,"paused":false}"#
        XCTAssertTrue(try JSONDecoder().decode(Routine.self, from: Data(json.utf8)).due)
    }
}
