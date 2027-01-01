import XCTest

@testable import Huushold

/// The phone on the wall: what it shows, and who gets the credit for a tick on it.
@MainActor
final class DisplayTests: XCTestCase {
    /// Wednesday 23 December 2026 in local time.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 23) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func home(_ routine: Routine) -> NestStore {
        let store = NestStore(ephemeral: true)
        store.board.routines = [routine]
        return store
    }
    private func vacuum(owner: String = "Anna", alternating: Bool = true, helping: String? = nil) -> Routine {
        Routine(title: "Vacuum", room: "Hall", owner: owner, alternating: alternating, helping: helping)
    }

    func testThePartsOfADay() {
        XCTAssertEqual(DisplayBoard.part(at: at(9), dim: true), .day)
        XCTAssertEqual(DisplayBoard.part(at: at(18), dim: true), .evening)
        XCTAssertEqual(DisplayBoard.part(at: at(22), dim: true), .night)
        XCTAssertEqual(DisplayBoard.part(at: at(5, 59), dim: true), .night)
        XCTAssertEqual(DisplayBoard.part(at: at(23), dim: false), .evening)
        XCTAssertEqual(DisplayBoard.part(at: at(2), dim: false), .day)
        // The evening looks at tomorrow, and after midnight that's today.
        XCTAssertEqual(DisplayBoard.day(at: at(9)).start, at(0))
        XCTAssertEqual(DisplayBoard.day(at: at(23)).start, at(0, day: 24))
        XCTAssertEqual(DisplayBoard.day(at: at(1, day: 24)).start, at(0, day: 24))
        XCTAssertEqual(DisplayBoard.day(at: at(23)).end, at(0, day: 25))
    }

    func testWhatIsOpenLeavesOutWhatIsHiddenOrPrivate() {
        let health = Duty(title: "Health", icon: "heart", owner: "Anna")
        var board = Board()
        board.duties = [health]
        board.tasks = [
            NestTask(title: "Fix the bike", owner: "Mikko", doing: true),
            NestTask(title: "Doctor", owner: "Anna", duty: health.id, doing: true),
            NestTask(title: "Secret gift", owner: "Anna", personal: true, doing: true),
            NestTask(title: "Call back", owner: "Anna", waiting: at(20, day: 20)),
            NestTask(title: "Done already", owner: "Anna", completed: at(8), waiting: at(8)),
        ]
        board.letters = [
            Letter(to: "Daycare", about: "Spring", by: "Anna", text: "What it says", sent: at(8, day: 22), waiting: true),
            Letter(to: "Doctor", about: "A time", duty: health.id, by: "Anna", sent: at(8, day: 22), waiting: true),
            Letter(to: "Draft", by: "Anna", waiting: true),
        ]
        let display = HomeSetup.Display.starting(in: board)
        XCTAssertEqual(display.hidden, [health.id])
        XCTAssertEqual(DisplayBoard.doing(board, hidden: display.hidden).map(\.title), ["Fix the bike"])
        let waiting = DisplayBoard.waiting(board, hidden: display.hidden, now: at(12))
        XCTAssertEqual(waiting.map(\.title), ["Call back", "Daycare: Spring"])
        XCTAssertEqual(waiting.map(\.days), [3, 1])
    }

    func testOneSmallThingIsTheQuickestOfWhatIsDue() {
        var board = Board()
        board.routines = [
            Routine(title: "Floors", room: "Hall", owner: "Anna", minutes: 30),
            Routine(title: "Table", room: "Kitchen", owner: "Anna", minutes: 5),
            Routine(title: "Sink", room: "Kitchen", owner: "Anna", minutes: 5),
            Routine(title: "Paused", room: "Hall", owner: "Anna", minutes: 1, paused: true),
        ]
        XCTAssertEqual(DisplayBoard.cleaning(board, at: .now)?.title, "Table")
        board.routines = []
        XCTAssertNil(DisplayBoard.cleaning(board, at: .now))
    }

    func testAWindowIsLitForEachDayOfThisWeek() {
        var board = Board()
        board.tasks = [
            NestTask(title: "Monday", owner: "Anna", completed: at(20, day: 21)),
            NestTask(title: "Last Sunday", owner: "Anna", completed: at(20, day: 20)),
            NestTask(title: "Open", owner: "Anna"),
        ]
        board.routines = [Routine(title: "Today", room: "Hall", owner: "Anna", lastDone: at(8))]
        XCTAssertEqual(DisplayBoard.lit(board, now: at(12)), [0, 2])
    }

    func testOnlyWhatToBringIsReadFromNotes() {
        XCTAssertEqual(DisplayBoard.bring(in: "Door code 1234\nMukaan: kirjaston kirjat\nMuuta"), "kirjaston kirjat")
        XCTAssertEqual(DisplayBoard.bring(in: "bring:  indoor shoes: two pairs "), "indoor shoes: two pairs")
        XCTAssertNil(DisplayBoard.bring(in: "Door code: 1234"))
        XCTAssertNil(DisplayBoard.bring(in: "Bring:"))
    }

    func testTheOneWhoDidItGetsTheCreditAndTheOtherTheNextTurn() throws {
        let store = home(vacuum(owner: "Anna"))
        let id = store.board.routines[0].id
        let tick = try XCTUnwrap(store.finishOnDisplay(id, by: "Anna"))
        XCTAssertEqual(store.board.routines[0].owner, "Mikko")
        XCTAssertTrue(store.board.routines[0].doneToday)
        XCTAssertEqual(store.board.history.first?.author, "Anna")
        XCTAssertNil(store.actor)
        XCTAssertNil(store.finishOnDisplay(id, by: "Mikko"), "done already")
        store.undoOnDisplay(tick)
        XCTAssertEqual(store.board.routines[0].owner, "Anna")
        XCTAssertNil(store.board.routines[0].lastDone)
        // This phone's own member isn't assumed.
        store.finishOnDisplay(id, by: "Mikko")
        XCTAssertEqual(store.board.routines[0].owner, "Anna")
    }

    func testDoneTogetherKeepsTheTurnAndAHelpedTurnGoesBack() {
        let together = home(vacuum(owner: "Anna"))
        together.finishOnDisplay(together.board.routines[0].id, by: nil)
        XCTAssertEqual(together.board.routines[0].owner, "Anna")
        XCTAssertEqual(together.board.history.first?.author, "Anna & Mikko")
        let helped = home(vacuum(owner: "Mikko", helping: "Anna"))
        helped.finishOnDisplay(helped.board.routines[0].id, by: "Mikko")
        XCTAssertEqual(helped.board.routines[0].owner, "Anna")
        XCTAssertNil(helped.board.routines[0].helping)
    }

    func testUndoKeepsWhatChangedMeanwhile() throws {
        let store = home(vacuum(owner: "Anna"))
        let tick = try XCTUnwrap(store.finishOnDisplay(store.board.routines[0].id, by: "Anna"))
        store.board.routines[0].title = "Vacuum the hall"
        store.undoOnDisplay(tick)
        XCTAssertEqual(store.board.routines[0].title, "Vacuum the hall")
        XCTAssertNil(store.board.routines[0].lastDone)
        // Done again on another phone: an old Undo leaves that alone.
        let later = Date.now.addingTimeInterval(60)
        store.board.routines[0].lastDone = later
        store.undoOnDisplay(tick)
        XCTAssertEqual(store.board.routines[0].lastDone, later)
    }

    func testTheDisplayIsPartOfTheHomeOnceItHasJoined() {
        let store = home(vacuum())
        store.displayJoined()
        XCTAssertNil(store.board.setup, "an ordinary phone isn't the display")
        store.inviteDisplay()
        XCTAssertEqual(store.board.setup?.display?.stage, .invited)
        store.changeDisplay { $0.waiting = false }
        store.inviteDisplay()
        XCTAssertEqual(store.board.setup?.display?.waiting, false, "a second invitation keeps the choices")
        store.isDisplay = true
        store.displayJoined()
        XCTAssertEqual(store.board.setup?.display?.stage, .on)
        XCTAssertEqual(store.board.setup?.display?.waiting, false)
        store.becomeOwnPhone()
        XCTAssertFalse(store.isDisplay)
        XCTAssertNotNil(store.board.setup)
        XCTAssertNil(store.board.setup?.display)
    }

    func testNothingIsSpokenIntoTheDisplay() {
        let store = home(vacuum())
        store.isDisplay = true
        XCTAssertThrowsError(try SpokenActions.ready(store))
    }

    func testChoicesMadeOnBothPhonesSurvive() throws {
        var board = Board()
        board.setup = HomeSetup(display: HomeSetup.Display(stage: .on))
        let time = Date(timeIntervalSinceReferenceDate: 1_000)
        let rows = try BoardCodec.encode(board, previous: [], now: time).map { RowSync.saved($0, cloud: Data([1]), local: $0)! }
        var mine = board
        mine.setup?.display?.waiting = false
        var theirs = board
        theirs.setup?.display?.dim = false
        func setup(_ rows: [SyncRow]) throws -> SyncRow {
            try XCTUnwrap(rows.first { if case .setup? = History.decode($0.payload) { true } else { false } })
        }
        let local = try setup(BoardCodec.encode(mine, previous: rows, now: time.addingTimeInterval(1)))
        let server = try setup(BoardCodec.encode(theirs, previous: [], now: time.addingTimeInterval(2)))
        let (row, clash) = RowSync.receive(server, cloud: Data([2]), local: local)
        XCTAssertNil(clash)
        guard case .setup(let merged)? = History.decode(row.payload) else { return XCTFail() }
        XCTAssertEqual(merged.display?.waiting, false)
        XCTAssertEqual(merged.display?.dim, false)
    }

    func testStaleAfterSeveralMissedSyncs() {
        XCTAssertTrue(DisplayBoard.isStale(nil, at: at(12)))
        XCTAssertFalse(DisplayBoard.isStale(at(11, 50), at: at(12)))
        XCTAssertTrue(DisplayBoard.isStale(at(11, 40), at: at(12)))
    }
}
