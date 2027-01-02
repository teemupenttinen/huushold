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

    func testDatePreviewMatchesTheFirstDayOfTheHomeSuggestion() async throws {
        let birthday = KeyDate(title: "Ella’s birthday", day: "2027-01-16", added: now)
        let preview = try XCTUnwrap(birthday.occurrence(from: now))
        let start = try XCTUnwrap(preview.suggestionStart)
        XCTAssertEqual(Day.text(start), "2026-12-26")
        let store = store([birthday])
        await store.ahead.update(store, events: [], now: start.addingTimeInterval(-1))
        XCTAssertTrue(titles(store).isEmpty)
        await store.ahead.update(store, events: [], now: start)
        XCTAssertEqual(titles(store), [birthday.title])
        XCTAssertTrue(preview.isTime(later(4)), "On 27 December the suggestion can already appear")
    }

    func testDatePreviewFollowsTheEditedLeadDayAndRecurrence() throws {
        var birthday = KeyDate(title: "Ella’s birthday", day: "2019-01-16", added: now)
        func start() -> String? { birthday.occurrence(from: now)?.suggestionStart.map(Day.text) }
        XCTAssertEqual(start(), "2026-12-26")
        birthday.lead = 7
        XCTAssertEqual(start(), "2027-01-09")
        birthday.day = "2019-01-18"
        XCTAssertEqual(start(), "2027-01-11")
        birthday.skipped = "2027-01-18"
        let skipped = try XCTUnwrap(birthday.occurrence(from: now))
        XCTAssertTrue(skipped.skipped)
        XCTAssertFalse(skipped.isTime(later(20)))
        birthday.years = 0
        XCTAssertNil(birthday.occurrence(from: now))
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
        store.ahead.take(store.ahead.suggestions[0], owner: "Mikko", in: store, now: now)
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
        XCTAssertEqual(suggestion.message, "Ella’s birthday is in 3 weeks. There’s no task for a gift yet.")
        one.ahead.take(suggestion, owner: "Mikko", in: one, now: now)
        two.ahead.take(try XCTUnwrap(two.ahead.suggestions.first), owner: "Anna", in: two, now: now)
        let task = try XCTUnwrap(one.board.tasks.first)
        XCTAssertEqual(task.id, two.board.tasks.first?.id)
        XCTAssertEqual([task.title, task.owner], ["Figure out a gift for Ella", "Mikko"])
        XCTAssertEqual(task.due.map(Day.text), day(16))
        XCTAssertTrue(one.ahead.suggestions.isEmpty)
        // The partner's phone sees the task and stops asking.
        let other = store(dates)
        other.board.tasks = one.board.tasks
        await other.ahead.update(other, events: [], now: now)
        XCTAssertTrue(other.ahead.suggestions.isEmpty)
    }

    /// A Finnish iPhone's Birthdays calendar writes it this way.
    func testABirthdayInTheCalendarAsksForAGiftTask() async throws {
        let store = store()
        func event(_ title: String, _ days: Int) -> DayEvent { DayEvent(id: title, title: title, start: later(days), end: later(days), allDay: true) }
        let events = [event("Liisa Virtanen täyttää vuosia", 15), event("Ella täyttää 8 vuotta", 15), event("Pekka’s 40th birthday", 60)]
        await store.ahead.update(store, events: events, now: now)
        XCTAssertEqual(Set(store.ahead.suggestions.map(\.message)), [
            "Liisa Virtanen has a birthday in 2 weeks. There’s no task for a gift yet.", "Ella turns 8 in 2 weeks. There’s no task for a gift yet.",
        ])
        XCTAssertEqual(Set(store.ahead.suggestions.map(\.task)), ["Figure out a gift for Liisa Virtanen", "Figure out a gift for Ella"])
        store.board.tasks = [NestTask(title: "Keksi lahja: Ella", owner: "Anna")]
        await store.ahead.update(store, events: events, now: now)
        XCTAssertEqual(titles(store), ["Liisa Virtanen täyttää vuosia"])
    }

    func testTheAICannotSwapTheGiftTaskForSomethingElse() async throws {
        let store = store([item("Ella’s birthday", .birthday, in: 20)])
        await ask(store) { _ in [Said(ref: "x1", options: [[self.change("new_note", title: "Gift ideas", items: ["Skates"])]])] }
        let card = try XCTUnwrap(store.ahead.suggestions.first)
        XCTAssertNil(card.options)
        XCTAssertEqual(card.task, "Figure out a gift for Ella")
    }

    func testAnExistingTaskCountsAsTaken() async {
        let store = store([item("Ella’s birthday", .birthday, in: 20), item("Mikko’s passport", .passport, in: 80), item("Ella’s passport", .passport, in: 85)])
        store.board.tasks = [NestTask(title: "Buy Ellan lahja", owner: "Anna"), NestTask(title: "Renew Ella’s passport", owner: "Anna", completed: now)]
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), ["Mikko’s passport"])
    }

    func testBirthdayTaskIsSharedWithTheChosenOwner() async throws {
        let store = store([item("Anna’s birthday", .birthday, in: 10), item("Mikko’s birthday", .birthday, in: 12)])
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), ["Mikko’s birthday"])
        store.ahead.take(try XCTUnwrap(store.ahead.suggestions.first), owner: "Mikko", in: store)
        XCTAssertEqual(store.board.tasks.first?.personal, false)
        XCTAssertEqual(store.board.tasks.first?.owner, "Mikko")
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
        let prompt = AheadWriter.prompt(input, store: store, known: AheadWriter.known(input), run: AgentRun(store: store))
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
        let run = AgentRun(store: store)
        let prompt = AheadWriter.prompt(input, store: store, known: known, run: run)
        let ref = String(try XCTUnwrap(prompt.firstMatch(of: /(l\d+) “Lapland trip”/)).1)
        func entry(_ ref: String, _ date: String, _ task: String, by: String = "", owner: String = "") -> String {
            #"{"ref":"\#(ref)","date":"\#(date)","message":"Soon.","task":"\#(task)","by":"\#(by)","owner":"\#(owner)","steps":["One"," ","Two"]}"#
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
        XCTAssertNil(answer.suggestions[1].options)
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

    func testRefreshingLooksAgainAndAFailureTakesNothingAway() async throws {
        let store = store([
            item("Ella’s birthday", .birthday, in: 20), item("Car inspection", .inspection, in: 25), item("Home insurance", .insurance, in: 28),
        ])
        await store.ahead.update(store, events: [], now: now)
        for suggestion in store.ahead.suggestions { store.ahead.decline(suggestion, in: store) }
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), [], "The third waits for tomorrow")
        store.ahead.again()
        await store.ahead.update(store, events: [], now: now)
        XCTAssertEqual(titles(store), ["Home insurance"], "unless asked for, and what was turned down stays away")

        var asked = 0
        func look(fails: Bool = false) async {
            await store.ahead.update(store, events: [], now: now) { input in
                asked += 1
                if fails { throw ChatFailure.offline }
                var fitted = input.coming.map { AheadSuggestion($0, store: store, now: self.now) }
                for index in fitted.indices { fitted[index].message = "Answer \(asked)" }
                return AheadAnswer(suggestions: fitted, covered: [])
            }
        }
        await look()
        XCTAssertEqual(store.ahead.suggestions.map(\.message), ["Answer 1"])
        store.ahead.again()
        await look(fails: true)
        XCTAssertEqual(store.ahead.suggestions.map(\.message), ["Answer 1"])
        XCTAssertNotNil(store.ahead.problem)
        await look()
        XCTAssertEqual(asked, 2, "one tap asks once")
        store.ahead.again()
        await look()
        XCTAssertEqual(store.ahead.suggestions.map(\.message), ["Answer 3"], "a tap right after a failure asks again")
        XCTAssertNil(store.ahead.problem)
    }

    /// Opening the app with new tasks asks again on the same day.
    func testNewTasksAskAgainWhenTheAppIsOpened() async throws {
        let store = store([item("Ella’s birthday", .birthday, in: 20), item("Car inspection", .inspection, in: 25)])
        var asked = 0
        func open(_ minutes: Double = 0, opened: Bool = true, fails: Bool = false) async {
            await store.ahead.update(store, events: [], now: now.addingTimeInterval(minutes * 60), opened: opened) { input in
                asked += 1
                if fails { throw ChatFailure.offline }
                var fitted = input.coming.map { AheadSuggestion($0, store: store, now: self.now) }
                for index in fitted.indices { fitted[index].message = "Answer \(asked)" }
                return AheadAnswer(suggestions: fitted, covered: [])
            }
        }
        await open()
        await open()
        XCTAssertEqual(asked, 1, "nothing new")
        store.ahead.take(try XCTUnwrap(store.ahead.suggestions.first), owner: store.me, in: store, now: now)
        store.board.tasks.append(NestTask(title: "A surprise", owner: store.me, personal: true))
        await open()
        XCTAssertEqual(asked, 1, "one made from a suggestion isn't news, and a private one isn't sent")

        store.board.tasks.append(NestTask(title: "Fix the tap", owner: store.partner))
        await open(opened: false)
        XCTAssertEqual(asked, 1, "not while the app is in use")
        await open(1, fails: true)
        XCTAssertEqual(asked, 2)
        XCTAssertEqual(store.ahead.suggestions.map(\.message), ["Answer 1"], "a failure takes nothing away")
        await open(90)
        XCTAssertEqual(asked, 3)
        XCTAssertEqual(store.ahead.suggestions.map(\.message), ["Answer 3"])
        await open(91)
        XCTAssertEqual(asked, 3)
    }

    // MARK: One-tap changes

    private struct Said {
        var ref = "", date = "", message = "Noticed.", task = "", by = ""
        var options: [[[String: Any]]] = []
    }
    private func change(_ kind: String, _ ref: String = "", title: String = "", owner: String = "", due: String = "", items: [String] = [], days: Int = 0) -> [String: Any] {
        ["change": kind, "ref": ref, "title": title, "owner": owner, "due": due, "items": items, "days": days]
    }
    /// Has the AI answer with what `say` makes of the refs, and shows the result as Today would.
    private func ask(_ store: NestStore, events: [DayEvent] = [], at time: Date? = nil, _ say: @escaping (AgentRun) -> [Said]) async {
        await store.ahead.update(store, events: events, now: time ?? now) { input in
            let run = AgentRun(store: store)
            let known = AheadWriter.known(input)
            _ = AheadWriter.prompt(input, store: store, known: known, run: run)
            let suggestions = say(run).map { said -> [String: Any] in
                [
                    "ref": said.ref, "date": said.date, "message": said.message, "task": said.task, "by": said.by, "owner": "",
                    "steps": [String](), "options": said.options.map { ["changes": $0] },
                ]
            }
            let json = try JSONSerialization.data(withJSONObject: ["suggestions": suggestions, "covered": [String]()])
            return try AheadWriter.decode(String(decoding: json, as: UTF8.self), input: input, known: known, run: run, store: store)
        }
    }
    private func link(_ kind: AgentLog.Change.Kind, _ id: UUID) -> AgentLog.Link { AgentLog.Link(kind: kind, id: id) }
    private func again(_ store: NestStore) async { await store.ahead.update(store, events: [], now: now) { _ in throw ChatFailure.offline } }

    func testMissingThingsAreAddedInOneTapAndTakenBack() async throws {
        let store = store()
        let list = try XCTUnwrap(store.board.lists.first { $0.kind == .groceries })
        await ask(store) { run in
            let ref = run.ref(for: self.link(.list, list.id))!
            return [Said(ref: ref, options: [[self.change("add_items", ref, items: ["Tortillas", "flour", "Oat milk", " "])]])]
        }
        let card = try XCTUnwrap(store.ahead.suggestions.first)
        let option = try XCTUnwrap(card.options?.first)
        XCTAssertEqual(option.map(\.summary), ["Adds Tortillas and flour to “Groceries”"], "Oat milk is on the list already")
        XCTAssertEqual(option.first?.label, "Add to Groceries")
        store.ahead.choose(option, of: card, in: store)
        let items = try XCTUnwrap(store.board.lists[id: list.id]).items
        XCTAssertEqual(items.filter { $0.title.lowercased() == "flour" }.map(\.checked), [false], "Ticked off earlier, it’s wanted again")
        XCTAssertTrue(items.contains { $0.title == "Tortillas" && !$0.checked })
        XCTAssertTrue(store.ahead.suggestions.isEmpty)
        XCTAssertEqual(store.ahead.done?.text, "Added Tortillas and flour to “Groceries”")
        XCTAssertTrue(store.board.history.contains { $0.author == "Huushold AI for Anna" })

        store.ahead.undo(in: store)
        XCTAssertEqual(store.board.lists[id: list.id], list)
        XCTAssertNil(store.ahead.done)
        await again(store)
        XCTAssertEqual(store.ahead.suggestions.map(\.id), [card.id], "It’s asked again")

        // The partner adds them first.
        store.board.lists[id: list.id]?.items += [ListItem(title: "tortillas"), ListItem(title: "Flour")]
        await again(store)
        XCTAssertTrue(store.ahead.suggestions.isEmpty)
    }

    func testAStuckTaskCanMoveOrGoUnlessSomeoneChangedIt() async throws {
        let store = store()
        let task = NestTask(title: "Fix the shed door", owner: "Mikko", due: later(-6))
        store.board.tasks = [task]
        let say: (AgentRun) -> [Said] = { run in
            let ref = run.ref(for: self.link(.task, task.id))!
            return [Said(ref: ref, date: self.day(0), options: [[self.change("move_task", ref, due: self.day(4))], [self.change("delete_task", ref)]])]
        }
        await ask(store, say)
        var card = try XCTUnwrap(store.ahead.suggestions.first)
        XCTAssertEqual(card.options?.map { $0[0].label }, ["Move it", "Delete it"])
        // It moved elsewhere meanwhile: a tap on a card still on screen does nothing.
        store.board.tasks[0].due = later(2)
        store.ahead.choose(card.options![1], of: card, in: store)
        XCTAssertEqual(store.board.tasks.count, 1)
        XCTAssertNotNil(store.message)

        store.board.tasks = [task]
        store.ahead.again()
        await ask(store, at: later(20), say)
        XCTAssertTrue(store.ahead.suggestions.isEmpty, "The new day has passed by then, so only deleting is left, and that isn’t offered alone")
        await ask(store, at: later(21)) { run in
            let ref = run.ref(for: self.link(.task, task.id))!
            return [Said(ref: ref, options: [[self.change("add_steps", ref, items: ["Buy hinges", "Fit them"]), self.change("give_task", ref, owner: "anna")]])]
        }
        card = try XCTUnwrap(store.ahead.suggestions.first)
        store.ahead.choose(card.options![0], of: card, in: store)
        XCTAssertEqual(store.board.tasks[0].steps.map(\.title), ["Buy hinges", "Fit them"])
        XCTAssertEqual(store.board.tasks[0].owner, "Anna")
        store.ahead.undo(in: store)
        XCTAssertEqual(store.board.tasks, [task])
    }

    func testOnlyWhatIsRealAndSharedCanBeChanged() async throws {
        let store = store([item("Mikko’s birthday", .birthday, in: 12)])
        let secret = NestTask(title: "Secret present", owner: "Anna", personal: true)
        let done = NestTask(title: "Done already", owner: "Anna", completed: now)
        let open = NestTask(title: "Open", owner: "Anna")
        store.board.tasks = [secret, done, open]
        await ask(store) { run in
            XCTAssertNil(run.ref(for: self.link(.task, secret.id)))
            let (finished, ref) = (run.ref(for: self.link(.task, done.id))!, run.ref(for: self.link(.task, open.id))!)
            return [
                Said(ref: "t99", options: [[self.change("delete_task", "t99")]]),
                Said(ref: finished, options: [[self.change("delete_task", finished)]]),
                Said(ref: ref, options: [[self.change("give_task", ref, owner: "Liisa")]]),
                Said(ref: ref, options: [[self.change("add_items", ref, items: ["Milk"])]]),
                Said(ref: ref, options: [[self.change("move_task", ref, due: self.day(-2))]]),
                Said(ref: ref, options: [[self.change("move_task", ref, due: self.day(3)), self.change("delete_task", "t99")]]),
                Said(ref: ref, options: [[self.change("paint_it", ref)]]),
                Said(ref: "x1", options: [[self.change("new_note", title: "Mikko’s surprise", items: ["Cake"])]]),
            ]
        }
        // A birthday with no valid task falls back to the on-device suggestion.
        XCTAssertEqual(store.ahead.suggestions.map(\.title), ["Mikko’s birthday"])
        XCTAssertNil(store.ahead.suggestions.first?.options)
    }

    func testThisWeekIsCoveredAndADateIsNotCrowdedOut() async throws {
        let store = store([item("Car inspection", .inspection, in: 25)])
        let events = [
            DayEvent(id: "a", title: "Swimming", start: later(1), end: later(1).addingTimeInterval(3600)),
            DayEvent(id: "b", title: "Museum", start: later(2), end: later(2).addingTimeInterval(3600)),
            DayEvent(id: "c", title: "Party", start: later(3), end: later(3).addingTimeInterval(3600)),
        ]
        await ask(store, events: events) { run in
            events.map { Said(ref: run.ref(event: $0), task: "Get ready for \($0.title)", by: "\(Day.text($0.start)) 08:30") }
        }
        XCTAssertEqual(titles(store), ["Swimming", "Car inspection", "Museum"])
        let card = store.ahead.suggestions[0]
        store.ahead.take(card, owner: "Mikko", in: store, now: now)
        let task = try XCTUnwrap(store.board.tasks.first)
        XCTAssertEqual(task.due.map { AgentRun.stamp($0) }, "\(day(1)) 08:30")
        XCTAssertEqual(store.ahead.done?.text, "Added “Get ready for Swimming” for Mikko")
        store.ahead.undo(in: store)
        XCTAssertTrue(store.board.tasks.isEmpty)
        // A cancelled event takes its suggestion along.
        await store.ahead.update(store, events: Array(events.dropFirst(2)), now: now) { _ in throw ChatFailure.offline }
        XCTAssertFalse(titles(store).contains("Swimming"))
        XCTAssertFalse(titles(store).contains("Museum"))
    }

    func testSignsAreCountedFromSharedItemsOnly() throws {
        // From today, as the history keeps what changed only for the last 30 days.
        let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        func later(_ days: Int) -> Date { Day.calendar.date(byAdding: .day, value: days, to: now)! }
        let store = store()
        var board = Board.example()
        let list = try XCTUnwrap(board.lists.first { $0.kind == .groceries })
        let task = NestTask(title: "Fix the shed door", owner: "Mikko", due: later(-5))
        let secret = NestTask(title: "Secret", owner: "Anna", personal: true, due: later(-9))
        board.tasks = [task, secret, NestTask(title: "Sort photos", owner: "Anna", created: later(-50))]
        board.routines = [Routine(title: "Vacuum", room: "Hall", owner: "Anna", interval: 7, lastDone: .now.addingTimeInterval(-20 * 86_400))]
        func entry(_ record: String, _ days: Int, _ before: BoardCodec.Piece, _ after: BoardCodec.Piece, personal: Bool = false) throws -> HistoryEntry {
            HistoryEntry(
                at: later(days), author: "Anna", record: record, kind: .edited, summary: "", before: try JSONEncoder().encode(before),
                after: try JSONEncoder().encode(after), personal: personal)
        }
        func moved(_ task: NestTask, to days: Int) -> NestTask {
            var task = task
            task.due = later(days)
            return task
        }
        for days in [-20, -12] {
            board.history.append(try entry("home-task-\(task.id)", days, .task(moved(task, to: days)), .task(moved(task, to: days + 6))))
            board.history.append(try entry("private-task-\(secret.id)", days, .task(moved(secret, to: days)), .task(moved(secret, to: days + 6)), personal: true))
        }
        for (title, days) in [("Bananas", [-21, -14, -7]), ("Eggs", [-9, -2]), ("Coffee beans", [-21, -14, -7])] {
            for day in days {
                let old = ListItem(title: title)
                var new = old
                new.checked = true
                board.history.append(try entry("home-item-\(old.id)", day, .item(list.id, old, 1, false), .item(list.id, new, 1, false)))
            }
        }
        store.board = board
        let events = [
            DayEvent(id: "a", title: "Football", start: later(2), end: later(2).addingTimeInterval(5400)),
            DayEvent(id: "b", title: "Dentist", start: later(2).addingTimeInterval(3600), end: later(2).addingTimeInterval(7200)),
            DayEvent(id: "c", title: "Lunch", start: later(3), end: later(3).addingTimeInterval(3600)),
        ]
        let run = AgentRun(store: store)
        let lines = Signs.lines(store, events: events, run: run, now: now)
        let text = lines.joined(separator: "\n")
        XCTAssertTrue(text.contains("put off 2 times and 5 days overdue"), text)
        XCTAssertTrue(text.contains("open for 50 days without a date"), text)
        XCTAssertTrue(text.contains("every 7 days but was last done 20 days ago"), text)
        XCTAssertTrue(text.contains("Football and") && text.contains("Dentist overlap"), text)
        XCTAssertTrue(text.contains("Bananas is bought about every 7 days, last 7 days ago"), text)
        XCTAssertFalse(text.contains("Eggs"), "Twice isn’t a habit")
        XCTAssertFalse(text.contains("Coffee"), "On the list already")
        XCTAssertFalse(text.contains("9 days overdue"), text)
        // What was done for an occasion a year ago depends on the day.
        let counted = ["has been", "comes round", "overlap on", "is bought"]
        XCTAssertEqual(lines.filter { line in counted.contains { line.contains($0) } }.count, 5, text)
    }

    func testTheArchiveIsLearntFrom() async throws {
        let store = store()
        func old(_ title: String, _ kind: ListKind, started: Int, archived: Int, _ ticked: [String], left: [String] = [], personal: Bool = false) -> NestList {
            NestList(
                title: title, kind: kind, personal: personal,
                items: ticked.map { ListItem(title: $0, checked: true) } + left.map { ListItem(title: $0) }, created: later(started), archived: later(archived))
        }
        var secret = old("Kept out", .checklist, started: -360, archived: -300, ["Nothing"])
        secret.useForSuggestions = false
        store.board.lists += [
            old("Christmas food", .checklist, started: -360, archived: -350, ["Ham"], left: ["Lutefisk"]),
            old("Midsummer", .checklist, started: -180, archived: -170, ["Herring"]),
            old("Secret gifts", .checklist, started: -360, archived: -350, ["Ring"], personal: true), secret,
            old("Shop 1", .groceries, started: -22, archived: -21, ["Bananas"]), old("Shop 2", .groceries, started: -15, archived: -14, ["Bananas"]),
            old("Shop 3", .groceries, started: -8, archived: -7, ["Bananas"], left: ["Dill"]),
        ]
        let input = AheadInput(coming: [], events: [], declined: ["Boat: Wash it"], accepted: ["Lapland: Pack the skis"], now: now)
        let run = AgentRun(store: store)
        let prompt = AheadWriter.prompt(input, store: store, known: [:], run: run)
        XCTAssertTrue(prompt.contains("ticked: Ham · left undone: Lutefisk"), prompt)
        XCTAssertTrue(prompt.contains("“Christmas food” was started about this time last year"), prompt)
        XCTAssertFalse(prompt.contains("“Midsummer” was started"))
        XCTAssertTrue(prompt.contains("Bananas is bought about every 7 days, last 7 days ago"), prompt)
        XCTAssertTrue(prompt.contains("Taken up lately: Lapland: Pack the skis"))
        XCTAssertFalse(prompt.contains("Secret gifts") || prompt.contains("Kept out"), "Private and excluded notes stay out")
        XCTAssertFalse(run.context(question: "", attachedList: nil, attachedTask: nil).contains("Secret gifts"))
        store.board.useSuggestions = false
        XCTAssertFalse(AgentRun(store: store).context(question: "", attachedList: nil, attachedTask: nil).contains("Lutefisk"))
        store.board.useSuggestions = true

        // An archived note can't be added to, but a new one can take its name.
        let food = try XCTUnwrap(store.board.lists.first { $0.title == "Christmas food" })
        await ask(store) { run in
            let ref = run.ref(for: self.link(.list, food.id))!
            return [
                Said(ref: ref, options: [[self.change("add_items", ref, items: ["Rosolli"])]]),
                Said(ref: ref, date: self.day(1), options: [[self.change("new_note", title: "Christmas food", items: ["Ham"])]]),
            ]
        }
        XCTAssertEqual(store.ahead.suggestions.count, 1)
        let card = try XCTUnwrap(store.ahead.suggestions.first)
        store.ahead.choose(try XCTUnwrap(card.options?.first), of: card, in: store)
        XCTAssertEqual(store.board.openLists.filter { $0.title == "Christmas food" }.count, 1)
        XCTAssertEqual(store.ahead.state.accepted, ["Christmas food: Makes a note “Christmas food” with Ham"])
        store.ahead.undo(in: store)
        XCTAssertEqual(store.ahead.state.accepted, [], "Taken back, it says nothing")
    }

    func testAnEarlierYearComesUpWhenTheOccasionIsNear() async throws {
        let store = store()
        store.board.lists = [
            NestList(title: "Ski trip 2026", items: [ListItem(title: "Skis", checked: true)], created: later(55 - 365), archived: later(80 - 365)),
            NestList(title: "Too early", items: [ListItem(title: "Tent", checked: true)], created: later(70 - 365), archived: later(90 - 365)),
            NestList(title: "Easter 2026", items: [ListItem(title: "Eggs")], created: later(40 - 365)),
            NestList(title: "New Year 2026", items: [ListItem(title: "Tin")], created: later(-365), archived: later(-350)),
            NestList(title: "New Year 2027", items: [ListItem(title: "Tin")], created: later(-3)),
        ]
        func done(_ title: String, _ days: Int, personal: Bool = false, repeats: Int = 0) -> NestTask {
            NestTask(title: title, owner: "Anna", personal: personal, due: later(days), completed: later(days), repeatDays: repeats)
        }
        store.board.tasks = [
            done("Book the cabin", 30 - 365), done("Mow the lawn", -180), done("Hide the gift", 30 - 365, personal: true),
            done("Take out the bins", 30 - 365, repeats: 7), done("Yesterday’s", -1),
        ]
        let run = AgentRun(store: store)
        let text = Signs.lines(store, events: [], run: run, now: now).joined(separator: "\n")
        XCTAssertTrue(text.contains("“Ski trip 2026” was started about this time last year"), text)
        XCTAssertTrue(text.contains("“Easter 2026”, still open, was started about this time last year"), text)
        XCTAssertTrue(text.contains("“Book the cabin”"), text)
        for title in ["Too early", "New Year", "Mow the lawn", "Hide the gift", "Take out the bins", "Yesterday’s"] {
            XCTAssertFalse(text.contains(title), "\(title) in: \(text)")
        }

        let trip = store.board.lists[0].id
        func suggest(_ date: String, at time: Date? = nil) async {
            store.ahead.again()
            await ask(store, at: time) { run in
                [Said(ref: run.ref(for: self.link(.list, trip))!, date: date, options: [[self.change("new_note", title: "Ski trip 2027", items: ["Skis"])]])]
            }
        }
        await suggest(day(61))
        XCTAssertEqual(titles(store), [], "Too early")
        await suggest("")
        XCTAssertEqual(titles(store), [], "Without a day there’s no telling")
        await suggest(day(58))
        XCTAssertEqual(titles(store), ["Ski trip 2026"])
        store.ahead.decline(try XCTUnwrap(store.ahead.suggestions.first), in: store)
        await suggest(day(57), at: later(1))
        XCTAssertEqual(titles(store), [], "Turned down, it isn’t asked about again this year")
    }

    func testRefsStayOutOfWhatIsShown() async throws {
        let store = store()
        let list = try XCTUnwrap(store.board.lists.first { $0.kind == .groceries })
        var ref = ""
        await ask(store) { run in
            ref = run.ref(for: self.link(.list, list.id))!
            return [Said(ref: ref, message: "The list \(ref) (\(ref).1) is short, and l999 and 20 m2 stay.", options: [[self.change("add_items", ref, items: ["Tortillas"])]])]
        }
        XCTAssertEqual(store.ahead.suggestions.first?.message, "The list is short, and l999 and 20 m2 stay.")
    }

    func testLegacySuggestionFeedbackIsNotSentToTheHouseholdAssistant() async throws {
        let store = store()
        let url = FileManager.default.temporaryDirectory.appending(path: "ahead-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let old = LookingAhead.State(home: "\(store.demo)|\(store.me)|\(store.partner)", day: day(0),
                                     declined: ["Old private date"], accepted: ["Old private task"])
        try JSONEncoder().encode(old).write(to: url)
        let ahead = LookingAhead(file: url)
        XCTAssertFalse(ahead.state.declined.isEmpty)
        var called = false
        await ahead.update(store, events: [], now: now) { input in
            called = true
            XCTAssertTrue(input.declined.isEmpty && input.accepted.isEmpty)
            return AheadAnswer(suggestions: [], covered: [])
        }
        XCTAssertTrue(called)
    }

    func testSuggestionsSavedBeforeChangesStillLoad() throws {
        let old = #"{"home":"h","day":"2026-12-23","today":["a"],"later":{},"answered":{"b":"2027-01-01"},"declined":[],"covered":[],"writtenOn":"","written":[{"id":"a","kind":"other","title":"T","date":0,"message":"M","task":"K","by":0,"steps":[],"notes":"","help":"","personal":false,"origin":"","ai":true}]}"#
        let state = try JSONDecoder().decode(LookingAhead.State.self, from: Data(old.utf8))
        XCTAssertEqual(state.written.first?.task, "K")
        XCTAssertNil(state.written.first?.options)
        XCTAssertEqual(state.answered, ["b": "2027-01-01"])
    }

    // MARK: Storage

    func testNewDatesAreOnlySavedToTheHousehold() throws {
        var board = Board.example()
        board.dates = [item("Ella’s birthday", .birthday, in: 20), item("Mine", .other, in: 5, personal: true)]
        let rows = try BoardCodec.encode(board, previous: [], now: now)
        XCTAssertTrue(rows.allSatisfy(\.isHousehold))
        XCTAssertEqual(try BoardCodec.decode(rows).dates.map(\.title).sorted(), ["Ella’s birthday"])
    }

    func testAskSavesChangesAndUndoesADate() throws {
        let store = store()
        let run = AgentRun(store: store)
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
