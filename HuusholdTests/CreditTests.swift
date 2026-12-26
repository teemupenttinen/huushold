import XCTest

@testable import Huushold

@MainActor
final class CreditTests: XCTestCase {
    private func household(_ tasks: NestTask...) -> NestStore {
        let store = NestStore(ephemeral: true)
        store.board.tasks = tasks
        return store
    }

    func testTheOneWhoTicksThePartnersTaskGetsTheCredit() throws {
        let task = NestTask(title: "Bins", owner: "Mikko", steps: [WorkStep(title: "Glass", owner: "Mikko")])
        let store = household(task)
        store.complete(task)
        var done = try XCTUnwrap(store.board.tasks[id: task.id])
        XCTAssertEqual([done.owner, done.doer, done.steps[0].doneBy], ["Mikko", "Anna", "Anna"])
        XCTAssertFalse(done.canThank("Mikko"), "Anna isn't asked to thank Mikko for what Anna did")
        XCTAssertTrue(done.canThank("Anna"), "on Mikko's phone it's the other way round")
        store.thank(task.id)
        XCTAssertNil(store.board.tasks[id: task.id]?.thankedBy)

        // Ticked for him.
        store.board.tasks[id: task.id]?.credit("Mikko")
        done = try XCTUnwrap(store.board.tasks[id: task.id])
        XCTAssertEqual([done.doer, done.steps[0].doneBy], ["Mikko", "Mikko"])
        store.thank(task.id)
        XCTAssertEqual(store.board.tasks[id: task.id]?.thankedBy, "Anna")
        store.board.tasks[id: task.id]?.credit("Anna")
        XCTAssertNil(store.board.tasks[id: task.id]?.thankedBy)

        store.reopen(task.id)
        XCTAssertEqual(store.board.tasks, [task])
    }

    func testAStepThePartnerDidCanBeThanked() throws {
        var task = NestTask(title: "Party", owner: "Anna", steps: [WorkStep(title: "Cake", owner: "Anna"), WorkStep(title: "Candles", owner: "Anna")])
        task.steps[0].tick(true, by: "Mikko")
        let store = household(task)
        store.complete(task)
        let done = try XCTUnwrap(store.board.tasks[id: task.id])
        XCTAssertEqual(done.steps.map(\.doneBy), ["Mikko", "Anna"])
        XCTAssertTrue(done.canThank("Mikko"))
    }

    func testOldAndPrivateTasksAskForNoThanks() throws {
        let json = #"{"id":"\#(UUID())","title":"Old","owner":"Mikko","personal":false,"area":"Household","notes":"","steps":[{"id":"\#(UUID())","title":"Step","owner":"Mikko","done":true}],"created":0,"completed":5,"repeatDays":0}"#
        let old = try JSONDecoder().decode(NestTask.self, from: Data(json.utf8))
        XCTAssertEqual(old.doer, "Mikko")
        XCTAssertFalse(old.canThank("Mikko"), "nobody kept who did it")
        var own = NestTask(title: "Gift", owner: "Anna", personal: true)
        own.finish(by: "Anna", at: .now)
        XCTAssertFalse(own.canThank("Anna"))
    }

    func testAskCanSayThePartnerDidIt() throws {
        let task = NestTask(title: "Bins", owner: "Anna")
        let store = household(task)
        let run = AgentRun(store: store, personal: false)
        let notes = run.context(question: "", attachedList: nil, attachedTask: nil)
        let line = try XCTUnwrap(notes.split(separator: "\n").first { $0.contains("“Bins”") })
        let ref = String(line.split(separator: " ")[0])
        XCTAssertEqual(run.perform("complete_task", arguments: #"{"task":"\#(ref)","done":true,"by":"Mikko"}"#), "Done.")
        XCTAssertEqual(store.board.tasks[0].doer, "Mikko")
        XCTAssertEqual(run.perform("update_task", arguments: #"{"task":"\#(ref)","repeat_months":1}"#), "Updated.")
        XCTAssertEqual(store.board.tasks[0].repeats, .months(1))
        XCTAssertEqual(run.perform("update_task", arguments: #"{"task":"\#(ref)","repeat_days":0}"#), "Updated.")
        XCTAssertEqual(store.board.tasks[0].repeats, .never)
    }
}
