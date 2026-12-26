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
