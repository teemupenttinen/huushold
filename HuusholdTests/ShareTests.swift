import XCTest

@testable import Huushold

@MainActor
final class ShareTests: XCTestCase {
    /// Wednesday 23 December 2026 in local time.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
    private func find(_ text: String, title: String = "") -> [SharedDraft] {
        SharedFinder.drafts(title: title, text: text, me: "Anna", now: now)
    }

    func testASchoolMessageBecomesAnEventAndATask() throws {
        let found = find("Dear parents,\nThe spring concert is on 15.1.2027 at 17:30-19:00 in the gym.\nPlease return the photo form by 8.1.2027.")
        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(found[0].kind, .event)
        XCTAssertEqual(found[0].title, "The spring concert")
        XCTAssertEqual(found[0].date, at(2027, 1, 15, 17, 30))
        XCTAssertEqual(found[0].end, at(2027, 1, 15, 19, 0))
        XCTAssertEqual(found[1].kind, .task)
        XCTAssertEqual(found[1].title, "Return the photo form")
        XCTAssertEqual(found[1].due, at(2027, 1, 8, 9))
    }

    func testFinnishDatesWithoutAYear() throws {
        let found = find("Vanhempainilta pidetään pe 15.1. klo 17–18.30 koululla. Ilmoittautuminen viimeistään 8.1.")
        XCTAssertEqual(found.map(\.kind), [.event, .task])
        XCTAssertEqual(found[0].title, "Vanhempainilta")
        XCTAssertEqual(found[1].title, "Ilmoittautuminen")
        XCTAssertEqual(found[0].date, at(2027, 1, 15, 17))
        XCTAssertEqual(found[0].end, at(2027, 1, 15, 18, 30))
        XCTAssertEqual(found[1].date, at(2027, 1, 8))
        XCTAssertFalse(found[1].timed)
    }

    func testALineWithOnlyATimeIsNamedAfterTheInvitation() {
        let found = find("Birthday party!\nMilo turns 7\nSaturday 16.1.2027 at 14:00-16:00\nHopLop Helsinki\nRSVP by 10.1.2027")
        XCTAssertEqual(found.map(\.title), ["Birthday party", "RSVP: Birthday party"])
        XCTAssertEqual(found.map(\.kind), [.event, .task])
    }

    func testPastDatesAndTimesAloneSuggestNothingDated() {
        let found = find("Thanks for coming on 1.12.2026.\nLessons end at 14:00.", title: "School news")
        XCTAssertEqual(found.map(\.title), ["School news"])
        XCTAssertNil(found[0].date)
        XCTAssertTrue(found[0].notes.contains("Lessons end at 14:00."))
    }

    func testALongListCanGiveMoreSuggestions() throws {
        XCTAssertEqual(SharedFinder.limit(for: "One line"), 8)
        XCTAssertEqual(SharedFinder.limit(for: (1...25).map { "Thing \($0)" }.joined(separator: "\n\n")), 25)
        XCTAssertEqual(SharedFinder.limit(for: String(repeating: "Thing\n", count: 300)), 40)
        let found = find((1...20).map { "Call number \($0) by 8.1.2027" }.joined(separator: "\n"))
        XCTAssertEqual(found.count, 20)
        let entry = #"{"kind":"task","title":"Call","start":"","end":"","location":"","owner":"","notes":""}"#
        let json = #"{"suggestions":["# + Array(repeating: entry, count: 20).joined(separator: ",") + "]}"
        XCTAssertEqual(try SharedReader.decode(json, store: NestStore(ephemeral: true), limit: 15).count, 15)
    }

    func testASharedListBecomesANoteWithEveryLine() {
        let things = (1...200).map { "Thing \($0)" }
        let long = ListPlanning.note(from: SharedItem(text: things.joined(separator: "\n")))
        XCTAssertEqual(long.items.map(\.title), things, "the first line may be an entry, so it stays")
        XCTAssertEqual(long.title, "Thing 1")

        let ticked = ListPlanning.note(from: SharedItem(text: "Trip\n- [x] Passport\n- [ ] Socks\nAnna:\nMikko:\n- [ ] Skis"))
        XCTAssertEqual(ticked.title, "Trip")
        XCTAssertEqual(ticked.items.map(\.title), ["Passport", "Socks", "Skis"])
        XCTAssertEqual(ticked.items.map(\.checked), [true, false, false])
        XCTAssertEqual(ticked.items.last?.section, "Mikko")
        XCTAssertEqual(ticked.sections, ["Anna", "Mikko"], "a heading with nothing under it stays")
        XCTAssertFalse(ticked.personal)

        // A title set apart by an empty line isn't repeated, but a list with a gap after every line loses nothing.
        XCTAssertEqual(ListPlanning.note(from: SharedItem(text: "Shop\n\nMilk\nEggs\nBread")).items.map(\.title), ["Milk", "Eggs", "Bread"])
        XCTAssertEqual(ListPlanning.note(from: SharedItem(text: "Milk\n\nEggs\n\nBread")).items.map(\.title), ["Milk", "Eggs", "Bread"])
        XCTAssertEqual(ListPlanning.note(from: SharedItem(title: "Shop", text: "Shop\nMilk\nEggs\nBread")).items.count, 3)
        XCTAssertEqual(ListPlanning.note(from: SharedItem(text: "Anna:\nBook\nPuzzle\nMikko:\nSkis")).items.map(\.section), ["Anna", "Anna", "Mikko"])
    }

    func testOtherSharedTextStaysAsText() {
        let text = "Dear parents,\nThe concert is in the gym.\n\nPlease return the form."
        let note = ListPlanning.note(from: SharedItem(title: "News", text: text, link: "https://school.example/news"))
        XCTAssertEqual(note.items.count, 2)
        XCTAssertEqual(note.items[0].style, .text)
        XCTAssertEqual(note.items[0].title, text)
        XCTAssertNotNil(note.items[1].link)
    }

    func testANoteFromTheShareSheetIsSavedOnceWithoutReview() throws {
        let store = NestStore(ephemeral: true)
        let inbox = try XCTUnwrap(store.inbox)
        let item = SharedItem(text: "Milk\nEggs\nBread", note: true)
        try inbox.add(item)
        store.checkShared()
        XCTAssertNil(store.reviewing)
        XCTAssertTrue(inbox.items().isEmpty)
        XCTAssertTrue(store.shared.isEmpty)
        XCTAssertEqual(store.board.lists[id: item.id]?.items.count, 3)
        XCTAssertEqual(store.board.lists[id: item.id]?.personal, false)
        let count = store.board.lists.count
        store.saveNote(item)
        XCTAssertEqual(store.board.lists.count, count)
    }

    func testLegacyPrivateCapturesStayUntouchedOutsideTheHouseholdInbox() throws {
        let store = NestStore(ephemeral: true)
        let inbox = try XCTUnwrap(store.inbox)
        defer { try? FileManager.default.removeItem(at: inbox.folder) }
        let note = SharedItem(text: "Gift ideas", note: true, personal: true)
        let pending = SharedItem(text: "Receipt", photos: 1, personal: true)
        let household = SharedItem(text: "School trip", seen: true)
        let photo = Data([1, 2, 3])
        try inbox.add(note)
        try inbox.add(pending, photos: [photo])
        try inbox.add(household)
        func contents(_ item: SharedItem) throws -> Data {
            try Data(contentsOf: inbox.folder.appending(path: item.id.uuidString).appending(path: "item.json"))
        }
        let originals = try [note, pending].map(contents)
        XCTAssertEqual(inbox.items().map(\.id), [household.id])
        store.checkShared()
        XCTAssertEqual(store.shared.map(\.id), [household.id])
        XCTAssertNil(store.reviewing)
        XCTAssertNil(store.board.lists[id: note.id])

        // Even a stale notification or save request must leave earlier captures alone.
        store.openShared(pending.id)
        XCTAssertNil(store.saveNote(note))
        XCTAssertNil(store.reviewing)
        XCTAssertNil(store.board.lists[id: note.id])
        XCTAssertEqual(try [note, pending].map(contents), originals)
        XCTAssertEqual(inbox.photos(of: pending), [photo])
    }

    func testThingsSharedBeforeTheUpdateStillOpen() throws {
        let old = #"{"id":"6F1B0B0E-8F0B-4A55-9A53-0D6A8B2B7C11","created":0,"title":"","text":"Milk","photos":0,"seen":true}"#
        let item = try JSONDecoder().decode(SharedItem.self, from: Data(old.utf8))
        XCTAssertNil(item.cut)
        XCTAssertNil(item.note)
    }

    func testTheInboxKeepsItemsUntilHandled() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inbox = SharedInbox(folder: folder)
        let first = SharedItem(created: at(2026, 12, 1), title: "First", text: "One")
        try inbox.add(SharedItem(created: at(2026, 12, 2), text: "Two"))
        try inbox.add(first, photos: [Data([1]), Data([2])])
        XCTAssertEqual(inbox.items().map(\.text), ["One", "Two"])
        XCTAssertEqual(inbox.photos(of: inbox.items()[0]), [Data([1]), Data([2])])
        inbox.markSeen(inbox.items()[0])
        XCTAssertEqual(inbox.items().map(\.seen), [true, false])
        inbox.remove(first.id)
        XCTAssertEqual(inbox.items().map(\.text), ["Two"])
    }

    func testOnlyApprovedSuggestionsAreAdded() throws {
        let store = NestStore(ephemeral: true)
        let before = store.board.tasks.count
        let item = SharedItem(title: "News", link: "https://school.example/news")
        var events: [EventDraft] = []
        let drafts = [
            SharedDraft(title: "Return the form", date: at(2027, 1, 8), owner: "Mikko"),
            SharedDraft(title: "Left out", owner: "Anna", chosen: false),
            SharedDraft(kind: .event, title: "Concert", date: at(2027, 1, 15, 17), timed: true, owner: "Anna"),
        ]
        let result = store.approve(drafts, from: item) { events.append($0) }
        XCTAssertTrue(result.left.isEmpty)
        XCTAssertEqual(store.board.tasks.count, before + 1)
        let task = try XCTUnwrap(store.board.tasks.last)
        XCTAssertFalse(task.personal)
        XCTAssertEqual(task.owner, "Mikko")
        XCTAssertEqual(task.due, at(2027, 1, 8, 9))
        XCTAssertEqual(task.links?.count, 1)
        XCTAssertEqual(events.map(\.title), ["Concert"])
        XCTAssertEqual(events[0].end, at(2027, 1, 15, 18))
    }

    func testAnEventTheCalendarRefusesStaysInReview() {
        let store = NestStore(ephemeral: true)
        let before = store.board.tasks.count
        let drafts = [
            SharedDraft(title: "Buy flowers", owner: "Mikko"),
            SharedDraft(kind: .event, title: "Concert", date: at(2027, 1, 15, 17), timed: true, owner: "Anna"),
        ]
        let result = store.approve(drafts, from: SharedItem(text: "x")) { _ in throw CocoaError(.fileNoSuchFile) }
        XCTAssertEqual(result.left.map(\.title), ["Concert"])
        XCTAssertNotNil(result.problem)
        XCTAssertEqual(store.board.tasks.count, before + 1)
        XCTAssertEqual(store.board.tasks.last?.personal, false)
        XCTAssertEqual(store.board.tasks.last?.owner, "Mikko")
    }

    func testWhatWasSaidIsTakenApartOnTheIPhone() throws {
        let store = NestStore(ephemeral: true)
        let lists = SpokenActions.lists(store)
        let groceries = try XCTUnwrap(lists.first { $0.kind == .groceries })
        let found = SharedFinder.spoken(
            "We're out of milk and eggs. Remember that the gate code is 4512. We need to call the plumber by 8.1.2027. Buy a gift for Ella.",
            me: "Anna", lists: lists, now: now)
        XCTAssertEqual(found.map(\.title), ["Milk", "Eggs", "The gate code is 4512", "Call the plumber", "Buy a gift for Ella"])
        XCTAssertEqual(found.map(\.kind), [.item(groceries.id), .item(groceries.id), .memory, .task, .task])
        XCTAssertEqual(found[3].date, at(2027, 1, 8))

        let count = store.board.tasks.count
        XCTAssertNil(store.approve(found, from: SharedItem(text: "x", spoken: true)).problem)
        XCTAssertEqual(store.board.tasks.count, count + 2)
        XCTAssertTrue(store.board.memories.contains { $0.text == "The gate code is 4512" && !$0.personal })
        XCTAssertTrue(try XCTUnwrap(store.board.lists[id: groceries.id]).items.contains { $0.title == "Milk" && !$0.checked })
    }

    func testLegacyPrivateRecordingCannotBeApprovedForTheHousehold() throws {
        let store = NestStore(ephemeral: true)
        let before = store.board
        let groceries = try XCTUnwrap(SpokenActions.lists(store).first)
        let item = SharedItem(text: "Buy chocolate", spoken: true, personal: true)
        let drafts = [
            SharedDraft(kind: .item(groceries.id), title: "Chocolate", owner: store.me),
            SharedDraft(kind: .memory, title: "Gift ideas", owner: store.me),
            SharedDraft(title: "Buy skis", owner: store.me),
            SharedDraft(kind: .event, title: "Surprise dinner", date: now, owner: store.me),
        ]
        let result = store.approve(drafts, from: item) { _ in XCTFail("No calendar write") }
        XCTAssertTrue(result.left.isEmpty)
        XCTAssertEqual(store.board, before)
    }

    func testStalePrivateListDestinationDoesNotBecomeAHouseholdTask() {
        let store = NestStore(ephemeral: true)
        let legacy = NestList(title: "Gift ideas", personal: true)
        store.board.lists.append(legacy)
        let before = store.board
        let draft = SharedDraft(kind: .item(legacy.id), title: "Skis", owner: store.me)
        let result = store.approve([draft], from: SharedItem(text: "Skis"))
        XCTAssertEqual(result.left, [draft])
        XCTAssertNotNil(result.problem)
        XCTAssertEqual(store.board, before)
    }

    func testARecordingCanAskForAnything() {
        func names(_ intake: ChatGPTClient.Intake) -> Set<String> { Set(intake.tools.compactMap { $0["name"] as? String }) }
        XCTAssertEqual(names(.spoken), names(.chat))
        XCTAssertTrue(names(.spoken).isSuperset(of: ["create_task", "update_task", "complete_task", "search_web"]))
        XCTAssertFalse(names(.capture).contains("search_web"))
        XCTAssertTrue(ChatGPTClient.Intake.spoken.instructions.contains("said this out loud"))
    }

    func testUndoingAReplyRevertsItsChangesAndKeepsBothMessages() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board
        let run = AgentRun(store: store)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        _ = run.perform("create_task", arguments: #"{"title":"Buy skis for Mikko"}"#)
        XCTAssertEqual(store.board.tasks.count, original.tasks.count + 1)
        let question = ChatLine(author: store.me, text: "Buy skis for Mikko")
        var answer = ChatLine(author: "Huushold", text: "Done.", assistant: true, replyTo: question.id)
        answer.actions = try XCTUnwrap(run.log())
        store.board.messages += [question, answer]
        store.undoActions(of: answer.id)
        XCTAssertEqual(store.board.tasks, original.tasks)
        answer.actions?.undone = true
        XCTAssertEqual(store.board.messages, original.messages + [question, answer])
        XCTAssertEqual(store.board.exchange(of: answer), [question, answer])
    }

    func testAIAnswersAreCheckedAgainstTheHousehold() throws {
        let store = NestStore(ephemeral: true)
        let json = """
            {"suggestions":[
            {"kind":"event","title":"Concert","start":"2027-01-15 17:30","end":"2027-01-15 19:00","location":"Gym","owner":"mikko","notes":""},
            {"kind":"event","title":"Gone","start":"2026-01-15 17:30","end":"","location":"","owner":"Stranger","notes":""},
            {"kind":"task","title":"  ","start":"","end":"","location":"","owner":"","notes":""}]}
            """
        let found = try SharedReader.decode(json, store: store, now: now)
        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(found[0].kind, .event)
        XCTAssertEqual(found[0].owner, store.partner)
        XCTAssertEqual(found[0].end, at(2027, 1, 15, 19))
        XCTAssertEqual(found[1].kind, .task)
        XCTAssertNil(found[1].date)
        XCTAssertEqual(found[1].owner, store.me)
        XCTAssertThrowsError(try SharedReader.decode("not json", store: store))
    }
}
