import XCTest

@testable import Huushold

/// Regression tests for the issues found in the December 2026 code review.
final class ReviewFixTests: XCTestCase {
    private let time = Date(timeIntervalSinceReferenceDate: 1_000)

    private func trip(_ items: [String]) -> Board {
        var board = Board()
        board.lists = [NestList(title: "Trip", items: items.map { ListItem(title: $0) })]
        return board
    }

    // MARK: Sync

    func testSameListInBothZonesKeepsPrivateCopyAndDeletesHouseholdCopy() throws {
        var board = trip(["Boots"])
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        board.lists[0].personal = true
        let moved = try BoardCodec.encode(board, previous: initial, now: time.addingTimeInterval(1))
        // The partner's offline rename brought the household copy back.
        let resurrected = initial.map { row -> SyncRow in
            var row = row
            row.modified = time.addingTimeInterval(5)
            return row
        }
        let rows = moved.filter(\.personal) + resurrected
        let decoded = try BoardCodec.decode(rows)
        XCTAssertEqual(decoded.lists.count, 1)
        XCTAssertTrue(decoded.lists[0].personal)
        let next = try BoardCodec.encode(decoded, previous: rows, now: time.addingTimeInterval(6))
        let household = next.filter { !$0.personal && $0.id != "home-settings" }
        XCTAssertFalse(household.isEmpty)
        XCTAssertTrue(household.allSatisfy { $0.payload == nil }, "The household copy should be deleted")
        XCTAssertNoThrow(try BoardCodec.decode(next))
    }

    func testUnreadableRowIsSkippedAndKept() throws {
        let board = trip(["Boots"])
        var rows = try BoardCodec.encode(board, previous: [], now: time)
        let future = SyncRow(id: "home-future-1", modified: time, personal: false, payload: Data("{\"v2\":1}".utf8))
        rows.append(future)
        let decoded = try BoardCodec.decode(rows)
        XCTAssertEqual(decoded.lists.first?.items.count, 1)
        let next = try BoardCodec.encode(decoded, previous: rows, now: time.addingTimeInterval(1))
        XCTAssertEqual(next.first { $0.id == future.id }, future)
    }

    func testEntriesArrivingBeforeTheirListAreNotDeleted() throws {
        let partner = trip(["Socks", "Scarf"])
        let partnerRows = try BoardCodec.encode(partner, previous: [], now: time)
        let entriesOnly = partnerRows.filter { $0.id.hasPrefix("home-entry-") }
        let mine = try BoardCodec.encode(Board(), previous: [], now: time)
        let received = mine + entriesOnly
        let decoded = try BoardCodec.decode(received)
        XCTAssertTrue(decoded.lists.isEmpty)
        let next = try BoardCodec.encode(decoded, previous: received, now: time.addingTimeInterval(1))
        let kept = next.filter { $0.id.hasPrefix("home-entry-") }
        XCTAssertEqual(kept.count, 2)
        XCTAssertTrue(kept.allSatisfy { $0.payload != nil })
    }

    func testEntriesOfADeletedListAreDeleted() throws {
        var board = trip(["Socks"])
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        board.lists = []
        let next = try BoardCodec.encode(board, previous: initial, now: time.addingTimeInterval(1))
        XCTAssertTrue(next.filter { $0.id.hasPrefix("home-entry-") }.allSatisfy { $0.payload == nil })
    }

    func testUncheckSurvivesPartnerReorder() throws {
        var board = trip(["Boots"])
        board.lists[0].items[0].checked = true
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        let bootsID = board.lists[0].items[0].id
        let entry = { (rows: [SyncRow]) in try XCTUnwrap(rows.first { $0.id.hasSuffix(bootsID.uuidString) }) }

        var mine = board
        mine.lists[0].items[0].checked = false
        let local = try entry(BoardCodec.encode(mine, previous: initial, now: time.addingTimeInterval(1)))

        var partner = board
        partner.lists[0].items.insert(ListItem(title: "Hat"), at: 0)  // Boots keeps its sort key
        let remote = try entry(BoardCodec.encode(partner, previous: initial, now: time.addingTimeInterval(3)))

        let merged = try BoardCodec.resolve(local, against: remote)
        let piece = try JSONDecoder().decode(BoardCodec.Piece.self, from: try XCTUnwrap(merged.payload))
        guard case .item(_, let item, let position, _) = piece else { return XCTFail("Not an entry") }
        XCTAssertFalse(item.checked, "The uncheck should stand")
        XCTAssertEqual(position, 1, "Boots keeps its sort key")
    }

    // MARK: Dates

    func testNextYearCopyRecalculatesDecemberAndJanuaryWeekdays() {
        XCTAssertEqual(ListPlanning.redated("Thu 24 Dec", year: 2027), "Fri 24 Dec")
        XCTAssertEqual(ListPlanning.redated("Fri 1 Jan", year: 2027), "Sat 1 Jan")
        XCTAssertEqual(ListPlanning.redated("Thursday 24 December", year: 2027), "Friday 24 December")
        XCTAssertEqual(ListPlanning.redated("Christmas 2026", year: 2027), "Christmas 2027")
        XCTAssertEqual(ListPlanning.redated("Fri 1 Jan 2027", year: 2027), "Sat 1 Jan 2028")
        XCTAssertEqual(ListPlanning.redated("Wed 23 Dec – Thu 24 Dec", year: 2027), "Thu 23 Dec – Fri 24 Dec")
    }

    func testDatesWithUnusualSpacesDoNotCrash() {
        XCTAssertEqual(ListPlanning.redated("Thu\u{00A0}24\u{00A0}Dec", year: 2027), "Fri 24 Dec")
        XCTAssertEqual(ListPlanning.redated("Thu\t24 Dec", year: 2027), "Fri 24 Dec")
        XCTAssertEqual(ListPlanning.redated("Wed 9 Sept", year: 2027), "Thu 9 Sep")
        // 29 Feb has no date in 2027: left as it is rather than given a wrong weekday.
        XCTAssertEqual(ListPlanning.redated("Mon 29 Feb", year: 2027), "Mon 29 Feb")
    }

    // MARK: Tasks

    @MainActor
    func testReopeningUnticksOnlyStepsTheCompletionTicked() {
        let store = NestStore(ephemeral: true)
        var task = NestTask(title: "Book dentist", owner: store.me)
        task.steps = [WorkStep(title: "Find number", owner: store.me, done: true), WorkStep(title: "Call", owner: store.me)]
        store.board.tasks.append(task)
        store.complete(task)
        XCTAssertTrue(store.board.tasks[id: task.id]?.steps.allSatisfy(\.done) == true)
        store.reopen(task.id)
        let reopened = store.board.tasks[id: task.id]
        XCTAssertNil(reopened?.completed)
        XCTAssertEqual(reopened?.steps.map(\.done), [true, false])
    }

    // MARK: ChatGPT

    @MainActor
    func testModelCatalogAcceptsTheChatGPTShape() throws {
        let catalog = try JSONDecoder().decode(
            ChatGPTClient.Catalog.self,
            from: Data(#"{"models":[{"slug":"hidden","visibility":"hide"},{"slug":"gpt-x","visibility":"list"}]}"#.utf8))
        XCTAssertEqual(catalog.choice, "gpt-x")
    }

    @MainActor
    func testModelCatalogAcceptsTheStandardShape() throws {
        let catalog = try JSONDecoder().decode(
            ChatGPTClient.Catalog.self, from: Data(#"{"object":"list","data":[{"id":"gpt-x"}]}"#.utf8))
        XCTAssertNil(catalog.choice, "Without a configured model there is no safe choice")
    }

    func testOmittedScopeIsNotReadAsARefusal() throws {
        let tokens = try JSONDecoder().decode(
            OpenAIIdentity.Tokens.self, from: Data(#"{"access_token":"a","refresh_token":"r"}"#.utf8))
        XCTAssertNotEqual(tokens.planGranted, false)
    }
}
