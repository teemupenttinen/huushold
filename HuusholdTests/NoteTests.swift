import XCTest

@testable import Huushold

@MainActor
final class NoteTests: XCTestCase {
    private func note() -> NestList {
        NestList(
            title: "Cabin", items: [
                .text("Key is under the mat.\nCall Pekka first."), ListItem(title: "Towels", checked: true),
                ListItem(title: "Firewood"), .table(NestTable([["Who", "Bed"], ["Anna", "Upstairs"]])),
            ])
    }

    func testOnlyChecklistEntriesCount() {
        let list = note()
        XCTAssertEqual(list.remaining, 1)
        XCTAssertEqual(list.listSubtitle, "1 of 2")
        XCTAssertEqual(NestList(title: "Ideas", items: [.text("Sauna")]).listSubtitle, "")
        XCTAssertTrue(list.items[3].contains("upstairs"), "search looks inside tables")
    }

    func testANoteSurvivesStorageAndOlderEntriesStillLoad() throws {
        var board = Board.fresh("Anna", "Mikko")
        board.lists = [note()]
        let rows = try BoardCodec.encode(board, previous: [])
        XCTAssertEqual(try BoardCodec.decode(rows).lists.first?.items, board.lists[0].items)
        let old = Data(#"{"id":"\#(UUID().uuidString)","title":"Milk","section":"","detail":"","checked":false,"source":""}"#.utf8)
        XCTAssertTrue(try JSONDecoder().decode(ListItem.self, from: old).isCheck)
    }

    func testArchivingAndDeletingCanBeUndone() throws {
        let store = NestStore(ephemeral: true)
        let note = try XCTUnwrap(store.board.lists.first { note in store.board.lists.contains { $0.linkedID == note.id } })
        let before = store.board.lists
        store.board.lists[id: note.id]?.pinned = true
        store.archive(note.id)
        XCTAssertFalse(store.board.openLists.contains { $0.id == note.id })
        XCTAssertEqual(store.board.archivedLists.map(\.id), [note.id])
        XCTAssertFalse(SpokenActions.lists(store).contains { $0.id == note.id })
        XCTAssertTrue(store.board.history.contains { $0.summary.hasPrefix("archived the note") })
        XCTAssertEqual(try BoardCodec.decode(BoardCodec.encode(store.board, previous: [])).archivedLists.map(\.id), [note.id])
        store.undoRemovedNote()
        XCTAssertTrue(store.board.archivedLists.isEmpty)
        XCTAssertEqual(store.board.lists[id: note.id]?.pinned, true)

        store.board.lists = before
        store.deleteNote(note.id)
        XCTAssertNil(store.board.lists[id: note.id])
        XCTAssertFalse(store.board.lists.contains { $0.linkedID == note.id })
        store.undoRemovedNote()
        XCTAssertEqual(store.board.lists, before, "The note is back in its place, with its links")
        store.undoRemovedNote()
        XCTAssertEqual(store.board.lists, before)
    }

    func testADeletedTaskCanBePutBack() throws {
        let store = NestStore(ephemeral: true)
        let before = store.board.tasks
        let task = try XCTUnwrap(before.dropFirst().first)
        store.deleteTask(task.id)
        XCTAssertNil(store.board.tasks[id: task.id])
        XCTAssertEqual(store.board.tasks.count, before.count - 1)
        store.undoRemovedTask()
        XCTAssertEqual(store.board.tasks, before, "The task is back in its place")
        store.undoRemovedTask()
        XCTAssertEqual(store.board.tasks, before)
    }

    func testAskArchivesANoteAndPutsItBack() throws {
        let store = NestStore(ephemeral: true)
        let note = try XCTUnwrap(store.board.lists.first { !$0.personal && $0.linkedID == nil })
        let run = AgentRun(store: store, personal: false)
        let ref = try XCTUnwrap(run.ref(for: AgentLog.Link(kind: .list, id: note.id)))
        XCTAssertEqual(run.perform("update_list", arguments: #"{"list":"\#(ref)","archived":true}"#), "Updated.")
        XCTAssertEqual(run.lines, ["Archived “\(note.title)”"])
        XCTAssertNotNil(store.board.lists[id: note.id]?.archived)
        XCTAssertTrue(run.perform("add_items", arguments: #"{"list":"\#(ref)","items":[{"title":"Tacos"}]}"#).contains("archived"))
        XCTAssertEqual(run.perform("update_list", arguments: #"{"list":"\#(ref)","archived":false}"#), "Updated.")
        XCTAssertEqual(store.board.lists[id: note.id], note)
    }

    func testTwoPeopleFillingDifferentCellsBothKeepTheirs() throws {
        var board = Board.fresh("Anna", "Mikko")
        board.lists = [note()]
        let table = board.lists[0].items[3]
        let grid = try XCTUnwrap(table.table)
        let key = "home-entry-\(board.lists[0].id)-\(table.id)"
        let start = try BoardCodec.encode(board, previous: []).map { row in
            var row = row
            row.cloud = Data([1])
            row.itemBase = row.payload
            return row
        }
        func edited(_ later: TimeInterval, _ change: (inout NestTable) -> Void) throws -> SyncRow {
            var copy = board
            change(&copy.lists[0].items[3].table!)
            return try XCTUnwrap(BoardCodec.encode(copy, previous: start, now: .now.addingTimeInterval(later)).first { $0.id == key })
        }
        let mine = try edited(1) { $0[grid.rows[0].id, grid.columns[1].id] = "Room" }
        let theirs = try edited(2) {
            $0[grid.rows[1].id, grid.columns[0].id] = "Anna and Ella"
            $0.addRow()
        }
        let (row, clash) = try BoardCodec.merged(mine, against: theirs)
        XCTAssertNil(clash)
        guard case .item(_, let merged, _, _)? = History.decode(row.payload) else { return XCTFail() }
        XCTAssertEqual(merged.table?.texts, [["Who", "Room"], ["Anna and Ella", "Upstairs"], ["", ""]])
    }

    func testTableRowsAndColumns() throws {
        var table = NestTable([["A", "B"], ["1"]])
        XCTAssertEqual(table.texts, [["A", "B"], ["1", ""]])
        let first = table.rows[0].id
        table.addColumn(at: 1)
        table.addRow(at: 1)
        XCTAssertEqual(table.texts, [["A", "", "B"], ["", "", ""], ["1", "", ""]])
        XCTAssertTrue(table.isBlank(table.rows[1]))
        table.remove(row: table.rows[1].id)
        table.remove(column: table.columns[0].id)
        XCTAssertEqual(table.texts, [["", "B"], ["", ""]])
        table.replace(with: [["X"]])
        XCTAssertEqual(table.texts, [["X"]])
        XCTAssertEqual(table.rows[0].id, first, "rows keep their identity")
        table.remove(row: first)
        table.remove(column: table.columns[0].id)
        XCTAssertEqual(table.texts, [["X"]], "the last row and column stay")
    }

    func testTheAssistantWritesTextAndTables() throws {
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store, personal: false)
        let result = run.perform(
            "create_list",
            arguments: #"{"title":"Skis","items":[{"title":"Measured in the shop","style":"text"},{"title":"","table":[["Who","Size"],["Ella",128]]},{"title":"Book the rental"}]}"#)
        XCTAssertTrue(result.hasPrefix("Created l"), result)
        let list = try XCTUnwrap(store.board.lists.first { $0.title == "Skis" })
        XCTAssertEqual(list.items[0].style, .text)
        XCTAssertEqual(list.items[1].table?.texts, [["Who", "Size"], ["Ella", "128"]])
        XCTAssertTrue(list.items[2].isCheck)
        XCTAssertEqual(run.lines, ["Created note “Skis” with 1 item"])

        let context = run.context(question: "", attachedList: nil, attachedTask: nil)
        XCTAssertTrue(context.contains("text: Measured in the shop"))
        XCTAssertTrue(context.contains("| Ella | 128 |"))
        let line = try XCTUnwrap(context.split(separator: "\n").first { $0.hasSuffix(" table") && $0.contains("l") })
        let ref = line.trimmingCharacters(in: .whitespaces).split(separator: " ")[0]
        XCTAssertEqual(
            run.perform("update_items", arguments: #"{"changes":[{"item":"\#(ref)","table":[["Who","Size"],["Ella","130"],["Anna","165"]]}]}"#).prefix(5), "Updat")
        XCTAssertEqual(store.board.lists[id: list.id]?.items[1].table?.texts.last, ["Anna", "165"])
        XCTAssertEqual(store.board.lists[id: list.id]?.items[1].table?.rows[1].id, list.items[1].table?.rows[1].id)
    }

    // MARK: Replies

    func testRefsInAReplyBecomeRowsAndLinks() throws {
        // The sample events show only while no real calendar is picked on this simulator.
        let picked = CalendarFeed.shared.selected
        CalendarFeed.shared.selected = []
        defer { CalendarFeed.shared.selected = picked }
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store, personal: false)
        let context = run.context(question: "", attachedList: nil, attachedTask: nil)
        func ref(_ title: String) throws -> String {
            let line = try XCTUnwrap(context.split(separator: "\n").first { $0.contains(title) })
            return String(line.trimmingCharacters(in: .whitespaces).split(separator: " ")[0])
        }
        let task = try XCTUnwrap(store.board.tasks.first)
        let reply = run.linked(
            "Here you go:\n\n### Today\n- [[\(try ref("Dentist"))]]\n[[\(try ref("“\(task.title)”"))]]\n\nStart with [[\(try ref("“Groceries”"))]]. [[x99]]")
        let blocks = ReplyBlock.parse(reply)
        XCTAssertEqual(blocks.count, 5, reply)
        XCTAssertEqual(blocks[0], .text("Here you go:"))
        XCTAssertEqual(blocks[1], .heading("Today"))
        guard case .card(.event(let event), let title) = blocks[2] else { return XCTFail(reply) }
        XCTAssertEqual(title, "Dentist")
        XCTAssertEqual(event.location, "Töölö dental clinic")
        XCTAssertEqual(event.members, ["Anna"])
        XCTAssertEqual(event.end.timeIntervalSince(event.start), 1800)
        XCTAssertEqual(blocks[3], .card(.record(.init(kind: .task, id: task.id)), title: task.title))
        guard case .text(let last) = blocks[4] else { return XCTFail(reply) }
        XCTAssertTrue(last.contains("[Groceries](huushold://list/"))
        XCTAssertFalse(last.contains("[["))
        XCTAssertTrue(reply.withoutReplyLinks.contains("Start with Groceries."))
        XCTAssertFalse(reply.withoutReplyLinks.contains("huushold://"))

        // A chat saved when the links had another scheme.
        let old = reply.replacingOccurrences(of: "huushold://", with: "earlier://")
        XCTAssertEqual(ReplyBlock.parse(old).dropFirst(3).first, blocks[3])
        XCTAssertFalse(old.withoutReplyLinks.contains("earlier://"))
    }

    func testTitlesWithBracketsStillLink() throws {
        let store = NestStore(ephemeral: true)
        let task = NestTask(title: "Fix [the] *big* (red) bike", owner: store.me)
        store.board.tasks.insert(task, at: 0)
        XCTAssertEqual(
            ReplyBlock.parse(ReplyLink.markdown(task.title, .init(kind: .task, id: task.id))),
            [.card(.record(.init(kind: .task, id: task.id)), title: task.title)])
        let event = DayEvent(id: "x", title: "Lunch (Liisa)", start: .now, end: .now, location: "Café (Kallio)")
        guard case .card(.event(let back), let title)? = ReplyBlock.parse(ReplyLink.markdown(event)).first else { return XCTFail() }
        XCTAssertEqual(title, "Lunch (Liisa)")
        XCTAssertEqual(back.location, "Café (Kallio)")
    }

    func testPlainRepliesKeepTheirLines() {
        XCTAssertEqual(
            ReplyBlock.parse("2 left on Groceries\n• Milk\n- Eggs\n1. First\n\n| Who | Size |\n|---|:-:|\n| Ella | 128 |\nDone"),
            [
                .text("2 left on Groceries"), .bullet("Milk", marker: "•"), .bullet("Eggs", marker: "•"),
                .bullet("First", marker: "1."), .table([["Who", "Size"], ["Ella", "128"]]), .text("Done"),
            ])
    }

    func testEventCommentsStayInHuusholdAndFindTheirEventOnBothPhones() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let mine = DayEvent(id: "a|1", eventID: "a", title: "Muskari", start: start, end: start.addingTimeInterval(2700), uid: "UID-1|1800000000")
        var board = Board()
        board.eventComments = [EventComment(event: mine.commentKeys, comment: TaskComment(author: "Anna", text: "Bring socks", created: start))]
        let rows = try BoardCodec.encode(board, previous: [], now: start)
        board = try BoardCodec.decode(rows)
        XCTAssertEqual(board.comments(on: mine).map(\.text), ["Bring socks"])
        XCTAssertFalse(rows.contains { String(decoding: $0.payload ?? Data(), as: UTF8.self).contains("Muskari") }, "the event's name isn't shared")

        // The partner's phone knows it by other local ids. Moving or renaming it keeps the comments.
        var theirs = mine
        theirs.id = "b|1"
        theirs.eventID = "b"
        theirs.title = "Muskari (Tapiola)"
        theirs.start = start.addingTimeInterval(1800)
        XCTAssertEqual(board.comments(on: theirs).count, 1)
        // Another name for the event in their calendar: the title and time still find it.
        var other = mine
        other.uid = "exchange-77"
        XCTAssertEqual(board.comments(on: other).count, 1)
        // Next week's class has its own comments.
        var next = mine
        next.uid = "UID-1|1800604800"
        next.start = start.addingTimeInterval(604_800)
        XCTAssertEqual(board.comments(on: next).count, 0)
        XCTAssertTrue(History.record(from: [], to: rows, board: board, author: "Anna").allSatisfy { !$0.record.contains("comment") })
    }
}
