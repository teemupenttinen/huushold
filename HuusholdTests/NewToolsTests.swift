import XCTest

@testable import Huushold

/// The AI's tools for responsibilities, messages, laundry, the week, insurance and people, and routines on weekdays.
@MainActor
final class NewToolsTests: XCTestCase {
    private func ref(_ title: String, in context: String) -> String {
        let line = context.split(separator: "\n").first { $0.contains("“\(title)”") }!
        return String(line.trimmingCharacters(in: .whitespaces).split(separator: " ")[0])
    }
    private func context(_ run: AgentRun) -> String { run.context(question: "", attachedList: nil, attachedTask: nil) }

    /// Puts the run's log in a chat message and undoes it there, like the button does.
    private func undo(_ run: AgentRun, in store: NestStore) throws {
        var line = ChatLine(author: "Huushold", text: "Done.", assistant: true)
        line.actions = try XCTUnwrap(run.log())
        store.board.messages.append(line)
        store.undoActions(of: line.id)
    }

    func testATaskForTheOtherOneBelongsToAResponsibilityAndWaits() throws {
        let store = NestStore(ephemeral: true)
        let duty = Duty(title: "Daycare", owner: store.me)
        store.board.duties = [duty]
        let original = store.board.tasks
        let run = AgentRun(store: store)
        let key = ref("Daycare", in: context(run))
        XCTAssertTrue(key.hasPrefix("o"))

        let created = run.perform(
            "create_task",
            arguments: #"{"title":"Take the toy to daycare","owner":"\#(store.partner)","due":"2030-01-08 07:00","responsibility":"\#(key)","help":"ask","why":"It’s toy day"}"#)
        XCTAssertTrue(created.hasPrefix("Created t"))
        let task = try XCTUnwrap(store.board.tasks.first { $0.title == "Take the toy to daycare" })
        XCTAssertEqual(task.owner, store.partner)
        XCTAssertEqual(task.duty, duty.id)
        XCTAssertEqual(task.help, .ask)
        XCTAssertEqual(task.why, "It’s toy day")

        let line = try XCTUnwrap(context(run).split(separator: "\n").first { $0.contains("“Take the toy to daycare”") })
        XCTAssertTrue(line.contains("responsibility \(key)"))
        XCTAssertTrue(line.contains("help ask"))
        let taskRef = ref("Take the toy to daycare", in: String(line))
        XCTAssertEqual(run.perform("update_task", arguments: #"{"task":"\#(taskRef)","waiting":true,"responsibility":""}"#), "Updated.")
        XCTAssertNotNil(store.board.tasks[id: task.id]?.waiting)
        XCTAssertNil(store.board.tasks[id: task.id]?.duty)
        XCTAssertTrue(run.perform("update_task", arguments: #"{"task":"\#(taskRef)","responsibility":"o99"}"#).hasPrefix("Error"))

        try undo(run, in: store)
        XCTAssertEqual(store.board.tasks, original)
    }

    func testARoutineOnWeekdaysWithAReminderAndAGuide() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board.routines
        let run = AgentRun(store: store)
        _ = context(run)
        let created = run.perform(
            "create_routine",
            arguments: #"{"title":"Mop the floors","room":"Hall","weekdays":["sat","mon"],"remind":"10:00","guide":{"take":["Mop"],"steps":[{"title":"Hall","how":"Damp","quick":true}]}}"#)
        XCTAssertTrue(created.hasPrefix("Created r"))
        let routine = try XCTUnwrap(store.board.routines.last)
        XCTAssertEqual(routine.weekdays, [0, 5])
        XCTAssertEqual(routine.remind, 600)
        XCTAssertEqual(routine.guide?.steps.map(\.title), ["Hall"])
        XCTAssertEqual(routine.guide?.steps.first?.quick, true)
        let notes = context(run)
        XCTAssertTrue(notes.contains("on mon, sat, reminder 10:00"))
        XCTAssertTrue(notes.contains("has a guide"))

        let key = ref("Mop the floors", in: notes)
        XCTAssertEqual(run.perform("update_routine", arguments: #"{"routine":"\#(key)","interval_days":10,"remind":"","heavy":true,"refill":true}"#), "Updated.")
        let changed = try XCTUnwrap(store.board.routines[id: routine.id])
        XCTAssertNil(changed.weekdays)
        XCTAssertEqual(changed.interval, 10)
        XCTAssertNil(changed.remind)
        XCTAssertTrue(changed.isHeavy())
        XCTAssertEqual(changed.refill, true)
        XCTAssertNotNil(changed.guide)
        XCTAssertTrue(run.perform("update_routine", arguments: #"{"routine":"\#(key)","weekdays":["someday"]}"#).hasPrefix("Error"))
        XCTAssertTrue(run.perform("update_routine", arguments: #"{"routine":"\#(key)","remind":"25:00"}"#).hasPrefix("Error"))

        try undo(run, in: store)
        XCTAssertEqual(store.board.routines, original)
    }

    func testResponsibilitiesAreSavedChangedAndDeleted() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board.duties
        let run = AgentRun(store: store)
        _ = context(run)
        XCTAssertTrue(run.perform("save_responsibility", arguments: #"{"title":"Hobbies","owner":"\#(store.partner)","icon":"bag","pieces":["Pack the bag"]}"#).hasPrefix("Saved as o"))
        let duty = try XCTUnwrap(store.board.duties.last)
        XCTAssertEqual([duty.title, duty.owner, duty.icon], ["Hobbies", store.partner, "bag"])
        let key = ref("Hobbies", in: context(run))
        XCTAssertTrue(run.perform("save_responsibility", arguments: #"{"responsibility":"\#(key)","heavy":true}"#).hasPrefix("Saved"))
        XCTAssertEqual(store.board.duties[id: duty.id]?.heavy, true)
        XCTAssertEqual(store.board.duties[id: duty.id]?.pieces, ["Pack the bag"])
        XCTAssertTrue(run.perform("save_responsibility", arguments: "{}").hasPrefix("Error"))
        try undo(run, in: store)
        XCTAssertEqual(store.board.duties, original)

        store.board.duties = [duty]
        let second = AgentRun(store: store)
        let again = ref("Hobbies", in: context(second))
        XCTAssertEqual(second.perform("delete_record", arguments: #"{"ref":"\#(again)"}"#), "Deleted.")
        XCTAssertTrue(store.board.duties.isEmpty)
        try undo(second, in: store)
        XCTAssertEqual(store.board.duties, [duty])
    }

    func testAMessageIsWrittenTogetherAndNeverSent() throws {
        let store = NestStore(ephemeral: true)
        let original = store.board.letters
        let run = AgentRun(store: store)
        _ = context(run)
        XCTAssertTrue(run.perform("save_message", arguments: "{}").hasPrefix("Error"))
        let saved = run.perform("save_message", arguments: #"{"to":"Daycare","about":"Thursday","ideas":["Picked up at two"],"text":"Hi"}"#)
        XCTAssertTrue(saved.contains("hasn’t been sent"))
        let letter = try XCTUnwrap(store.board.letters.first { $0.about == "Thursday" })
        XCTAssertNil(letter.sent)
        XCTAssertEqual(letter.ideas.map(\.who), [store.me])

        store.board.letters[id: letter.id]?.ok = store.partner
        let key = ref("Thursday", in: context(run))
        XCTAssertTrue(key.hasPrefix("q"))
        XCTAssertTrue(run.perform("save_message", arguments: #"{"message":"\#(key)","ideas":["Picked up at two"],"text":"Hello"}"#).hasPrefix("Saved"))
        let edited = try XCTUnwrap(store.board.letters[id: letter.id])
        XCTAssertEqual(edited.text, "Hello")
        XCTAssertEqual(edited.old.map(\.text), ["Hi"])
        XCTAssertEqual(edited.ideas.count, 1)
        XCTAssertNil(edited.ok, "The new text hasn’t been read by the other one.")
        try undo(run, in: store)
        XCTAssertEqual(store.board.letters, original)

        var sent = Letter(to: "Daycare", about: "Friday", by: store.me)
        (sent.sent, sent.waiting) = (Date(), true)
        store.board.letters = [sent]
        let second = AgentRun(store: store)
        let sentRef = ref("Friday", in: context(second))
        XCTAssertTrue(second.perform("save_message", arguments: #"{"message":"\#(sentRef)","text":"New"}"#).hasPrefix("Error"))
        XCTAssertEqual(store.board.letters, [sent])
    }

    func testLaundryIsTakenInPartsAndUndone() throws {
        let store = NestStore(ephemeral: true)
        store.board.laundry = nil
        let empty = AgentRun(store: store)
        XCTAssertFalse(context(empty).contains("Laundry:"))
        XCTAssertTrue(empty.perform("update_laundry", arguments: #"{"parts":["fold"],"by":"\#(store.partner)"}"#).hasPrefix("Error"))
        XCTAssertTrue(empty.perform("update_laundry", arguments: #"{"owner":"\#(store.me)","days":["tue"]}"#).hasPrefix("Updated"))
        XCTAssertEqual(store.board.laundry?.days, [1])
        try undo(empty, in: store)
        XCTAssertNil(store.board.laundry)

        let laundry = Laundry(owner: store.me)
        store.board.laundry = laundry
        let run = AgentRun(store: store)
        _ = context(run)
        XCTAssertTrue(run.perform("update_laundry", arguments: #"{"parts":["fold"],"by":"\#(store.partner)","stage":"washing"}"#).hasPrefix("Updated"))
        XCTAssertEqual(store.board.laundry?.steps.first { $0.id == .fold }?.by, store.partner)
        XCTAssertEqual(store.board.laundry?.stage, .washing)
        XCTAssertNotNil(store.board.laundry?.ready)
        let log = try XCTUnwrap(run.log())
        XCTAssertEqual(log.changes.map(\.kind), [.laundry])
        let link = try XCTUnwrap(log.link(at: 0))
        XCTAssertTrue(store.exists(link))
        try undo(run, in: store)
        XCTAssertEqual(store.board.laundry, laundry)

        // What someone did since stays.
        let late = AgentRun(store: store)
        _ = context(late)
        XCTAssertTrue(late.perform("update_laundry", arguments: #"{"stage":"drying"}"#).hasPrefix("Updated"))
        var line = ChatLine(author: "Huushold", text: "Done.", assistant: true)
        line.actions = try XCTUnwrap(late.log())
        store.board.messages.append(line)
        store.board.laundry?.owner = store.partner
        store.undoActions(of: line.id)
        XCTAssertEqual(store.board.laundry?.stage, .drying)
    }

    func testTheWeekIsSaidInOnesOwnWords() throws {
        let store = NestStore(ephemeral: true)
        store.board.weekNotes = []
        let duty = Duty(title: "Parties", owner: store.me)
        store.board.duties = [duty]
        let routine = try XCTUnwrap(store.board.routines.first)
        let run = AgentRun(store: store)
        let notes = context(run)
        let (dutyRef, routineRef) = (ref("Parties", in: notes), ref(routine.title, in: notes))
        XCTAssertTrue(run.perform("say_week", arguments: #"{"words":"Heavy","heavy":["t99"]}"#).hasPrefix("Error"))
        XCTAssertTrue(store.board.weekNotes.isEmpty)
        XCTAssertEqual(run.perform("say_week", arguments: #"{"words":"Heavy, the birthday","heavy":["\#(dutyRef)","\#(routineRef)"]}"#), "Saved.")
        XCTAssertEqual(store.board.weekNote(by: store.me)?.words, "Heavy, the birthday")
        XCTAssertEqual(store.board.duties[id: duty.id]?.heavy, true)
        XCTAssertEqual(store.board.routines[id: routine.id]?.isHeavy(), true)
        XCTAssertEqual(run.lines.count, 3)
        XCTAssertEqual(run.log()?.link(at: 1)?.kind, .duty)
        XCTAssertEqual(run.log()?.link(at: 2)?.kind, .routine)
        XCTAssertTrue(context(run).contains("\(store.me): Heavy, the birthday"))
        try undo(run, in: store)
        XCTAssertTrue(store.board.weekNotes.isEmpty)
        XCTAssertEqual(store.board.duties, [duty])
        XCTAssertEqual(store.board.routines[id: routine.id], routine)

        // Last week's words aren't this week's.
        store.board.weekNotes = [WeekNote(by: store.partner, words: "Busy at work", at: Date().addingTimeInterval(-8 * 24 * 3600))]
        XCTAssertFalse(context(AgentRun(store: store)).contains("Busy at work"))
    }

    func testAnAffairKeepsItsDateAndUndoTakesBoth() throws {
        let store = NestStore(ephemeral: true)
        let (affairs, dates) = (store.board.affairs, store.board.dates)
        let run = AgentRun(store: store)
        _ = context(run)
        XCTAssertTrue(run.perform("save_affair", arguments: #"{"title":"Boat insurance"}"#).hasPrefix("Error"))
        XCTAssertTrue(run.perform("save_affair", arguments: #"{"group":"insurance","title":"Boat insurance","price":120.5,"yearly":true,"due":"2030-03-01"}"#).hasPrefix("Saved as a"))
        let affair = try XCTUnwrap(store.board.affairs.first { $0.title == "Boat insurance" })
        XCTAssertEqual(affair.price, 120.5)
        let date = try XCTUnwrap(store.board.dates[id: affair.id])
        XCTAssertEqual(date.kind, .insurance)
        XCTAssertEqual([date.day, "\(date.lead)", "\(date.years)"], ["2030-03-01", "30", "1"])

        let key = ref("Boat insurance", in: context(run))
        XCTAssertTrue(run.perform("save_affair", arguments: #"{"affair":"\#(key)","due":""}"#).hasPrefix("Saved"))
        XCTAssertNil(store.board.dates[id: affair.id])
        XCTAssertEqual(store.board.affairs[id: affair.id]?.price, 120.5)
        try undo(run, in: store)
        XCTAssertEqual(store.board.affairs, affairs)
        XCTAssertEqual(store.board.dates, dates)
    }

    func testDetailsAreSharedOnlyWhenTheHomeAllowsIt() throws {
        let store = NestStore(ephemeral: true)
        var affair = Affair(group: .insurance, title: "Car insurance", company: "Example Mutual", price: 612, due: "2030-05-18", owner: store.me)
        affair.notes = "Policy in the folder"
        store.board.affairs = [affair]
        store.board.dates = [KeyDate(id: affair.id, title: affair.title, kind: .insurance, day: "2030-05-18", notes: "Ask for an offer")]
        store.board.people = [Person(name: "Ella", facts: [Person.Fact(name: "Shoe size", value: "28")])]
        var duty = Duty(title: "Clothes", owner: store.me)
        duty.know = "Size 128"
        store.board.duties = [duty]
        store.board.setup = nil

        let run = AgentRun(store: store)
        let notes = context(run)
        XCTAssertTrue(notes.contains("“Car insurance” · ends or renews 2030-05-18"))
        for secret in ["Example Mutual", "612", "Policy in the folder", "Ask for an offer", "Shoe size", "Size 128"] {
            XCTAssertFalse(notes.contains(secret), secret)
        }
        XCTAssertTrue(run.perform("save_person_fact", arguments: #"{"person":"Ella","name":"Shoe size","value":"29"}"#).hasPrefix("Error"))
        XCTAssertEqual(store.board.people.first?.facts.first?.value, "28")

        let coming = Coming(
            key: "date|x", source: .date(affair.id), kind: .insurance, title: affair.title, date: Date().addingTimeInterval(20 * 24 * 3600), lead: 30,
            notes: "Ask for an offer")
        let input = AheadInput(coming: [coming], events: [], declined: [], now: Date())
        XCTAssertFalse(AheadWriter.prompt(input, store: store, known: AheadWriter.known(input), run: AgentRun(store: store)).contains("Ask for an offer"))

        var setup = HomeSetup()
        setup.detailsToAI = true
        store.board.setup = setup
        let allowed = AgentRun(store: store)
        let more = context(allowed)
        for detail in ["Example Mutual", "612", "Policy in the folder", "Shoe size 28", "Size 128"] { XCTAssertTrue(more.contains(detail), detail) }
        XCTAssertTrue(AheadWriter.prompt(input, store: store, known: AheadWriter.known(input), run: AgentRun(store: store)).contains("Ask for an offer"))
        let people = store.board.people
        XCTAssertEqual(allowed.perform("save_person_fact", arguments: #"{"person":"ella","name":"shoe size","value":"29"}"#), "Saved.")
        XCTAssertEqual(store.board.people.first?.facts.map(\.value), ["29"])
        try undo(allowed, in: store)
        XCTAssertEqual(store.board.people, people)
    }

    func testAWeekdayRoutineIsUnderstoodWithoutAnAI() throws {
        let finnish = try XCTUnwrap(SpokenReminder.routine("Imurointi lauantaisin kello kymmenen"))
        XCTAssertEqual(finnish.title, "Imurointi")
        XCTAssertEqual(finnish.days, [5])
        XCTAssertEqual(finnish.remind, 600)
        let english = try XCTUnwrap(SpokenReminder.routine("Mop the hall on Mondays and Thursdays at six"))
        XCTAssertEqual(english.title, "Mop the hall")
        XCTAssertEqual(english.days, [0, 3])
        XCTAssertEqual(english.remind, 18 * 60)
        XCTAssertEqual(SpokenReminder.routine("Lisää kukkien kastelu joka keskiviikko")?.days, [2])
        XCTAssertNil(SpokenReminder.routine("Lisää kukkien kastelu joka keskiviikko")?.remind)
        XCTAssertNil(SpokenReminder.routine("Mitä lauantaisin tehdään?"))
        XCTAssertNil(SpokenReminder.routine("Buy tickets for Saturday"))
        XCTAssertNil(SpokenReminder.routine("Lauantaisin"))

        let store = NestStore(ephemeral: true)
        let original = store.board.routines
        let reply = LocalAssistant.answer("Mop the hall every Saturday at 10", scope: AskScope(board: store.board, context: ChatContext()))
        let card = try XCTUnwrap(reply.suggestion)
        XCTAssertEqual(card.kind, .routine)
        let line = ChatLine(author: "Huushold", text: reply.text, assistant: true, suggestion: card)
        store.board.messages.append(line)
        try store.board.review(message: line.id, draft: card, me: store.me)
        let routine = try XCTUnwrap(store.board.routines.last)
        XCTAssertEqual(routine.title, "Mop the hall")
        XCTAssertEqual(routine.weekdays, [5])
        XCTAssertEqual(routine.remind, 600)
        let applied = try XCTUnwrap(store.board.messages[id: line.id]?.suggestion)
        try store.board.review(message: line.id, draft: applied, me: store.me, undo: true)
        XCTAssertEqual(store.board.routines, original)
    }
}
