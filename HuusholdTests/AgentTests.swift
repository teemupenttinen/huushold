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
        let run = AgentRun(store: store, personal: false)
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
        var line = ChatLine(author: "Huushold", text: "Done.", personal: false, assistant: true)
        line.actions = log
        store.board.messages.append(line)
        store.undoActions(of: line.id)

        XCTAssertEqual(store.board.tasks, original.tasks)
        XCTAssertEqual(store.board.lists, original.lists)
        XCTAssertEqual(store.board.memories, original.memories)
        XCTAssertEqual(store.board.messages[id: line.id]?.actions?.undone, true)
        XCTAssertNil(store.message)
    }

    func testUndoKeepsWhatWasChangedAgainSince() throws {
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store, personal: false)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        _ = run.perform("create_task", arguments: #"{"title":"Water plants"}"#)
        _ = run.perform("remember", arguments: #"{"text":"Ficus needs little water"}"#)
        let log = try XCTUnwrap(run.log())
        let id = try XCTUnwrap(store.board.tasks.first { $0.title == "Water plants" }?.id)
        store.board.tasks[id: id]?.notes = "Mikko added this"

        var line = ChatLine(author: "Huushold", text: "Done.", personal: false, assistant: true)
        line.actions = log
        store.board.messages.append(line)
        store.undoActions(of: line.id)

        XCTAssertEqual(store.board.tasks[id: id]?.notes, "Mikko added this", "an edited task stays")
        XCTAssertFalse(store.board.memories.contains { $0.text == "Ficus needs little water" })
        XCTAssertNotNil(store.message)
    }

    func testTheHouseholdChatCannotSeeOrChangePrivateItems() throws {
        let store = NestStore(ephemeral: true)
        let secret = NestList(title: "Surprise for Mikko", personal: true, items: [ListItem(title: "Tickets")])
        store.board.lists.append(secret)
        let shared = AgentRun(store: store, personal: false)
        XCTAssertFalse(shared.context(question: "", attachedList: secret.id, attachedTask: nil).contains("Surprise"))
        _ = shared.perform("create_task", arguments: #"{"title":"Shared"}"#)
        XCTAssertEqual(store.board.tasks.first { $0.title == "Shared" }?.personal, false)

        let mine = AgentRun(store: store, personal: true)
        XCTAssertTrue(mine.context(question: "", attachedList: nil, attachedTask: nil).contains("Surprise"))
        _ = mine.perform("create_list", arguments: #"{"title":"Gift ideas","items":[{"title":"Book"}]}"#)
        XCTAssertEqual(store.board.lists.first { $0.title == "Gift ideas" }?.personal, true)
    }

    func testBadCallsExplainThemselvesAndChangeNothing() {
        let store = NestStore(ephemeral: true)
        let before = store.board.tasks
        let run = AgentRun(store: store, personal: false)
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
        let run = AgentRun(store: store, personal: false)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        let created = run.perform("create_task", arguments: #"{"title":"Plan trip","steps":["Book train","Pack"]}"#)
        XCTAssertTrue(created.contains(".1 Book train"), created)
        let ref = String(created.dropFirst("Created ".count).prefix { $0 != "." })
        _ = run.perform("edit_steps", arguments: #"{"task":"\#(ref)","tick":["\#(ref).1"],"remove":["\#(ref).2"],"add":["Buy snacks"]}"#)
        let task = try XCTUnwrap(store.board.tasks.first { $0.title == "Plan trip" })
        XCTAssertEqual(task.steps.map(\.title), ["Book train", "Buy snacks"])
        XCTAssertEqual(task.steps.map(\.done), [true, false])
    }

    func testRoutinesCanBeCreatedChangedFinishedAndUndone() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board.routines
        let run = AgentRun(store: store, personal: false)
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

        var line = ChatLine(author: "Huushold", text: "Done.", personal: false, assistant: true)
        line.actions = try XCTUnwrap(run.log())
        store.board.messages.append(line)
        store.undoActions(of: line.id)
        XCTAssertEqual(store.board.routines, original)
    }

    func testAreasFollowTheOwnershipRules() throws {
        let store = NestStore(ephemeral: true)
        let theirs = Area(title: "Garden", icon: "leaf", owner: store.partner)
        let offered = Area(title: "Pets", icon: "pawprint", owner: store.partner, offeredTo: store.me)
        store.board.areas += [theirs, offered]
        store.board.tasks.append(NestTask(title: "Walk the dog", owner: store.partner, area: "Pets"))
        let run = AgentRun(store: store, personal: false)
        let context = run.context(question: "", attachedList: nil, attachedTask: nil)
        let garden = ref("Garden", in: context)
        let pets = ref("Pets", in: context)

        XCTAssertTrue(run.perform("update_area", arguments: #"{"area":"\#(garden)","title":"Yard"}"#).contains("Only \(store.partner)"))
        XCTAssertTrue(run.perform("create_task", arguments: #"{"title":"Mow","area":"Lawn"}"#).contains("no area"))

        XCTAssertEqual(run.perform("answer_area_offer", arguments: #"{"area":"\#(pets)","accept":true}"#), "Accepted.")
        XCTAssertEqual(store.board.areas[id: offered.id]?.owner, store.me)
        XCTAssertEqual(store.board.tasks.first { $0.title == "Walk the dog" }?.owner, store.me)

        XCTAssertEqual(run.perform("update_area", arguments: #"{"area":"\#(pets)","title":"Animals"}"#), "Updated.")
        XCTAssertEqual(store.board.tasks.first { $0.title == "Walk the dog" }?.area, "Animals", "tasks follow a rename")
        XCTAssertTrue(run.perform("delete_area", arguments: #"{"area":"\#(pets)"}"#).contains("still has tasks"))

        let made = run.perform("create_area", arguments: #"{"title":"Bills","icon":"house"}"#)
        let bills = String(made.dropFirst("Created ".count).dropLast())
        XCTAssertTrue(run.perform("create_area", arguments: #"{"title":"bills"}"#).contains("already exists"))
        XCTAssertTrue(run.perform("offer_area", arguments: #"{"area":"\#(bills)","offer":true}"#).hasPrefix("Offered"))
        XCTAssertEqual(store.board.areas.first { $0.title == "Bills" }?.offeredTo, store.partner)

        var line = ChatLine(author: "Huushold", text: "Done.", personal: false, assistant: true)
        line.actions = try XCTUnwrap(run.log())
        store.board.messages.append(line)
        store.undoActions(of: line.id)
        XCTAssertEqual(store.board.areas[id: offered.id]?.owner, store.partner)
        XCTAssertEqual(store.board.areas[id: offered.id]?.offeredTo, store.me)
        let dog = try XCTUnwrap(store.board.tasks.first { $0.title == "Walk the dog" })
        XCTAssertEqual(dog.owner, store.partner)
        XCTAssertEqual(dog.area, "Pets")
        XCTAssertFalse(store.board.areas.contains { $0.title == "Bills" })
    }

    func testMemoriesGetTopicsThatReuseExistingSpelling() throws {
        let store = NestStore(ephemeral: true)
        store.board.memories.append(Memory(text: "Lumi naps at 12", topic: "Kids"))
        let run = AgentRun(store: store, personal: false)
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
        let area = Area(title: "Pets", icon: "pawprint", owner: store.me)
        store.board.areas.append(area)
        store.board.tasks.append(NestTask(title: "Walk the dog", owner: store.me, area: "Pets"))
        let run = AgentRun(store: store, personal: false)
        let context = run.context(question: "", attachedList: nil, attachedTask: nil)
        _ = run.perform("update_area", arguments: #"{"area":"\#(ref("Pets", in: context))","title":"Animals"}"#)
        _ = run.perform("remember", arguments: #"{"text":"The vet is open on Saturdays"}"#)
        _ = run.perform("delete_task", arguments: #"{"task":"t999"}"#)
        let log = try XCTUnwrap(run.log())
        XCTAssertEqual(log.lines.count, 2)
        XCTAssertEqual(log.link(at: 0), AgentLog.Link(kind: .area, id: area.id), "a rename links to the area, not its tasks")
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
        let run = AgentRun(store: store, personal: false)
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
        var line = ChatLine(author: "Huushold", text: "Done.", personal: false, assistant: true)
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
        let run = AgentRun(store: NestStore(ephemeral: true), personal: false)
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
        var line = ChatLine(author: "Huushold", text: "Done.", personal: false, assistant: true)
        line.actions = AgentLog(lines: ["Added"], changes: [], events: ["elsewhere"])
        store.board.messages.append(line)
        store.removeEvent = { _ in false }
        store.undoActions(of: line.id)
        XCTAssertTrue(store.message?.contains("Calendar app") ?? false)
    }
}
