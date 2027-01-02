import XCTest

@testable import Huushold

@MainActor
final class DumpTests: XCTestCase {
    /// A Wednesday at noon.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12))!
    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
    private func groceries(_ store: NestStore) throws -> NestList { try XCTUnwrap(store.board.lists.first { $0.kind == .groceries }) }

    // MARK: Listening

    func testEarlierWordsStayWhenTheRecogniserStartsOver() {
        var heard = Heard()
        for value in ["We need", "We need milk", "We need milk and eggs"] { heard.hear(value) }
        XCTAssertEqual(heard.text, "We need milk and eggs", "the same words growing")
        heard.hear("Call")
        heard.hear("Call the plumber")
        XCTAssertEqual(heard.text, "We need milk and eggs Call the plumber")
        heard.settle()
        heard.settle()
        heard.hear("And book")
        XCTAssertEqual(heard.text, "We need milk and eggs Call the plumber And book")
    }

    func testAPauseSeparatesShortStretches() {
        var heard = Heard()
        heard.hear("Milk.", paused: true)
        heard.hear("Eggs")
        XCTAssertEqual(heard.text, "Milk. Eggs")
        // After a pause the recogniser may also go on with the same text.
        heard.hear("Eggs.", paused: true)
        heard.hear("Eggs and bread")
        XCTAssertEqual(heard.text, "Milk. Eggs and bread")
    }

    func testRewordingIsNotHeardTwice() {
        var heard = Heard()
        heard.hear("By milk and bread")
        heard.hear("Buy milk and bread")
        heard.hear("")
        XCTAssertEqual(heard.text, "Buy milk and bread")
    }

    func testOnlySlidingUpLocks() {
        XCTAssertTrue(HeldRecording.locks(CGSize(width: 10, height: -80)))
        XCTAssertFalse(HeldRecording.locks(CGSize(width: 0, height: -40)))
        XCTAssertFalse(HeldRecording.locks(CGSize(width: -120, height: -80)))
        XCTAssertFalse(HeldRecording.locks(CGSize(width: 0, height: 90)))
    }

    // MARK: Sorting on this iPhone

    func testFinnishThoughtsAreSortedOnTheIPhone() throws {
        let store = NestStore(ephemeral: true)
        let list = try groceries(store)
        let said = """
            Maito ja astianpesuaine ovat loppu. Päiväkodilta pitäisi kysyä, voisiko torstai olla lyhyempi päivä. \
            Vessan raikastin joku neljän viikon välein. Imurointi torstaisin klo 20. Ja sitten se juttu mummin kanssa. Vie roskat perjantaina.
            """
        let found = DumpFinder.items(in: said, store: store, now: now)
        XCTAssertEqual(found.map(\.kind), [.note(list.id), .letter, .routine, .routine, .unclear, .task])
        guard found.count == 6 else { return }
        XCTAssertEqual(found[0].things, ["Maito", "Astianpesuaine"])
        XCTAssertEqual(found[1].to, "Päiväkoti")
        XCTAssertEqual(found[1].title, "Voisiko torstai olla lyhyempi päivä?")
        XCTAssertEqual(found[2].title, "Vessan raikastin")
        XCTAssertEqual(found[2].interval, 28)
        XCTAssertEqual(found[3].title, "Imurointi")
        XCTAssertEqual(found[3].days, [3])
        XCTAssertEqual(found[3].remind, 20 * 60)
        XCTAssertEqual(found[4].title, "Se juttu mummin kanssa")
        XCTAssertEqual(found[5].title, "Vie roskat")
        XCTAssertEqual(found[5].draft.due, at(2026, 12, 18, 9))
    }

    func testEnglishThoughtsAreSortedOnTheIPhone() {
        let store = NestStore(ephemeral: true)
        let letter = DumpFinder.letter("Someone should ask daycare if Thursday could be a shorter day", me: "Anna", partner: "Mikko")
        XCTAssertEqual(letter?.to, "Daycare")
        XCTAssertNil(DumpFinder.letter("Ask Mikko about the car", me: "Anna", partner: "Mikko"), "that's a task, not a message")
        let routine = DumpFinder.routine("The freshener in the toilet, every four weeks or so", me: "Anna", rooms: [])
        XCTAssertEqual(routine?.title, "The freshener in the toilet")
        XCTAssertEqual(routine?.interval, 28)
        XCTAssertNil(DumpFinder.routine("Buy a raincoat", me: "Anna", rooms: []))
        XCTAssertEqual(DumpFinder.items(in: "And that thing with granny", store: store, now: now).map(\.kind), [.unclear])
        let birthday = DumpFinder.items(in: "Ellan syntymäpäivä on 6.1.", store: store, now: now)
        XCTAssertEqual(birthday.map(\.kind), [.date])
        XCTAssertEqual(birthday.first?.title, "Ellan syntymäpäivä")
        XCTAssertEqual(birthday.first?.start, at(2027, 1, 6))
    }

    // MARK: The AI's answer

    private func piece(_ values: [String: Any]) -> [String: Any] {
        var piece: [String: Any] = ["every_days": 0, "weekdays": [Int](), "items": [String]()]
        for key in ["kind", "title", "note", "owner", "start", "end", "location", "to", "remind", "room", "notes"] { piece[key] = "" }
        return piece.merging(values) { $1 }
    }
    private func answer(_ pieces: [[String: Any]]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: ["pieces": pieces]), as: UTF8.self)
    }

    func testTheAnswerIsReadAndChecked() throws {
        let store = NestStore(ephemeral: true)
        let list = try groceries(store)
        let found = try DumpSorter.decode(
            answer([
                piece(["kind": "task", "title": "Buy a raincoat", "owner": "mikko", "start": "2026-12-20"]),
                piece(["kind": "event", "title": "Dentist", "start": "2026-12-22 10:30"]),
                piece(["kind": "event", "title": "Sometime", "start": ""]),
                piece(["kind": "item", "note": "n1", "items": ["Milk", "dish soap"]]),
                piece(["kind": "message", "title": "Could Thursday be shorter?", "to": "Daycare"]),
                piece(["kind": "message", "title": "Ask about the car", "to": "Mikko"]),
                piece(["kind": "routine", "title": "Vacuum", "weekdays": [3, 9, 3], "remind": "20:00", "room": "Living room"]),
                piece(["kind": "routine", "title": "Sometimes", "every_days": 0]),
                piece(["kind": "date", "title": "Ella’s birthday", "start": "2027-01-06"]),
                piece(["kind": "unclear", "title": "That thing"]),
                piece(["kind": "task", "title": " "]),
                piece(["kind": "task", "title": "Late", "start": "2026-12-01"]),
            ]), store: store, now: now)
        XCTAssertEqual(
            found.map(\.kind), [.task, .event, .task, .note(list.id), .letter, .task, .routine, .task, .date, .unclear, .task])
        guard found.count == 11 else { return }
        XCTAssertEqual(found[0].owner, "Mikko")
        XCTAssertEqual(found[1].start, at(2026, 12, 22, 10, 30))
        XCTAssertTrue(found[1].timed)
        XCTAssertEqual(found[3].things, ["Milk", "Dish soap"])
        XCTAssertEqual(found[6].days, [3])
        XCTAssertEqual(found[6].remind, 1200)
        XCTAssertNil(found[10].start, "a day already gone isn't a due date")
    }

    func testAnEmptyAnswerIsAFailure() throws {
        let store = NestStore(ephemeral: true)
        XCTAssertThrowsError(try DumpSorter.decode(answer([]), store: store, now: now))
        XCTAssertThrowsError(try DumpSorter.decode("Sorry", store: store, now: now))
    }

    // MARK: Saving

    func testEverythingIsSavedAndTakenBackTogether() throws {
        let store = NestStore(ephemeral: true)
        let list = try groceries(store)
        let before = store.board
        var removed: [String] = []
        store.removeEvent = { removed.append($0); return true }
        let said = SharedItem(text: "All of it", spoken: true, dump: true)
        let items = [
            DumpItem(title: "Buy a raincoat", owner: "Mikko", start: at(2027, 1, 8)),
            DumpItem(kind: .event, title: "Dentist", owner: "Anna", start: at(2027, 1, 9, 10), timed: true),
            DumpItem(kind: .note(list.id), title: "Rye bread, dish soap", owner: "Anna"),
            DumpItem(kind: .letter, title: "Could Thursday be shorter?", owner: "Anna", to: "Daycare"),
            DumpItem(kind: .routine, title: "Change the freshener", owner: "Mikko", interval: 28, room: "Bathroom"),
            DumpItem(kind: .date, title: "Ella’s birthday", owner: "Anna", start: at(2027, 1, 6)),
            DumpItem(kind: .memory, title: "Ella’s shoe size is 27", owner: "Anna"),
            DumpItem(kind: .unclear, title: "That thing", owner: "Anna"),
        ]
        let result = store.save(items, from: said) { _ in ("event-1", "Family") }
        XCTAssertTrue(result.left.isEmpty)
        XCTAssertEqual(store.board.tasks.suffix(2).map(\.title), ["Buy a raincoat", "That thing"])
        XCTAssertEqual(store.board.tasks.first { $0.title == "Buy a raincoat" }?.due, at(2027, 1, 8, 9))
        let titles = try groceries(store).items.map(\.title)
        XCTAssertTrue(titles.contains("Rye bread") && titles.contains("Dish soap"))
        XCTAssertEqual(store.board.letters.first?.to, "Daycare")
        XCTAssertEqual(store.board.letters.first?.ideas.map(\.text), ["Could Thursday be shorter?"])
        XCTAssertEqual(store.board.routines.last?.interval, 28)
        XCTAssertEqual(store.board.routines.last?.owner, "Mikko")
        XCTAssertEqual(store.board.dates.last?.kind, .birthday)
        XCTAssertEqual(store.board.memories.last?.text, "Ella’s shoe size is 27")
        XCTAssertEqual(store.savedDump?.count, 8)

        store.undoSavedDump()
        // Only the history remembers it.
        var after = store.board
        after.history = before.history
        XCTAssertEqual(after, before)
        XCTAssertEqual(removed, ["event-1"])
        XCTAssertNil(store.savedDump)
        XCTAssertEqual(store.shared.map(\.id), [said.id], "what was said waits on Home again")
        XCTAssertEqual(store.sorted[said.id], items)
        store.finishShared(said)
    }

    func testAnEventTheCalendarRefusesIsLeft() {
        let store = NestStore(ephemeral: true)
        let items = [
            DumpItem(title: "Buy flowers", owner: "Mikko"),
            DumpItem(kind: .event, title: "Concert", owner: "Anna", start: at(2027, 1, 15, 17), timed: true),
        ]
        let result = store.save(items, from: SharedItem(text: "x")) { _ in throw CocoaError(.fileNoSuchFile) }
        XCTAssertEqual(result.left.map(\.title), ["Concert"])
        XCTAssertNotNil(result.problem)
        XCTAssertEqual(store.board.tasks.last?.title, "Buy flowers")
        XCTAssertEqual(store.savedDump?.count, 1)
    }

    func testWhatWasSaidWaitsOnHomeAndGrows() throws {
        let store = NestStore(ephemeral: true)
        let inbox = try XCTUnwrap(store.inbox)
        defer { try? FileManager.default.removeItem(at: inbox.folder) }
        var said = SharedItem(text: "Milk", spoken: true, dump: true)
        store.keep(said)
        said.text = "Milk and the plumber"
        store.keep(said)
        XCTAssertEqual(inbox.items().map(\.text), ["Milk and the plumber"])
        store.checkShared()
        XCTAssertNil(store.full, "it doesn't open by itself")
        store.openWaiting(said)
        XCTAssertEqual(store.full, .dump)
        XCTAssertEqual(store.emptied?.id, said.id)
        store.finishShared(said)
        XCTAssertTrue(inbox.items().isEmpty)
    }
}
