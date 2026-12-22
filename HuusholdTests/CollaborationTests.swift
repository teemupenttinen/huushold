import XCTest

@testable import Huushold

/// Field-level merge for every record, stable list order and the change history.
final class CollaborationTests: XCTestCase {
    private let time = Date(timeIntervalSinceReferenceDate: 1_000)

    private func row(_ rows: [SyncRow], _ prefix: String) throws -> SyncRow {
        try XCTUnwrap(rows.first { $0.id.hasPrefix(prefix) })
    }

    private func wire(_ row: SyncRow) throws -> SyncRow {
        try PropertyListDecoder().decode(SyncRow.self, from: PropertyListEncoder().encode(row))
    }

    // MARK: Field merge

    func testTaskEditsToDifferentFieldsBothStand() throws {
        var board = Board()
        board.tasks = [NestTask(title: "Book dentist", owner: "Anna")]
        let initial = try BoardCodec.encode(board, previous: [], now: time)

        var anna = board
        anna.tasks[0].due = Date(timeIntervalSinceReferenceDate: 50_000)
        let mine = try row(BoardCodec.encode(anna, previous: initial, now: time.addingTimeInterval(1)), "home-task-")

        var mikko = board
        mikko.tasks[0].title = "Book dentist for Ella"
        let theirs = try row(BoardCodec.encode(mikko, previous: initial, now: time.addingTimeInterval(2)), "home-task-")

        let merged = try BoardCodec.resolve(mine, against: wire(theirs))
        let task = try XCTUnwrap(BoardCodec.decode(initial.map { $0.id == merged.id ? merged : $0 }).tasks.first)
        XCTAssertEqual(task.title, "Book dentist for Ella")
        XCTAssertEqual(task.due, Date(timeIntervalSinceReferenceDate: 50_000))
    }

    func testSameFieldEditedTwiceKeepsTheNewer() throws {
        var board = Board()
        board.tasks = [NestTask(title: "Tires", owner: "Anna")]
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        var anna = board
        anna.tasks[0].title = "Winter tires"
        let mine = try row(BoardCodec.encode(anna, previous: initial, now: time.addingTimeInterval(1)), "home-task-")
        var mikko = board
        mikko.tasks[0].title = "Swap tires"
        let theirs = try row(BoardCodec.encode(mikko, previous: initial, now: time.addingTimeInterval(2)), "home-task-")
        let merged = try BoardCodec.resolve(mine, against: wire(theirs))
        XCTAssertEqual(try BoardCodec.decode(initial.map { $0.id == merged.id ? merged : $0 }).tasks.first?.title, "Swap tires")
    }

    func testStepsMergeByID() throws {
        var board = Board()
        var task = NestTask(title: "Trip", owner: "Anna")
        task.steps = [WorkStep(title: "Book hotel", owner: "Anna"), WorkStep(title: "Pack", owner: "Mikko")]
        board.tasks = [task]
        let initial = try BoardCodec.encode(board, previous: [], now: time)

        var anna = board
        anna.tasks[0].steps[0].done = true
        let mine = try row(BoardCodec.encode(anna, previous: initial, now: time.addingTimeInterval(1)), "home-task-")

        var mikko = board
        mikko.tasks[0].steps.append(WorkStep(title: "Buy snacks", owner: "Mikko"))
        mikko.tasks[0].steps.remove(at: 1)
        let theirs = try row(BoardCodec.encode(mikko, previous: initial, now: time.addingTimeInterval(2)), "home-task-")

        let merged = try BoardCodec.resolve(mine, against: wire(theirs))
        let steps = try XCTUnwrap(BoardCodec.decode(initial.map { $0.id == merged.id ? merged : $0 }).tasks.first?.steps)
        XCTAssertEqual(steps.map(\.title), ["Book hotel", "Buy snacks"])
        XCTAssertEqual(steps.first?.done, true)
    }

    func testCommentsFromBothPartnersAreKept() throws {
        var board = Board()
        board.tasks = [NestTask(title: "Daycare meeting", owner: "Anna")]
        let initial = try BoardCodec.encode(board, previous: [], now: time)

        var anna = board
        anna.tasks[0].comments = [TaskComment(author: "Anna", text: "I emailed them", created: time.addingTimeInterval(1))]
        let mine = try row(BoardCodec.encode(anna, previous: initial, now: time.addingTimeInterval(1)), "home-task-")

        var mikko = board
        mikko.tasks[0].comments = [TaskComment(author: "Mikko", text: "Tuesday works", created: time.addingTimeInterval(2))]
        let theirs = try row(BoardCodec.encode(mikko, previous: initial, now: time.addingTimeInterval(2)), "home-task-")

        let merged = try BoardCodec.resolve(mine, against: wire(theirs))
        let task = try XCTUnwrap(BoardCodec.decode(initial.map { $0.id == merged.id ? merged : $0 }).tasks.first)
        XCTAssertEqual(task.thread.map(\.text), ["I emailed them", "Tuesday works"])
    }

    func testTaskSavedBeforeCommentsStillLoads() throws {
        let json = #"{"id":"\#(UUID())","title":"Old task","owner":"Anna","personal":false,"area":"Household","notes":"","steps":[],"created":0,"repeatDays":0}"#
        let task = try JSONDecoder().decode(NestTask.self, from: Data(json.utf8))
        XCTAssertTrue(task.thread.isEmpty)
    }

    // MARK: Stable order

    func testMovingOneItemRewritesOnlyThatItem() throws {
        var board = Board()
        board.lists = [NestList(title: "Groceries", items: ["Milk", "Eggs", "Bread", "Coffee"].map { ListItem(title: $0) })]
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        board.lists[0].items.move(fromOffsets: [3], toOffset: 0)  // Coffee to the top
        let moved = try BoardCodec.encode(board, previous: initial, now: time.addingTimeInterval(1))
        let changed = moved.filter { row in initial.first { $0.id == row.id } != row }
        XCTAssertEqual(changed.count, 1)
        XCTAssertEqual(try BoardCodec.decode(moved).lists.first?.items.map(\.title), ["Coffee", "Milk", "Eggs", "Bread"])
    }

    func testInsertingAnItemAddsOneRecord() throws {
        var board = Board()
        board.lists = [NestList(title: "Trip", items: ["Socks", "Hat"].map { ListItem(title: $0) })]
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        board.lists[0].items.insert(ListItem(title: "Scarf"), at: 1)
        let next = try BoardCodec.encode(board, previous: initial, now: time.addingTimeInterval(1))
        let changed = next.filter { row in initial.first { $0.id == row.id } != row }
        XCTAssertEqual(changed.count, 1)
        XCTAssertEqual(try BoardCodec.decode(next).lists.first?.items.map(\.title), ["Socks", "Scarf", "Hat"])
    }

    func testConcurrentMoveAndTickOfDifferentItemsBothStand() throws {
        var board = Board()
        board.lists = [NestList(title: "Trip", items: ["Socks", "Hat", "Boots"].map { ListItem(title: $0) })]
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        var anna = board
        anna.lists[0].items.move(fromOffsets: [2], toOffset: 0)
        let annaRows = try BoardCodec.encode(anna, previous: initial, now: time.addingTimeInterval(1))
        var mikko = board
        mikko.lists[0].items[1].checked = true
        let mikkoRows = try BoardCodec.encode(mikko, previous: initial, now: time.addingTimeInterval(2))
        // Each side changed a different record, so taking every changed row combines them.
        var combined = Dictionary(uniqueKeysWithValues: initial.map { ($0.id, $0) })
        for row in annaRows + mikkoRows where initial.first(where: { $0.id == row.id }) != row { combined[row.id] = row }
        let items = try XCTUnwrap(BoardCodec.decode(Array(combined.values)).lists.first?.items)
        XCTAssertEqual(items.map(\.title), ["Boots", "Socks", "Hat"])
        XCTAssertEqual(items.first { $0.title == "Hat" }?.checked, true)
    }

    func testStableOrderKeys() {
        XCTAssertEqual(StableOrder.keys(for: [nil, nil, nil]), [1, 2, 3])
        XCTAssertEqual(StableOrder.keys(for: [1, 2, nil]), [1, 2, 3])
        XCTAssertEqual(StableOrder.keys(for: [1, nil, 2]), [1, 1.5, 2])
        XCTAssertEqual(StableOrder.keys(for: [3, 1, 2]), [0, 1, 2])  // only the moved item changes
        // Keys too close together to split: the whole list is renumbered.
        XCTAssertEqual(StableOrder.keys(for: [1, nil, 1 + 1e-12]), [1, 2, 3])
    }

    func testPositionsFromEarlierBuildsStillDecode() throws {
        let list = UUID()
        let item = ListItem(title: "Milk")
        let json = """
            {"item":{"_0":"\(list.uuidString)","_1":{"checked":false,"checkedToBottom":true,"detail":"","id":"\(item.id.uuidString)","section":"","source":"","title":"Milk"},"_2":3,"_3":false}}
            """
        let piece = try JSONDecoder().decode(BoardCodec.Piece.self, from: Data(json.utf8))
        guard case .item(_, _, let position, _) = piece else { return XCTFail("Not an entry") }
        XCTAssertEqual(position, 3)
    }

    // MARK: History

    func testEditsBecomeHistoryAndQuickEditsCombine() throws {
        var board = Board()
        board.tasks = [NestTask(title: "Tires", owner: "Anna")]
        let first = try BoardCodec.encode(board, previous: [], now: time)
        board.history = History.record(from: [], to: first, board: board, author: "Anna", now: time)
        XCTAssertEqual(board.history.first?.summary, "added the task “Tires”")

        var rows = try BoardCodec.encode(board, previous: first, now: time)
        board.tasks[0].title = "Winter tires"
        var next = try BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(5))
        board.history = History.record(from: rows, to: next, board: board, author: "Anna", now: time.addingTimeInterval(5))
        XCTAssertEqual(board.history.count, 1, "An edit right after adding belongs to the same entry")

        rows = try BoardCodec.encode(board, previous: next, now: time.addingTimeInterval(5))
        board.tasks[0].completed = time.addingTimeInterval(600)
        next = try BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(600))
        board.history = History.record(from: rows, to: next, board: board, author: "Mikko", now: time.addingTimeInterval(600))
        XCTAssertEqual(board.history.count, 2)
        XCTAssertEqual(board.history.first?.summary, "completed “Winter tires”")
        XCTAssertEqual(board.history.first?.author, "Mikko")
    }

    func testRestoreBringsBackTheEarlierVersion() throws {
        var board = Board()
        board.tasks = [NestTask(title: "Tires", owner: "Anna")]
        let rows = try BoardCodec.encode(board, previous: [], now: time)
        board.tasks[0].title = "Something else"
        let next = try BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(1))
        board.history = History.record(from: rows, to: next, board: board, author: "Mikko", now: time)
        let entry = try XCTUnwrap(board.history.first)
        XCTAssertTrue(History.restore(entry, in: &board))
        XCTAssertEqual(board.tasks.first?.title, "Tires")
    }

    func testDeletedListIsOneEntryAndRestoresWithItsItems() throws {
        var board = Board()
        board.lists = [NestList(title: "Trip", items: ["Socks", "Hat"].map { ListItem(title: $0) })]
        let rows = try BoardCodec.encode(board, previous: [], now: time)
        board.lists = []
        let next = try BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(1))
        board.history = History.record(from: rows, to: next, board: board, author: "Anna", now: time)
        XCTAssertEqual(board.history.count, 1)
        XCTAssertEqual(board.history.first?.summary, "deleted the list “Trip”")
        XCTAssertTrue(History.restore(try XCTUnwrap(board.history.first), in: &board))
        XCTAssertEqual(board.lists.first?.items.map(\.title), ["Socks", "Hat"])
    }

    func testHistoryIgnoresChatAndPrivateStaysPrivate() throws {
        var board = Board()
        board.messages = [ChatLine(author: "Anna", text: "Hi", personal: false)]
        board.lists = [NestList(title: "Gift ideas", personal: true)]
        let rows = try BoardCodec.encode(board, previous: [], now: time)
        let history = History.record(from: [], to: rows, board: board, author: "Anna", now: time)
        XCTAssertFalse(history.contains { $0.record.contains("-chat-") })
        let gift = try XCTUnwrap(history.first { $0.record.contains("-list-") })
        XCTAssertTrue(gift.personal)
        board.history = history
        let synced = try BoardCodec.encode(board, previous: rows, now: time)
        XCTAssertTrue(try row(synced, "private-history-").personal)
    }
}
