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
        let result = store.approve(drafts, from: item, personal: false) { events.append($0) }
        XCTAssertTrue(result.left.isEmpty)
        XCTAssertEqual(store.board.tasks.count, before + 1)
        let task = try XCTUnwrap(store.board.tasks.last)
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
        let result = store.approve(drafts, from: SharedItem(text: "x"), personal: true) { _ in throw CocoaError(.fileNoSuchFile) }
        XCTAssertEqual(result.left.map(\.title), ["Concert"])
        XCTAssertNotNil(result.problem)
        XCTAssertEqual(store.board.tasks.count, before + 1)
        XCTAssertEqual(store.board.tasks.last?.personal, true)
        XCTAssertEqual(store.board.tasks.last?.owner, store.me)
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
        XCTAssertNil(store.approve(found, from: SharedItem(text: "x", spoken: true), personal: false).problem)
        XCTAssertEqual(store.board.tasks.count, count + 2)
        XCTAssertTrue(store.board.memories.contains { $0.text == "The gate code is 4512" && !$0.personal })
        XCTAssertTrue(try XCTUnwrap(store.board.lists[id: groceries.id]).items.contains { $0.title == "Milk" && !$0.checked })
    }

    func testAPrivateRecordingStaysOutOfSharedNotes() throws {
        let store = NestStore(ephemeral: true)
        let before = store.board.lists
        let found = SharedFinder.spoken("Buy chocolate. Remember that Mikko wants skis", me: "Anna", lists: SpokenActions.lists(store), now: now)
        _ = store.approve(found, from: SharedItem(text: "x", spoken: true), personal: true)
        XCTAssertEqual(store.board.lists, before)
        XCTAssertEqual(store.board.tasks.last?.title, "Chocolate")
        XCTAssertEqual(store.board.tasks.last?.personal, true)
        XCTAssertEqual(store.board.memories.last?.personal, true)
    }

    func testAIAnswersAboutARecordingFindTheirNote() throws {
        let store = NestStore(ephemeral: true)
        let trip = try XCTUnwrap(SpokenActions.lists(store).first { $0.title == "Lapland trip" })
        let groceries = try XCTUnwrap(SpokenActions.lists(store).first { $0.kind == .groceries })
        func entry(_ kind: String, _ title: String, _ note: String) -> String {
            #"{"kind":"\#(kind)","title":"\#(title)","start":"","end":"","location":"","owner":"","notes":"","note":"\#(note)"}"#
        }
        let json = #"{"suggestions":["# + [
            entry("item", "Mittens", "lapland trip"), entry("item", "Milk", "Unknown"), entry("memory", "Size 28", ""), entry("event", "No day", ""),
        ].joined(separator: ",") + "]}"
        let found = try SharedReader.decode(json, store: store, now: now)
        XCTAssertEqual(found.map(\.kind), [.item(trip.id), .item(groceries.id), .memory, .task])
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
