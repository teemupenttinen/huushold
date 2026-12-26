import XCTest

@testable import Huushold

@MainActor
final class LookingAheadTests: XCTestCase {
    /// Wednesday 23 December 2026 in local time.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
    private func day(_ days: Int) -> String { Day.text(Day.calendar.date(byAdding: .day, value: days, to: now)!) }
    private func later(_ days: Int) -> Date { Day.calendar.date(byAdding: .day, value: days, to: now)! }

    /// The sample household without its own dates and tasks.
    private func store(_ dates: [KeyDate] = []) -> NestStore {
        let store = NestStore(ephemeral: true)
        store.board.dates = dates
        store.board.tasks = []
        store.board.memories = []
        return store
    }
    private func item(_ title: String, _ kind: KeyDate.Kind, in days: Int, personal: Bool = false) -> KeyDate {
        KeyDate(title: title, kind: kind, day: day(days), years: kind.years, lead: kind.lead, personal: personal, added: now)
    }
    private func titles(_ store: NestStore) -> [String] { store.ahead.suggestions.map(\.title) }

    func testDatesComeRound() {
        var item = KeyDate(title: "Ella’s birthday", day: "2019-01-14", added: now)
        XCTAssertEqual(item.next(from: now).map(Day.text), "2027-01-14")
        XCTAssertEqual(item.turns(on: item.next(from: now)!), 8)
        item.day = day(0)
        XCTAssertEqual(item.next(from: now).map(Day.text), day(0))
        XCTAssertNil(item.turns(on: now))
        item.day = "2024-02-29"
        XCTAssertEqual(item.next(from: now).map(Day.text), "2027-02-28")
        item = KeyDate(title: "Passport", kind: .passport, day: "2023-05-01", years: 5)
        XCTAssertEqual(item.next(from: now).map(Day.text), "2028-05-01")
        item.years = 0
        XCTAssertNil(item.next(from: now))
        XCTAssertNil(Day.date("2027-02-30"))
    }

    func testMemoriesAndCalendarAreReadAndTheSameDayIsListedOnce() {
        let store = store([item("Ella’s birthday", .birthday, in: 22)])
        store.board.memories = [
            Memory(text: "Ella was born 14.1.2019. She likes horses."), Memory(text: "Home insurance renews 20 January 2027"),
            Memory(text: "Mikko's passport expired 3 March 2020"), Memory(text: "The spare key is with Liisa"),
        ]
        let events = [
            DayEvent(id: "a", title: "Ella birthday party", start: later(22), end: later(22)),
            DayEvent(id: "b", title: "Katsastus", start: later(25), end: later(25)),
            DayEvent(id: "c", title: "Passion fruit tasting", start: later(26), end: later(26)),
        ]
        let all = Horizon.all(store, events: events, now: now)
        XCTAssertEqual(all.map(\.title), ["Ella’s birthday", "Katsastus", "Home insurance"])
        XCTAssertEqual(all.map(\.kind), [.birthday, .inspection, .insurance])
        store.board.dates = []
        XCTAssertEqual(Horizon.all(store, events: [], now: now).map(\.title), ["Ella’s birthday", "Home insurance"])
    }

    func testAtMostTwoADay() async {
        let store = store([
            item("Ella’s birthday", .birthday, in: 20), item("Car inspection", .inspection, in: 25), item("Home insurance", .insurance, in: 28),
            item("Boat insurance", .insurance, in: 60),
        ])
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), ["Ella’s birthday", "Car inspection"])
        store.ahead.take(store.ahead.suggestions[0], owner: "Mikko", in: store)
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), ["Car inspection"], "A third waits for tomorrow")
        await store.ahead.update(store, events: [], now: later(1))
        XCTAssertEqual(titles(store), ["Car inspection", "Home insurance"])
    }

    func testOneTapMakesOneTaskOnBothPhones() async throws {
        let dates = [item("Ella’s birthday", .birthday, in: 20)]
        let (one, two) = (store(dates), store(dates))
        await one.ahead.update(one, events: [], now: now)
        await two.ahead.update(two, events: [], now: now)
        let suggestion = try XCTUnwrap(one.ahead.suggestions.first)
        XCTAssertEqual(suggestion.message, "Ella’s birthday is in 3 weeks. Nobody has the gift yet.")
        one.ahead.take(suggestion, owner: "Mikko", in: one)
        two.ahead.take(try XCTUnwrap(two.ahead.suggestions.first), owner: "Anna", in: two)
        let task = try XCTUnwrap(one.board.tasks.first)
        XCTAssertEqual(task.id, two.board.tasks.first?.id)
        XCTAssertEqual([task.title, task.owner, task.area], ["Get a gift for Ella", "Mikko", "Gifts"])
        XCTAssertEqual(task.due.map(Day.text), day(16))
        XCTAssertTrue(one.ahead.suggestions.isEmpty)
        // The partner's phone sees the task and stops asking.
        let other = store(dates)
        other.board.tasks = one.board.tasks
        await other.ahead.update(other, events: [], now: now)
        XCTAssertTrue(other.ahead.suggestions.isEmpty)
    }

    func testAnExistingTaskCountsAsTaken() async {
        let store = store([item("Ella’s birthday", .birthday, in: 20), item("Mikko’s passport", .passport, in: 80), item("Ella’s passport", .passport, in: 85)])
        store.board.tasks = [NestTask(title: "Buy Ellan lahja", owner: "Anna"), NestTask(title: "Renew Ella’s passport", owner: "Anna", completed: now)]
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), ["Mikko’s passport"])
    }

    func testBirthdaysOfTheTwoAreKeptASurprise() async throws {
        let store = store([item("Anna’s birthday", .birthday, in: 10), item("Mikko’s birthday", .birthday, in: 12)])
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), ["Mikko’s birthday"])
        store.ahead.take(try XCTUnwrap(store.ahead.suggestions.first), owner: "Mikko", in: store)
        XCTAssertEqual(store.board.tasks.first?.personal, true)
        XCTAssertEqual(store.board.tasks.first?.owner, "Anna")
    }

    func testLaterAndNotThisTime() async throws {
        let store = store([item("Ella’s birthday", .birthday, in: 20), item("Car inspection", .inspection, in: 25)])
        await store.ahead.update(store, events: [], now: now)
        store.ahead.postpone(store.ahead.suggestions[0], now: now)
        store.ahead.decline(store.ahead.suggestions[0], in: store)
        XCTAssertEqual(store.board.dates.last?.skipped, day(25))
        XCTAssertFalse(store.board.history.contains { $0.summary.contains("Car inspection") && $0.kind == .edited })
        await store.ahead.update(store, events: [], now: later(1))
        XCTAssertEqual(titles(store), [])
        await store.ahead.update(store, events: [], now: later(7))
        XCTAssertEqual(titles(store), ["Ella’s birthday"])
        store.ahead.reopen(store.board.dates[1].id, in: store)
        await store.ahead.update(store, events: [], now: later(7))
        XCTAssertEqual(titles(store), ["Ella’s birthday", "Car inspection"])
        // Next year it's asked again.
        store.board.dates[1].skipped = day(25)
        XCTAssertEqual(Horizon.all(store, events: [], now: later(40)).first { $0.kind == .inspection }?.skipped, false)
    }

    // MARK: AI

    func testPrivateItemsAreNotSentToTheAI() {
        let store = store([item("Secret trip", .other, in: 5, personal: true), item("Car inspection", .inspection, in: 25)])
        store.board.dates[1].notes = "Usually at Katsastus Oy"
        store.board.memories = [Memory(text: "Secret ring size 52", personal: true), Memory(text: "Ella likes horses")]
        store.board.tasks = [NestTask(title: "Secret present", owner: "Anna", personal: true)]
        let input = AheadInput(coming: Horizon.all(store, events: [], now: now), events: [], declined: ["Boat: Wash it"], now: now)
        let prompt = AheadWriter.prompt(input, known: AheadWriter.known(input), run: AgentRun(store: store, personal: false))
        XCTAssertFalse(prompt.contains("Secret"))
        XCTAssertTrue(prompt.contains("Car inspection"))
        XCTAssertTrue(prompt.contains("Usually at Katsastus Oy"))
        XCTAssertTrue(prompt.contains("Ella likes horses"))
        XCTAssertTrue(prompt.contains("Boat: Wash it"))
    }

    func testAIAnswersKeepTheHouseholdsDates() throws {
        let store = store([item("Ella’s birthday", .birthday, in: 20)])
        let trip = store.board.lists.first { $0.title == "Lapland trip" }!
        let input = AheadInput(coming: Horizon.all(store, events: [], now: now), events: [], declined: [], now: now)
        let known = AheadWriter.known(input)
        let run = AgentRun(store: store, personal: false)
        let prompt = AheadWriter.prompt(input, known: known, run: run)
        let ref = String(try XCTUnwrap(prompt.firstMatch(of: /(l\d+) “Lapland trip”/)).1)
        func entry(_ ref: String, _ date: String, _ task: String, by: String = "", owner: String = "") -> String {
            #"{"ref":"\#(ref)","date":"\#(date)","message":"Soon.","task":"\#(task)","by":"\#(by)","owner":"\#(owner)","help":"Suggest gifts","steps":["One"," ","Two"]}"#
        }
        let json = """
            {"suggestions":[\(entry("x1", "2031-01-01", "Buy skates", by: day(10), owner: "mikko")),
            \(entry(ref, day(40), "Book the cottage", by: day(90))),
            \(entry("x9", day(30), "Made up")),\(entry(ref, day(300), "Too far")),\(entry(ref, day(-3), "Past"))],"covered":["x1","x7"]}
            """
        let answer = try AheadWriter.decode(json, input: input, known: known, run: run, store: store)
        XCTAssertEqual(answer.suggestions.map(\.task), ["Buy skates", "Book the cottage"])
        let first = answer.suggestions[0]
        XCTAssertEqual([Day.text(first.date), Day.text(first.by)], [day(20), day(10)])
        XCTAssertEqual(first.owner, "Mikko")
        XCTAssertEqual(first.steps, ["One", "Two"])
        XCTAssertEqual(answer.suggestions[1].link, AgentLog.Link(kind: .list, id: trip.id))
        XCTAssertLessThanOrEqual(answer.suggestions[1].by, answer.suggestions[1].date)
        XCTAssertEqual(answer.covered, [input.coming[0].key])
        XCTAssertThrowsError(try AheadWriter.decode("{}", input: input, known: known, run: run, store: store))
    }

    func testTheAIIsAskedOnceADayAndNothingIsLostWhenItFails() async {
        let store = store([item("Ella’s birthday", .birthday, in: 20), item("Car inspection", .inspection, in: 25), item("Home insurance", .insurance, in: 28)])
        var asked = 0
        struct Down: Error {}
        await store.ahead.update(store, events: [], now: now) { _ in asked += 1; throw Down() }
        XCTAssertEqual(titles(store), ["Ella’s birthday", "Car inspection"])
        XCTAssertNotNil(store.ahead.problem)
        await store.ahead.update(store, events: [], now: now) { _ in asked += 1; throw Down() }
        XCTAssertEqual(asked, 1, "Not again right away")

        let answer: (AheadInput) async throws -> AheadAnswer = { input in
            asked += 1
            var fitted = AheadSuggestion(input.coming[2], store: store, now: self.now)
            fitted.message = "Fitted"
            return AheadAnswer(suggestions: [fitted], covered: [input.coming[0].key])
        }
        await store.ahead.update(store, events: [], now: now.addingTimeInterval(4000), write: answer)
        // The AI's first, then what it said nothing about. What it found taken care of is left out.
        XCTAssertEqual(store.ahead.suggestions.map(\.title), ["Home insurance", "Car inspection"])
        XCTAssertEqual(store.ahead.suggestions.first?.message, "Fitted")
        await store.ahead.update(store, events: [], now: now.addingTimeInterval(9000), write: answer)
        XCTAssertEqual(asked, 2)
        XCTAssertNil(store.ahead.problem)
    }

    // MARK: Storage

    func testDatesAreSavedPrivatelyOrSharedAndMergeByField() throws {
        var board = Board.example()
        board.dates = [item("Ella’s birthday", .birthday, in: 20), item("Mine", .other, in: 5, personal: true)]
        let rows = try BoardCodec.encode(board, previous: [], now: now)
        XCTAssertEqual(rows.first { $0.id == "private-date-\(board.dates[1].id)" }?.personal, true)
        XCTAssertEqual(try BoardCodec.decode(rows).dates.map(\.title).sorted(), ["Ella’s birthday", "Mine"])
    }

    func testAskSavesChangesAndUndoesADate() throws {
        let store = store()
        let run = AgentRun(store: store, personal: false)
        let reply = run.perform("save_date", arguments: #"{"title":"Car inspection","kind":"inspection","day":"2027-03-03"}"#)
        let ref = String(try XCTUnwrap(reply.firstMatch(of: /d\d+/)).0)
        XCTAssertEqual(store.board.dates.first?.lead, 30)
        _ = run.perform("save_date", arguments: #"{"date":"\#(ref)","days_before":45}"#)
        XCTAssertEqual(store.board.dates.count, 1)
        XCTAssertEqual(store.board.dates.first?.lead, 45)
        XCTAssertEqual(store.board.dates.first?.title, "Car inspection")
        _ = run.perform("save_date", arguments: #"{"title":"Bad","day":"3.3.2027"}"#)
        XCTAssertEqual(store.board.dates.count, 1)
        let message = ChatLine(author: "Huushold", text: "Done", personal: false, assistant: true, actions: run.log())
        store.board.messages.append(message)
        store.undoActions(of: message.id)
        XCTAssertTrue(store.board.dates.isEmpty)
    }
}
