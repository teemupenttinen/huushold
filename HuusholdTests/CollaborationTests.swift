import SwiftUI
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

    /// Areas are gone from the app. What earlier versions saved about them must neither break nor change anything.
    @MainActor func testAreasFromEarlierVersionsAreLeftAlone() throws {
        var board = Board()
        board.tasks = [NestTask(title: "Book the meeting", owner: "Anna")]
        board.tasks[0].area = "School"
        var rows = try BoardCodec.encode(board, previous: [], now: time)
        let id = UUID()
        let area = SyncRow(
            id: "home-area-\(id)", modified: time, personal: false,
            payload: Data(#"{"area":{"_0":{"icon":"car","id":"\#(id)","owner":"Mikko","title":"Car"}}}"#.utf8))
        rows.append(area)
        var next = try BoardCodec.decode(rows)
        XCTAssertEqual(next.tasks, board.tasks)
        next.memories = [Memory(text: "New")]
        let saved = try BoardCodec.encode(next, previous: rows, now: time.addingTimeInterval(1))
        XCTAssertEqual(saved.first { $0.id == area.id }, area, "the area stays in iCloud")
        XCTAssertEqual(saved.first { $0.id.hasPrefix("home-task-") }, rows.first { $0.id.hasPrefix("home-task-") }, "tasks don't sync again")

        let log = #"{"lines":["Added area “Car”"],"changes":[{"kind":"area","id":"\#(id)","index":0}],"links":[{"kind":"area","id":"\#(id)"}]}"#
        let old = try JSONDecoder().decode(AgentLog.self, from: Data(log.utf8))
        let store = NestStore(ephemeral: true)
        XCTAssertFalse(store.exists(try XCTUnwrap(old.link(at: 0))))
        let before = store.board
        store.revert(old)
        XCTAssertEqual(store.board, before)
    }

    // MARK: Chats

    @MainActor func testLatePhotoAndVoiceResultsStayWithTheOriginalChat() {
        let drafts = ChatDrafts()
        for first in [ChatThread(), .new(), ChatThread(list: UUID()), ChatThread(task: UUID())] {
            let other = ChatThread.new()
            @Bindable var original = drafts[first]
            original.text = "Gift"
            original.images = [Data([1])]
            // These are the bindings held by the photo loader and dictation session.
            let photos = $original.images
            let voice = $original.text

            XCTAssertTrue(drafts[other].isEmpty)
            drafts[other].text = "Dinner"
            drafts[other].images = [Data([2])]
            photos.wrappedValue.append(Data([3]))
            voice.wrappedValue += " idea"
            XCTAssertEqual(drafts[other].text, "Dinner")
            XCTAssertEqual(drafts[other].images, [Data([2])])
            drafts[other].clear()
            XCTAssertTrue(drafts[first] === original)
            XCTAssertEqual(drafts[first].text, "Gift idea")
            XCTAssertEqual(drafts[first].images, [Data([1]), Data([3])])

            let nextHousehold = ChatDrafts()
            photos.wrappedValue.append(Data([4]))
            XCTAssertTrue(nextHousehold[first].isEmpty)
        }
    }

    @MainActor func testUnsentChatsStayOnDeviceAndCanBeReopenedFromHistory() {
        var board = Board()
        let note = NestList(title: "Christmas")
        board.lists = [note]
        let drafts = ChatDrafts()
        let topic = ChatThread.new()
        let noteChat = ChatThread(list: note.id)
        drafts[topic].text = "Gift"
        XCTAssertTrue(drafts[.new()].isEmpty)
        drafts[noteChat].images = [Data([2])]
        func unsent() -> [ChatThread] {
            drafts.chats(in: board).filter(\.hasDraft).map(\.thread)
        }
        XCTAssertEqual(Set(unsent()), [noteChat, topic])
        XCTAssertTrue(board.messages.isEmpty)
        board.messages = [ChatLine(author: "Anna", text: "Question", topic: topic.topic)]
        XCTAssertEqual(unsent(), [topic, noteChat], "An existing chat and its draft appear once")
        drafts[topic].clear()
        XCTAssertEqual(unsent(), [noteChat])
        board.lists[0].personal = true
        XCTAssertTrue(unsent().isEmpty)
        board.lists = []
        XCTAssertTrue(unsent().isEmpty)
    }

    @MainActor func testUnsentDiscussionMessageNeverBecomesAnAskPrompt() {
        let task = NestTask(title: "Trip", owner: "Anna")
        let drafts = ChatDrafts()
        let message = drafts.discussion(for: task.id)
        message.text = "Who has the tickets?"
        XCTAssertTrue(drafts[ChatThread(task: task.id)].isEmpty)
        XCTAssertTrue(drafts.discussion(for: UUID()).isEmpty)
        XCTAssertEqual(drafts.discussion(for: task.id).text, message.text)
        XCTAssertFalse(drafts.chats(in: Board(tasks: [task])).contains(where: \.hasDraft))
    }

    func testSuggestionSavedBeforeTaskProposalsStillLoads() throws {
        let json = #"{"id":"\#(UUID())","kind":"list","title":"Trip","lines":["Book tickets"],"appliedIDs":[]}"#
        let suggestion = try JSONDecoder().decode(Suggestion.self, from: Data(json.utf8))
        XCTAssertEqual(suggestion.kind, .list)
        XCTAssertNil(suggestion.stepIDs)
        XCTAssertNil(suggestion.due)
    }

    func testEitherPartnerCanReviewTheSameTaskSteps() throws {
        let task = NestTask(title: "Trip", owner: "Anna", steps: [WorkStep(title: "Pack", owner: "Mikko")])
        var board = Board(tasks: [task])
        let scope = AskScope(board: board, context: ChatContext(task: task.id))
        let draft = try XCTUnwrap(LocalAssistant.answer("Add steps: pack, Book seats, book seats, Check in", scope: scope).suggestion)
        XCTAssertEqual(draft.kind, .steps)
        XCTAssertEqual(draft.lines, ["Book seats", "Check in"])
        let message = ChatLine(author: "Huushold", text: "", assistant: true, suggestion: draft, taskID: task.id)
        board.messages = [message]
        var partner = try BoardCodec.decode(BoardCodec.encode(board, previous: []))
        XCTAssertEqual(partner.tasks.first, task, "review is required")
        try board.review(message: message.id, draft: draft, me: "Anna")
        try partner.review(message: message.id, draft: draft, me: "Mikko")
        XCTAssertEqual(board.tasks, partner.tasks, "both devices add the same step IDs")
        XCTAssertEqual(board.tasks[0].steps.map(\.title), ["Pack", "Book seats", "Check in"])
        XCTAssertEqual(board.tasks[0].steps.map(\.owner), ["Mikko", "Anna", "Anna"])
        XCTAssertThrowsError(try board.review(message: message.id, draft: draft, me: "Mikko"))
        partner.tasks[0].steps[1].owner = "Mikko"
        XCTAssertThrowsError(try partner.review(message: message.id, draft: draft, me: "Anna", undo: true))
        XCTAssertEqual(partner.tasks[0].steps.count, 3)
        board.tasks[0].notes = "Keep this"
        try board.review(message: message.id, draft: draft, me: "Mikko", undo: true)
        XCTAssertEqual(board.tasks[0].steps, task.steps)
        XCTAssertEqual(board.tasks[0].notes, "Keep this")
        var edit = draft
        edit.lines = ["Pack"]
        XCTAssertThrowsError(try board.review(message: message.id, draft: edit, me: "Anna"))
        edit.lines = ["Reserve tickets"]
        try board.review(message: message.id, draft: edit, me: "Anna")
        XCTAssertEqual(board.tasks[0].steps.map(\.title), ["Pack", "Reserve tickets"])
    }

    func testFinnishTaskProposalsAndGuardedDueDateUndo() throws {
        let task = NestTask(title: "Pese ikkunat", owner: "Anna", due: time)
        var board = Board(tasks: [task])
        let scope = AskScope(board: board, context: ChatContext(task: task.id))
        XCTAssertEqual(LocalAssistant.answer("Jaa se vaiheisiin", scope: scope).suggestion?.kind, .steps)
        XCTAssertNil(LocalAssistant.answer("Aseta määräpäivä", scope: scope).suggestion)
        XCTAssertNil(LocalAssistant.answer("Aseta määräpäivä 1.1.2001 klo 17", scope: scope).suggestion)
        let friday = try XCTUnwrap(LocalAssistant.answer("Aseta määräajaksi perjantaiksi klo 14", scope: scope).suggestion?.due)
        XCTAssertEqual(Calendar.current.component(.weekday, from: friday), 6)
        let draft = try XCTUnwrap(LocalAssistant.answer("Aseta määräpäivä huomiseksi klo 17.30", scope: scope).suggestion)
        let due = try XCTUnwrap(draft.due)
        XCTAssertTrue(Calendar.current.isDateInTomorrow(due))
        XCTAssertEqual(Calendar.current.component(.hour, from: due), 17)
        XCTAssertEqual(Calendar.current.component(.minute, from: due), 30)
        let message = ChatLine(author: "Huushold", text: "", assistant: true, suggestion: draft, taskID: task.id)
        board.messages = [message]
        try board.review(message: message.id, draft: draft, me: "Anna")
        XCTAssertEqual(board.tasks.first?.due, due)
        try board.review(message: message.id, draft: draft, me: "Anna", undo: true)
        XCTAssertEqual(board.tasks.first?.due, time)
        board.tasks[0].due = nil
        XCTAssertThrowsError(try board.review(message: message.id, draft: draft, me: "Anna"))
        board.tasks[0].due = time
        try board.review(message: message.id, draft: draft, me: "Anna")
        board.tasks[0].due = nil
        XCTAssertThrowsError(try board.review(message: message.id, draft: draft, me: "Anna", undo: true))
        XCTAssertNil(board.tasks.first?.due)
    }

    func testTaskSuggestionsCannotCrossThreadsOrUseLegacyMessages() throws {
        let task = NestTask(title: "Book the cabin", owner: "Anna", comments: [TaskComment(author: "Mikko", text: "Early check-in")])
        var board = Board(tasks: [task])
        let shared = AskScope(board: board, context: ChatContext(task: task.id))
        var legacy = board
        legacy.tasks[0].personal = true
        let excluded = AskScope(board: legacy, context: ChatContext(task: task.id))
        XCTAssertNil(excluded.task)
        XCTAssertTrue(shared.contextText(for: "When?").contains("Early check-in"))
        XCTAssertFalse(excluded.contextText(for: "When?").contains("Early check-in"))
        for request in ["Break it into steps", "Set a due date in two hours"] {
            let draft = try XCTUnwrap(LocalAssistant.answer(request, scope: shared).suggestion)
            XCTAssertNil(LocalAssistant.answer(request, scope: excluded).suggestion)
            let message = ChatLine(author: "Huushold", text: "", personal: true, assistant: true, suggestion: draft, taskID: task.id)
            board.messages = [message]
            XCTAssertThrowsError(try board.review(message: message.id, draft: draft, me: "Anna"))
            board.messages[0].personal = false
            board.messages[0].taskID = UUID()
            XCTAssertThrowsError(try board.review(message: message.id, draft: draft, me: "Anna"))
            board.messages[0].taskID = task.id
            board.tasks[0].completed = time
            XCTAssertThrowsError(try board.review(message: message.id, draft: draft, me: "Anna"))
            board.tasks[0].completed = nil
            XCTAssertEqual(board.tasks, [task])
        }
    }

    func testEachListAndTaskHasItsOwnChat() throws {
        var board = Board()
        let list = NestList(title: "Christmas")
        let task = NestTask(title: "Book the cabin", owner: "Anna")
        board.lists = [list]
        board.tasks = [task]
        func line(_ text: String, at offset: Double, personal: Bool = false, list: UUID? = nil, task: UUID? = nil) -> ChatLine {
            ChatLine(
                author: "Anna", text: text, personal: personal, created: time.addingTimeInterval(offset), listID: list,
                taskID: task)
        }
        board.messages = [
            line("General", at: 1), line("About the list", at: 2, list: list.id), line("About the task", at: 3, task: task.id),
            line("Secret about the list", at: 4, personal: true, list: list.id),
        ]
        board = try BoardCodec.decode(BoardCodec.encode(board, previous: [], now: time))

        XCTAssertEqual(board.chats().map(\.title), ["General", "Book the cabin", "Christmas"])
        XCTAssertEqual(board.messages(in: ChatThread(list: list.id)).map(\.text), ["About the list"])
        let scope = AskScope(board: board, context: ChatContext(list: list.id))
        XCTAssertEqual(scope.board.messages.map(\.text), ["About the list"], "Huushold reads only the open chat")

        // Deleting the list keeps its conversation, in the general chat of the same people.
        board.lists = []
        XCTAssertEqual(board.messages(in: ChatThread()).map(\.text), ["General", "About the list"])
    }

    func testDeletingAQuestionTakesItsOwnAnswerAndCanBePutBack() throws {
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        func line(_ author: String, _ text: String, at offset: Double, answers: UUID? = nil) -> ChatLine {
            ChatLine(
                author: author, text: text, personal: false, assistant: author == "Huushold",
                created: time.addingTimeInterval(offset), replyTo: answers)
        }
        var board = Board()
        let old = line("Anna", "Old question", at: 1), oldAnswer = line("Huushold", "Old answer", at: 2)
        // Both ask before either answer arrives.
        let anna = line("Anna", "Shoes?", at: 3), mikko = line("Mikko", "Milk?", at: 4)
        let shoes = line("Huushold", "Size 27", at: 5, answers: anna.id), milk = line("Huushold", "Yes", at: 6, answers: mikko.id)
        board.messages = [old, oldAnswer, anna, mikko, shoes, milk]
        func texts(_ line: ChatLine) -> [String] { board.exchange(of: line).map(\.text) }
        XCTAssertEqual(texts(anna), ["Shoes?", "Size 27"])
        XCTAssertEqual(texts(shoes), ["Shoes?", "Size 27"])
        XCTAssertEqual(texts(mikko), ["Milk?", "Yes"])
        XCTAssertEqual(texts(oldAnswer), ["Old question", "Old answer"], "messages from before replies named their question")

        let before = try BoardCodec.encode(board, previous: [], now: time)
        let pair = board.exchange(of: shoes)
        board.messages.removeAll { pair.contains($0) }
        XCTAssertEqual(texts(milk), ["Milk?", "Yes"])
        let gone = try BoardCodec.encode(board, previous: before, now: time.addingTimeInterval(10))
        XCTAssertNil(gone.first { $0.id == "home-chat-\(anna.id)" }?.payload, "the text leaves the synced record too")
        XCTAssertEqual(try BoardCodec.decode(gone).messages.map(\.text), ["Old question", "Old answer", "Milk?", "Yes"])

        board.putBack(pair)
        let back = try BoardCodec.encode(board, previous: gone, now: time.addingTimeInterval(20))
        XCTAssertEqual(
            try BoardCodec.decode(back).messages.map(\.text), ["Old question", "Old answer", "Shoes?", "Milk?", "Size 27", "Yes"])
    }

    func testSharedMessageNeverNamesAPrivateList() {
        var board = Board()
        let list = NestList(title: "Gift ideas", personal: true)
        board.lists = [list]
        board.messages = [ChatLine(author: "Anna", text: "Hi", listID: list.id)]
        XCTAssertEqual(board.chats().map(\.title), ["General"])
    }

    func testMessageSavedBeforeChatsPerListStillLoads() throws {
        let json = #"{"id":"\#(UUID())","author":"Anna","text":"Hi","personal":false,"assistant":false,"via":"","created":0}"#
        let line = try JSONDecoder().decode(ChatLine.self, from: Data(json.utf8))
        XCTAssertEqual(Board().thread(of: line), ChatThread())
    }

    @MainActor func testMoreGeneralChatsStaySeparate() throws {
        var board = Board()
        let shared = ChatThread.new(), other = ChatThread.new()
        func say(_ text: String, in chat: ChatThread, at time: TimeInterval, assistant: Bool = false) {
            board.messages.append(
                ChatLine(
                    author: assistant ? "Huushold" : "Anna", text: text, assistant: assistant,
                    created: Date(timeIntervalSince1970: time), topic: chat.topic))
        }
        XCTAssertEqual(board.title(of: shared), "New chat")
        say("Old question", in: ChatThread(), at: 1)
        say("Plan the summer trip\nBy train", in: shared, at: 2)
        say("Where to?", in: shared, at: 3, assistant: true)
        say(String(repeating: "Long ", count: 30), in: other, at: 4)

        XCTAssertEqual(board.messages(in: ChatThread()).map(\.text), ["Old question"])
        XCTAssertEqual(board.messages(in: shared).count, 2)
        XCTAssertEqual(board.chats().map(\.thread), [ChatThread(), other, shared])
        XCTAssertLessThanOrEqual(board.title(of: other).count, 61)
        board.remove(board.messages(in: other))
        XCTAssertEqual(board.chats().map(\.title), ["General", "Plan the summer trip"])
        XCTAssertEqual(shared.deleteLabel, "Delete chat")
        XCTAssertEqual(ChatThread().deleteLabel, "Clear chat")
        XCTAssertEqual(board.exchange(of: board.messages[2]).count, 2)

        let saved = try JSONDecoder().decode(ChatLine.self, from: JSONEncoder().encode(board.messages[1]))
        XCTAssertEqual(saved.topic, shared.topic)

        // A name stays with the chat, whichever of its messages go.
        board.rename(shared, to: "  Summer  ")
        XCTAssertEqual(board.title(of: shared), "Summer")
        let named = board.messages(in: shared)[0]
        board.remove([named])
        XCTAssertEqual(board.chats().map(\.title), ["General", "Summer"])
        board.putBack([named])
        XCTAssertEqual(board.title(of: shared), "Summer")
        board.rename(shared, to: "")
        XCTAssertEqual(board.title(of: shared), "Plan the summer trip")
        XCTAssertFalse(board.messages.contains { $0.chatName != nil })
        board.rename(ChatThread(), to: "Everyday")
        XCTAssertEqual(board.chats().map(\.title), ["Everyday", "Plan the summer trip"])
        board.rename(shared, to: "Summer")
        board.remove(board.messages(in: shared))
        XCTAssertEqual(board.chats().map(\.title), ["Everyday"])
        board.putBack([named])

        // Huushold is told only about the chat it's asked in.
        let store = NestStore(ephemeral: true)
        store.board.messages = board.messages
        let run = AgentRun(store: store)
        let context = run.context(question: "", attachedList: nil, attachedTask: nil, topic: shared.topic)
        XCTAssertTrue(context.contains("Plan the summer trip"))
        XCTAssertFalse(context.contains("Old question"))
        XCTAssertFalse(run.context(question: "", attachedList: nil, attachedTask: nil).contains("Plan the summer trip"))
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
        XCTAssertEqual(board.history.first?.summary, "deleted the note “Trip”")
        XCTAssertTrue(History.restore(try XCTUnwrap(board.history.first), in: &board))
        XCTAssertEqual(board.lists.first?.items.map(\.title), ["Socks", "Hat"])
    }

    @MainActor func testSentChatsReachTheOtherHouseholdMemberButLegacyRowsAndDraftsDoNot() throws {
        let sender = NestStore(ephemeral: true)
        let reader = NestStore(ephemeral: true)
        let task = try XCTUnwrap(sender.board.tasks.first)
        let list = try XCTUnwrap(sender.board.lists.first)
        let threads = [ChatThread(), .new(), ChatThread(task: task.id), ChatThread(list: list.id)]
        for thread in threads {
            sender.chatDrafts[thread].text = "Unsent"
            let question = ChatLine(author: sender.me, text: "Question", listID: thread.list, taskID: thread.task, topic: thread.topic)
            let answer = ChatLine(author: "Huushold", text: "Answer", assistant: true, listID: thread.list,
                                  taskID: thread.task, topic: thread.topic, replyTo: question.id)
            sender.board.messages += [question, answer]
        }
        let old = try SyncRow.legacy(.message(ChatLine(author: sender.me, text: "Hidden", personal: true)))
        let transfer = try sender.cloudRows.map(wire) + [old]
        reader.cloudChanged(Dictionary(uniqueKeysWithValues: transfer.map { ($0.id, Optional($0)) }), clashes: [])
        for thread in threads {
            XCTAssertEqual(reader.board.messages(in: thread).map(\.text), ["Question", "Answer"])
            XCTAssertTrue(reader.chatDrafts[thread].isEmpty)
        }
        XCTAssertFalse(reader.cloudRows.contains { $0.id == old.id })
        XCTAssertTrue(reader.cloudRows.allSatisfy(\.isHousehold))
        XCTAssertEqual(reader.board.messages.count, 8)
    }

    func testHistoryExcludesChatsAndLegacyRecords() throws {
        var board = Board()
        board.messages = [ChatLine(author: "Anna", text: "Hi")]
        board.lists = [NestList(title: "Gift ideas", personal: true)]
        let rows = try BoardCodec.encode(board, previous: [], now: time)
        let history = History.record(from: [], to: rows, board: board, author: "Anna", now: time)
        XCTAssertFalse(history.contains { $0.record.contains("-chat-") })
        XCTAssertFalse(history.contains { $0.record.contains("-list-") })
        XCTAssertFalse(rows.contains { $0.personal })
    }
}
