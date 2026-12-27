import EventKit
import UIKit
import XCTest

@testable import Huushold

@MainActor
final class AgentTests: XCTestCase {
    private func ref(_ title: String, in context: String) -> String {
        let line = context.split(separator: "\n").first { $0.contains("“\(title)”") }!
        return String(line.trimmingCharacters(in: .whitespaces).split(separator: " ")[0])
    }

    func testActionsChangeTheBoardAndOneUndoPutsEverythingBack() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board
        let list = try XCTUnwrap(store.board.lists.first { !$0.personal })
        let task = try XCTUnwrap(store.board.tasks.first { !$0.personal && $0.completed == nil })
        let run = AgentRun(store: store)
        let context = run.context(question: "", attachedList: nil, attachedTask: nil)
        let listRef = ref(list.title, in: context)
        let taskRef = ref(task.title, in: context)

        XCTAssertTrue(run.perform("create_task", arguments: #"{"title":"Book tyres","owner":"\#(store.partner)","due":"2027-01-08","steps":["Call shop"]}"#).hasPrefix("Created t"))
        XCTAssertEqual(run.perform("add_items", arguments: #"{"list":"\#(listRef)","items":[{"title":"Tacos"}]}"#).prefix(5), "Added")
        XCTAssertEqual(run.perform("complete_task", arguments: #"{"task":"\#(taskRef)","done":true}"#), "Done.")
        XCTAssertEqual(run.perform("remember", arguments: #"{"text":"Tyres are at the shop"}"#).prefix(5), "Saved")

        let added = try XCTUnwrap(store.board.tasks.first { $0.title == "Book tyres" })
        XCTAssertEqual(added.owner, store.partner)
        XCTAssertEqual(added.steps.map(\.title), ["Call shop"])
        XCTAssertNotNil(added.due)
        XCTAssertTrue(store.board.lists[id: list.id]!.items.contains { $0.title == "Tacos" })
        XCTAssertNotNil(store.board.tasks[id: task.id]?.completed)
        XCTAssertEqual(run.lines.count, 4)
        XCTAssertTrue(run.lines[0].contains("for \(store.partner)"))
        XCTAssertTrue(store.board.history.contains { $0.author == "Huushold AI for \(store.me)" })

        let log = try XCTUnwrap(run.log())
        XCTAssertEqual(log.changes.count, 4)
        var line = ChatLine(author: "Huushold", text: "Done.", assistant: true)
        line.actions = log
        store.board.messages.append(line)
        store.undoActions(of: line.id)

        XCTAssertEqual(store.board.tasks, original.tasks)
        XCTAssertEqual(store.board.lists, original.lists)
        XCTAssertEqual(store.board.memories, original.memories)
        XCTAssertEqual(store.board.messages[id: line.id]?.actions?.undone, true)
        XCTAssertNil(store.message)
    }

    func testTaskContextKeepsRecentCommentsBetweenTheRightChatMessages() throws {
        let store = NestStore(ephemeral: true)
        var task = NestTask(title: "Plan the party", owner: store.me)
        let time = Date()
        task.comments = (1...6).map { index in
            TaskComment(author: store.partner, text: "Party comment \(index)", created: time.addingTimeInterval(Double(index)))
        }
        store.board.tasks.append(task)
        store.board.messages = [
            ChatLine(author: store.me, text: "Who can come?", created: time, taskID: task.id),
            ChatLine(author: "Huushold", text: "Check with the guests.", assistant: true,
                created: time.addingTimeInterval(4.5), taskID: task.id),
            ChatLine(author: store.me, text: "Secret present", personal: true, taskID: task.id),
        ]
        let context = AgentRun(store: store).context(question: "What next?", attachedList: nil, attachedTask: task.id)
        XCTAssertFalse(context.contains("Secret present"))
        XCTAssertFalse(context.contains("Party comment 1"))
        XCTAssertEqual(context.components(separatedBy: "Party comment ").count - 1, 5)
        let question = try XCTUnwrap(context.range(of: "Who can come?"))
        let comment = try XCTUnwrap(context.range(of: "Party comment 4"))
        let answer = try XCTUnwrap(context.range(of: "Check with the guests."))
        let followUp = try XCTUnwrap(context.range(of: "Party comment 5"))
        XCTAssertLessThan(question.upperBound, comment.lowerBound)
        XCTAssertLessThan(comment.upperBound, answer.lowerBound)
        XCTAssertLessThan(answer.upperBound, followUp.lowerBound)
    }

    func testTheLatestMessagesAreSentWhole() {
        let store = NestStore(ephemeral: true)
        store.board.messages = []
        let long = (1...300).map { "Thing \($0)" }.joined(separator: "\n")
        store.board.messages.append(ChatLine(author: store.me, text: "OLD " + long + " OLDEND"))
        for index in 1...3 { store.board.messages.append(ChatLine(author: store.me, text: "Message \(index)")) }
        store.board.messages.append(ChatLine(author: store.me, text: long + " END"))
        let context = AgentRun(store: store).context(question: "Add the rest", attachedList: nil, attachedTask: nil)
        XCTAssertTrue(context.contains("Thing 300 END"))
        XCTAssertFalse(context.contains("OLDEND"))
        XCTAssertTrue(context.contains("(shortened)"))
        XCTAssertEqual(AgentRun.room(for: [900, 10, 50_000, 30_000, 20]), [400, 400, 29_980, 30_000, 400])
        XCTAssertEqual(AgentRun.room(for: []), [])
    }

    func testUndoKeepsWhatWasChangedAgainSince() throws {
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        _ = run.perform("create_task", arguments: #"{"title":"Water plants"}"#)
        _ = run.perform("remember", arguments: #"{"text":"Ficus needs little water"}"#)
        let log = try XCTUnwrap(run.log())
        let id = try XCTUnwrap(store.board.tasks.first { $0.title == "Water plants" }?.id)
        store.board.tasks[id: id]?.notes = "Mikko added this"

        var line = ChatLine(author: "Huushold", text: "Done.", assistant: true)
        line.actions = log
        store.board.messages.append(line)
        store.undoActions(of: line.id)

        XCTAssertEqual(store.board.tasks[id: id]?.notes, "Mikko added this", "an edited task stays")
        XCTAssertFalse(store.board.memories.contains { $0.text == "Ficus needs little water" })
        XCTAssertNotNil(store.message)
    }

    func testAgentExcludesLegacyRecordsAndCreatesOnlyHouseholdItems() throws {
        let store = NestStore(ephemeral: true)
        let secret = NestList(title: "Surprise for Mikko", personal: true, items: [ListItem(title: "Tickets")])
        store.board.lists.append(secret)
        let shared = AgentRun(store: store)
        XCTAssertFalse(shared.context(question: "", attachedList: secret.id, attachedTask: nil).contains("Surprise"))
        _ = shared.perform("create_task", arguments: #"{"title":"Shared"}"#)
        XCTAssertEqual(store.board.tasks.first { $0.title == "Shared" }?.personal, false)

        XCTAssertNil(shared.ref(for: AgentLog.Link(kind: .list, id: secret.id)))
        XCTAssertNil(shared.title(of: AgentLog.Link(kind: .list, id: secret.id)))
        _ = shared.perform("create_list", arguments: #"{"title":"Gift ideas","items":[{"title":"Book"}]}"#)
        XCTAssertEqual(store.board.lists.first { $0.title == "Gift ideas" }?.personal, false)
        _ = shared.perform("remember", arguments: #"{"text":"Milk"}"#)
        XCTAssertEqual(store.board.memories.first { $0.text == "Milk" }?.personal, false)
    }

    func testAnEarlierRequestCannotChangeANewHousehold() {
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store)
        let draft = store.chatDrafts[ChatThread()]
        draft.text = "A question"
        store.board.household.second += " II"
        draft.images = [Data([1])]
        XCTAssertTrue(store.chatDrafts[ChatThread()].isEmpty)
        let before = store.board.tasks
        XCTAssertTrue(run.perform("create_task", arguments: #"{"title":"Unexpected"}"#).hasPrefix("Error"))
        XCTAssertEqual(store.board.tasks, before)
    }

    func testBadCallsExplainThemselvesAndChangeNothing() {
        let store = NestStore(ephemeral: true)
        let before = store.board.tasks
        let run = AgentRun(store: store)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        XCTAssertTrue(run.perform("create_task", arguments: #"{"title":"X","owner":"Bob"}"#).contains("isn’t in this household"))
        XCTAssertTrue(run.perform("delete_task", arguments: #"{"task":"t999"}"#).hasPrefix("Error"))
        XCTAssertTrue(run.perform("create_task", arguments: #"{"title":"X","due":"next week"}"#).contains("YYYY-MM-DD"))
        XCTAssertTrue(run.perform("create_task", arguments: "not json").hasPrefix("Error"))
        XCTAssertEqual(store.board.tasks, before)
        XCTAssertNil(run.log())
    }

    func testStepsCanBeTickedAndRemovedByReference() throws {
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        let created = run.perform("create_task", arguments: #"{"title":"Plan trip","steps":["Book train","Pack"]}"#)
        XCTAssertTrue(created.contains(".1 Book train"), created)
        let ref = String(created.dropFirst("Created ".count).prefix { $0 != "." })
        _ = run.perform("edit_steps", arguments: #"{"task":"\#(ref)","tick":["\#(ref).1"],"remove":["\#(ref).2"],"add":["Buy snacks"]}"#)
        let task = try XCTUnwrap(store.board.tasks.first { $0.title == "Plan trip" })
        XCTAssertEqual(task.steps.map(\.title), ["Book train", "Buy snacks"])
        XCTAssertEqual(task.steps.map(\.done), [true, false])
    }

    func testTaskProposalToolIsScopedToOneTaskAndOneReview() throws {
        let store = NestStore(ephemeral: true)
        let task = NestTask(title: "Trip", owner: store.me, steps: [WorkStep(title: "Pack", owner: store.me)])
        let other = NestTask(title: "Errands", owner: store.partner)
        store.board.tasks = [task, other]
        let run = AgentRun(store: store)
        let context = run.context(question: "What steps would help?", attachedList: nil, attachedTask: task.id)
        let key = ref(task.title, in: context), wrong = ref(other.title, in: context)
        let tool = "propose_task_change"
        let chat = ChatGPTClient.Intake.chat
        XCTAssertTrue(chat.tools(for: run).contains { $0["name"] as? String == tool })
        XCTAssertFalse(ChatGPTClient.Intake.capture.tools(for: run).contains { $0["name"] as? String == tool })
        XCTAssertFalse(ChatGPTClient.Intake.spoken.tools(for: run).contains { $0["name"] as? String == tool })
        XCTAssertTrue(run.perform(tool, arguments: #"{"task":"\#(wrong)","steps":["Check in"]}"#).hasPrefix("Error"))
        XCTAssertTrue(run.perform(tool, arguments: #"{"task":"\#(key)","steps":["Pack"]}"#).hasPrefix("Error"))
        XCTAssertTrue(run.perform(tool, arguments: #"{"task":"\#(key)","steps":["Check in"],"due":"2099-12-01"}"#).hasPrefix("Error"))
        _ = run.perform(tool, arguments: #"{"task":"\#(key)","steps":["Pack","Check in","check in"]}"#)
        let card = try XCTUnwrap(run.proposal)
        XCTAssertEqual(card.kind, .steps)
        XCTAssertEqual(card.lines, ["Check in"])
        XCTAssertFalse(chat.tools(for: run).contains { $0["name"] as? String == tool })
        XCTAssertTrue(run.perform(tool, arguments: #"{"task":"\#(key)","due":"2099-12-01"}"#).hasPrefix("Error"))
        XCTAssertEqual(run.proposal, card)
        XCTAssertNil(run.log())
        XCTAssertEqual(store.board.tasks, [task, other])
        let line = ChatLine(author: "Huushold", text: "", assistant: true, suggestion: card, taskID: task.id)
        store.board.messages.append(line)
        try store.board.review(message: line.id, draft: card, me: store.partner)
        XCTAssertEqual(store.board.tasks[id: task.id]?.steps.map(\.title), ["Pack", "Check in"])
        try store.board.review(message: line.id, draft: card, me: store.me, undo: true)
        XCTAssertEqual(store.board.tasks, [task, other])
    }

    func testProposedDateNeedsAttachedTaskAndDirectChangesStillWork() throws {
        let store = NestStore(ephemeral: true)
        let task = NestTask(title: "Pick up keys", owner: store.me)
        store.board.tasks = [task]
        let tool = "propose_task_change"
        for context in [ChatThread(), ChatThread(list: UUID()), ChatThread(task: UUID())] {
            let run = AgentRun(store: store)
            let text = run.context(question: "", attachedList: context.list, attachedTask: context.task)
            let key = ref(task.title, in: text)
            XCTAssertFalse(ChatGPTClient.Intake.chat.tools(for: run).contains { $0["name"] as? String == tool })
            XCTAssertTrue(run.perform(tool, arguments: #"{"task":"\#(key)","due":"2099-12-01"}"#).hasPrefix("Error"))
            XCTAssertNil(run.proposal)
        }
        let run = AgentRun(store: store)
        let key = ref(task.title, in: run.context(question: "", attachedList: nil, attachedTask: task.id))
        XCTAssertTrue(run.perform(tool, arguments: #"{"task":"\#(key)","due":"2001-12-01"}"#).hasPrefix("Error"))
        _ = run.perform(tool, arguments: #"{"task":"\#(key)","due":"2099-12-01 10:30"}"#)
        let card = try XCTUnwrap(run.proposal)
        XCTAssertEqual(card.kind, .due)
        XCTAssertNotNil(card.due)
        XCTAssertNil(store.board.tasks[id: task.id]?.due)
        XCTAssertNil(run.log())

        let direct = AgentRun(store: store)
        let id = ref(task.title, in: direct.context(question: "", attachedList: nil, attachedTask: task.id))
        XCTAssertEqual(direct.perform("update_task", arguments: #"{"task":"\#(id)","due":"2099-12-02"}"#), "Updated.")
        XCTAssertNotNil(store.board.tasks[id: task.id]?.due)
        XCTAssertNotNil(direct.log())
        XCTAssertNil(direct.proposal)
    }

    func testRoutinesCanBeCreatedChangedFinishedAndUndone() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board.routines
        let run = AgentRun(store: store)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        let created = run.perform("create_routine", arguments: #"{"title":"Descale kettle","room":"Kitchen","interval_days":30,"minutes":2,"alternating":true}"#)
        let ref = String(created.dropFirst("Created ".count).dropLast())
        var routine = try XCTUnwrap(store.board.routines.first { $0.title == "Descale kettle" })
        XCTAssertEqual(routine.minutes, 5, "minutes are kept in the app's range")
        XCTAssertEqual(routine.owner, store.me)
        XCTAssertEqual(run.perform("finish_routine", arguments: #"{"routine":"\#(ref)"}"#), "Done.")
        routine = try XCTUnwrap(store.board.routines[id: routine.id])
        XCTAssertNotNil(routine.lastDone)
        XCTAssertEqual(routine.owner, store.partner, "an alternating routine passes the turn")
        XCTAssertEqual(run.perform("update_routine", arguments: #"{"routine":"\#(ref)","paused":true}"#), "Updated.")
        XCTAssertTrue(store.board.routines[id: routine.id]!.paused)

        var line = ChatLine(author: "Huushold", text: "Done.", assistant: true)
        line.actions = try XCTUnwrap(run.log())
        store.board.messages.append(line)
        store.undoActions(of: line.id)
        XCTAssertEqual(store.board.routines, original)
    }

    func testMemoriesGetTopicsThatReuseExistingSpelling() throws {
        let store = NestStore(ephemeral: true)
        store.board.memories.append(Memory(text: "Lumi naps at 12", topic: "Kids"))
        let run = AgentRun(store: store)
        let context = run.context(question: "", attachedList: nil, attachedTask: nil)
        XCTAssertTrue(context.contains("[Kids] Lumi naps at 12"))
        let saved = run.perform("remember", arguments: #"{"text":"Lumi's shoe size is 28","topic":"kids"}"#)
        let ref = String(saved.dropFirst("Saved as ".count).dropLast())
        let memory = try XCTUnwrap(store.board.memories.first { $0.text == "Lumi's shoe size is 28" })
        XCTAssertEqual(memory.topic, "Kids")
        XCTAssertNotNil(memory.added)

        XCTAssertEqual(run.perform("update_memory", arguments: #"{"memory":"\#(ref)","text":"Lumi's shoe size is 29"}"#), "Updated.")
        XCTAssertEqual(store.board.memories[id: memory.id]?.text, "Lumi's shoe size is 29")
        XCTAssertEqual(run.lines.last, "Updated memory: Lumi's shoe size is 29")
    }

    func testPhotosAreSentWithTheQuestion() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 3200, height: 1600)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3200, height: 1600))
        }
        let prepared = try XCTUnwrap(AskRunner.prepare(try XCTUnwrap(photo.pngData())))
        let image = try XCTUnwrap(UIImage(data: prepared))
        XCTAssertEqual(image.size.width * image.scale, 1600, "the long side is cut to 1600")

        let message = ChatGPTClient.firstMessage("What does this ask?", context: "notes", images: [prepared])
        let content = try XCTUnwrap(message["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["input_text", "input_image"])
        XCTAssertTrue((content[1]["image_url"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true)
        XCTAssertTrue((content[0]["text"] as? String)?.contains("What does this ask?") == true)
    }

    func testEachChangeLinksToWhatItChanged() throws {
        let store = NestStore(ephemeral: true)
        let task = NestTask(title: "Walk the dog", owner: store.me)
        store.board.tasks.append(task)
        let run = AgentRun(store: store)
        let context = run.context(question: "", attachedList: nil, attachedTask: nil)
        _ = run.perform("update_task", arguments: #"{"task":"\#(ref("Walk the dog", in: context))","title":"Walk Rex"}"#)
        _ = run.perform("remember", arguments: #"{"text":"The vet is open on Saturdays"}"#)
        _ = run.perform("delete_task", arguments: #"{"task":"t999"}"#)
        let log = try XCTUnwrap(run.log())
        XCTAssertEqual(log.lines.count, 2)
        XCTAssertEqual(log.link(at: 0), AgentLog.Link(kind: .task, id: task.id))
        let memory = try XCTUnwrap(store.board.memories.first { $0.text.hasPrefix("The vet") })
        XCTAssertEqual(log.link(at: 1), AgentLog.Link(kind: .memory, id: memory.id))
        XCTAssertNil(log.link(at: 2))

        // A reply saved before links existed still decodes, without links.
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(log)) as! [String: Any]
        old["links"] = nil
        let decoded = try JSONDecoder().decode(AgentLog.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(decoded.link(at: 0))
    }

    // MARK: Calendar events

    func testAWeeklyClassBecomesARepeatingEventAndUndoRemovesIt() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board.tasks
        let run = AgentRun(store: store)
        var drafts: [EventDraft] = []
        run.addEvent = { drafts.append($0); return ("event-1", "Family") }
        let result = run.perform(
            "create_event",
            arguments: #"{"title":"Muskari","start":"2027-01-01 17:00","end":"2027-01-01 17:45","location":"Tapiolan koulu","repeat":"weekly"}"#)
        XCTAssertTrue(result.contains("to the calendar “Family”"), result)
        let draft = try XCTUnwrap(drafts.first)
        let event = EKEvent(eventStore: EKEventStore())
        draft.fill(event)
        XCTAssertEqual(event.title, "Muskari")
        XCTAssertEqual(event.location, "Tapiolan koulu")
        XCTAssertEqual(event.endDate.timeIntervalSince(event.startDate), 45 * 60)
        XCTAssertEqual(Calendar.current.dateComponents([.year, .month, .day, .hour], from: event.startDate), DateComponents(year: 2027, month: 1, day: 1, hour: 17))
        XCTAssertEqual(event.recurrenceRules?.first?.frequency, .weekly)
        XCTAssertEqual(event.recurrenceRules?.first?.interval, 1)
        XCTAssertNil(event.recurrenceRules?.first?.recurrenceEnd)

        // Only the calendar changed, and the reply can still be undone.
        let log = try XCTUnwrap(run.log())
        XCTAssertEqual(log.events, ["event-1"])
        XCTAssertTrue(run.lines[0].contains("every week"), run.lines[0])
        XCTAssertEqual(try JSONDecoder().decode(AgentLog.self, from: JSONEncoder().encode(log)), log)
        var line = ChatLine(author: "Huushold", text: "Done.", assistant: true)
        line.actions = log
        store.board.messages.append(line)
        var removed: [String] = []
        store.removeEvent = { removed.append($0); return true }
        store.undoActions(of: line.id)
        store.undoActions(of: line.id)
        XCTAssertEqual(removed, ["event-1"], "once")
        XCTAssertNil(store.message)
        XCTAssertEqual(store.board.tasks, original)
    }

    func testAnEventNeedsATimeAndAFailureIsNotReportedAsAChange() {
        let run = AgentRun(store: NestStore(ephemeral: true))
        var saves = 0
        run.addEvent = { _ in saves += 1; throw CalendarFeed.Problem(text: "No access.") }
        XCTAssertTrue(run.perform("create_event", arguments: #"{"title":"Muskari","start":"2027-01-01","repeat":"weekly"}"#).contains("needs a time"))
        XCTAssertTrue(run.perform("create_event", arguments: #"{"title":"X","start":"2027-01-01 17:00","end":"2027-01-01 16:00"}"#).hasPrefix("Error"))
        XCTAssertTrue(run.perform("create_event", arguments: #"{"title":"X","start":"2027-01-01 17:00","repeat":"daily","repeat_until":"2026-12-01"}"#).hasPrefix("Error"))
        XCTAssertEqual(saves, 0)
        XCTAssertEqual(run.perform("create_event", arguments: #"{"title":"Holiday","start":"2027-02-15","end":"2027-02-19","all_day":true}"#), "Error: No access.")
        XCTAssertEqual(saves, 1)
        XCTAssertNil(run.log())
    }

    func testUndoSaysWhenTheEventIsNotOnThisPhone() {
        let store = NestStore(ephemeral: true)
        var line = ChatLine(author: "Huushold", text: "Done.", assistant: true)
        line.actions = AgentLog(lines: ["Added"], changes: [], events: ["elsewhere"])
        store.board.messages.append(line)
        store.removeEvent = { _ in false }
        store.undoActions(of: line.id)
        XCTAssertTrue(store.message?.contains("Calendar app") ?? false)
    }
}
