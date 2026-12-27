import XCTest

@testable import Huushold

final class BoardTests: XCTestCase {
    func testHouseholdOnlyPreservesLegacyRowsWithoutPublishingThem() throws {
        let board = Board.example()
        let household = try BoardCodec.encode(board, previous: [])
        XCTAssertTrue(household.allSatisfy(\.isHousehold))
        let list = NestList(title: "Private note", personal: true)
        let task = NestTask(title: "Private task", owner: "Anna", personal: true)
        let legacy = try [
            BoardCodec.Piece.task(task), .list(list), .item(list.id, ListItem(title: "Private item"), 0, true),
            .memory(Memory(text: "Private memory", personal: true)),
            .message(ChatLine(author: "Anna", text: "Private question", personal: true, taskID: task.id)),
            .date(KeyDate(title: "Private date", kind: .other, day: "2027-01-01", personal: true)),
            .history(HistoryEntry(at: .now, author: "Anna", record: "private-task-\(task.id)", kind: .added,
                                  summary: "Private history", before: nil, after: nil, personal: true)),
        ].map { try SyncRow.legacy($0) }
        let mixed = household + legacy
        var opened = try BoardCodec.decode(mixed)
        XCTAssertEqual(opened, try BoardCodec.decode(household))
        opened.messages.append(ChatLine(author: "Anna", text: "Hello"))
        let saved = try BoardCodec.encode(opened, previous: mixed)
        XCTAssertEqual(saved.filter(\.personal), legacy)
        XCTAssertEqual(try BoardCodec.decode(saved).messages.map(\.text), ["Hello"])
        XCTAssertTrue(History.record(from: mixed, to: saved, board: opened, author: "Anna").isEmpty)
        let (copy, copiedRows) = try BoardCodec.ownCopy(of: saved, me: "Mikko", partner: "Anna")
        XCTAssertEqual(copy.messages, opened.messages)
        XCTAssertEqual(copiedRows.filter(\.personal), legacy)
    }

    func testNotesImportAndGroceryQuantities() {
        let entries = ListPlanning.parse("Gifts:\n☐ Wrap a gift\n☑ Find bows\n- [x] Day\n• Games", kind: .checklist)
        XCTAssertEqual(entries.map(\.checked), [false, true, true, false])
        XCTAssertTrue(entries.allSatisfy { $0.section == "Gifts" })
        let foods = ListPlanning.parse("Milk\nMilk 2x\nMILK\nCoffee beans", kind: .groceries)
        XCTAssertEqual(foods.count, 2)
        XCTAssertEqual(foods[0].detail, "4×")
        let days = ListPlanning.parse(
            "Thursday 24 Dec\n10:00 Eat porridge\nFriday 25 Dec\n12:00 Open presents\nSauna", kind: .schedule)
        XCTAssertEqual(days[1].detail, "12:00")
        XCTAssertEqual(days.last?.section, "Friday 25 Dec")
    }

    func testCopyRemapsLinkedNotesAndItems() throws {
        let board = Board.example()
        let list = try XCTUnwrap(board.lists.first { $0.title == "Christmas 2026" })
        var schedule = try XCTUnwrap(board.lists.first { $0.id == list.linkedID })
        schedule.items[1].linkedItemID = list.items[2].id
        let rows = Set((list.items + schedule.items).map(\.id))
        let copies = ListPlanning.copies(of: [list, schedule], keeping: rows, title: "Christmas 2027")
        XCTAssertEqual(copies[0].title, "Christmas 2027")
        XCTAssertEqual(copies[0].linkedID, copies[1].id)
        XCTAssertTrue(copies[0].items.allSatisfy { !$0.checked && !rows.contains($0.id) })
        XCTAssertEqual(copies[1].items[1].linkedItemID, copies[0].items[2].id)
        XCTAssertEqual(copies[0].items[2].detail, list.items[2].detail)
    }

    func testSharedContextNeverContainsPrivateRows() throws {
        var board = Board.example()
        let secret = "Secret surprise"
        board.lists.append(NestList(title: secret, personal: true, items: [ListItem(title: secret)]))
        board.memories.append(Memory(text: secret, personal: true))
        board.tasks.append(NestTask(title: secret, owner: "Anna", personal: true))
        board.messages.append(ChatLine(author: "Anna", text: secret, personal: true))
        let scope = AskScope(board: board, context: ChatContext(list: board.lists.last?.id))
        XCTAssertNil(scope.list)
        XCTAssertFalse(scope.contextText(for: "secret tasks").contains(secret))
        let sharedRows = try BoardCodec.encode(board, previous: []).filter { !$0.personal }
        let shared = try BoardCodec.decode(sharedRows)
        XCTAssertEqual(shared, try BoardCodec.decode(BoardCodec.encode(scope.board, previous: [])))
    }

    func testPackingMemoryRequiresEnabledLists() throws {
        var board = Board.example()
        let hint = ListPlanning.repeatedItem(in: board.lists, memories: board.memories)
        XCTAssertTrue(hint?.text.contains("blanket") == true)
        board.lists[1].useForSuggestions = false
        XCTAssertNil(ListPlanning.repeatedItem(in: board.lists, memories: []))
        board.useSuggestions = false
        let scope = AskScope(board: board, context: ChatContext())
        XCTAssertTrue(scope.board.memories.isEmpty)
        XCTAssertTrue(scope.board.lists.isEmpty)
    }

    func testReviewAndUndoAreExplicitAndIdempotent() throws {
        var board = Board.example()
        let list = try XCTUnwrap(board.lists.first { $0.title == "Christmas 2026" })
        let id = try XCTUnwrap(list.linkedID)
        let before = board.lists[id: id]
        let scope = AskScope(board: board, context: ChatContext(list: list.id))
        let draft = try XCTUnwrap(LocalAssistant.answer("Check the schedule", scope: scope).suggestion)
        let msg = ChatLine(author: "Huushold", text: "", personal: false, assistant: true, suggestion: draft)
        board.messages.append(msg)
        XCTAssertEqual(before, board.lists[id: id])
        try board.review(message: msg.id, draft: draft, me: "Anna")
        XCTAssertEqual(board.lists[id: id]?.items.last?.title, "Pick up the cake")
        XCTAssertThrowsError(try board.review(message: msg.id, draft: draft, me: "Anna"))
        try board.review(message: msg.id, draft: draft, me: "Anna", undo: true)
        XCTAssertEqual(before, board.lists[id: id])
    }

    func testLegacyChatCannotWriteToSharedList() throws {
        var board = Board.example()
        let draft = Suggestion(kind: .add, title: "Groceries", lines: ["gift"], target: board.lists[0].id)
        let msg = ChatLine(author: "Huushold", text: "", personal: true, assistant: true, suggestion: draft)
        board.messages.append(msg)
        let before = board
        XCTAssertThrowsError(try board.review(message: msg.id, draft: draft, me: "Anna"))
        XCTAssertEqual(before, board)
    }

    @MainActor func testChatGPTRequestAndResponse() async throws {
        let data = try ChatGPTClient.requestBody(question: "Pack", context: "Winter", model: "test")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual(
            ChatGPTClient.parse(#"Review this<nest>{"kind":"list","title":"Packing","lines":["Hat"]}</nest>"#)
                .suggestion?.lines, ["Hat"])
        XCTAssertNil(ChatGPTClient.parse(#"<nest>{"kind":"delete","title":"All","lines":["a"]}</nest>"#).suggestion)
    }
}

extension SyncRow {
    /// A record as written by versions with a separate personal zone.
    static func legacy(_ piece: BoardCodec.Piece) throws -> SyncRow {
        XCTAssertTrue(piece.identity.1)
        return SyncRow(id: piece.key, modified: .now, personal: true, payload: try JSONEncoder().encode(piece))
    }
}
