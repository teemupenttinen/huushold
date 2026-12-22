import XCTest

@testable import Huushold

final class BoardTests: XCTestCase {
    func testPrivateDestinationDoesNotGrantReadAccess() throws {
        var board = Board.example()
        let id = try XCTUnwrap(board.lists.first { $0.personal }?.id)
        board.lists[id: id]?.items.append(ListItem(title: "Secret surprise"))
        let scope = AskScope(board: board, personal: true, context: ChatContext())
        XCTAssertEqual(scope.giftDestination, id)
        XCTAssertFalse(scope.contextText(for: "Gift ideas").contains("Secret surprise"))
        XCTAssertNil(AskScope(board: board, personal: false, context: ChatContext()).giftDestination)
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

    func testChristmasRolloverRemapsItemsAndDates() throws {
        let board = Board.example()
        let list = try XCTUnwrap(board.lists.first { $0.title == "Christmas 2026" })
        var schedule = try XCTUnwrap(board.lists.first { $0.id == list.linkedID })
        schedule.items[1].linkedItemID = list.items[2].id
        let rows = Set((list.items + schedule.items).map(\.id))
        let copies = ListPlanning.copies(of: [list, schedule], keeping: rows, title: "Christmas 2027", year: 2027)
        XCTAssertEqual(copies[1].title, "Christmas schedule 2027")
        XCTAssertEqual(copies[0].linkedID, copies[1].id)
        XCTAssertTrue(copies[0].items.allSatisfy { !$0.checked && !rows.contains($0.id) })
        XCTAssertEqual(copies[1].items[1].linkedItemID, copies[0].items[2].id)
        XCTAssertEqual(copies[0].items[2].detail, "Thu 23 Dec · 14:00")
    }

    func testSharedContextNeverContainsPrivateRows() throws {
        var board = Board.example()
        let secret = "Secret surprise"
        board.lists.append(NestList(title: secret, personal: true, items: [ListItem(title: secret)]))
        board.memories.append(Memory(text: secret, personal: true))
        board.tasks.append(NestTask(title: secret, owner: "Anna", personal: true))
        board.messages.append(ChatLine(author: "Anna", text: secret, personal: true))
        let scope = AskScope(board: board, personal: false, context: ChatContext(list: board.lists.last?.id))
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
        let scope = AskScope(board: board, personal: false, context: ChatContext())
        XCTAssertTrue(scope.board.memories.isEmpty)
        XCTAssertTrue(scope.board.lists.isEmpty)
    }

    func testReviewAndUndoAreExplicitAndIdempotent() throws {
        var board = Board.example()
        let list = try XCTUnwrap(board.lists.first { $0.title == "Christmas 2026" })
        let id = try XCTUnwrap(list.linkedID)
        let before = board.lists[id: id]
        let scope = AskScope(board: board, personal: false, context: ChatContext(list: list.id))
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

    func testPrivateChatCannotWriteToSharedList() throws {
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
