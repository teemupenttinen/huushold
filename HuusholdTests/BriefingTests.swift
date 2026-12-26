import XCTest

@testable import Huushold

@MainActor
final class BriefingTests: XCTestCase {
    func testTheLocalBriefingSortsWhatIsDueFromWhatCouldWait() throws {
        let store = NestStore(ephemeral: true)
        let calendar = Calendar.current
        let lastWeek = calendar.date(byAdding: .day, value: -6, to: .now)!
        let inTwoDays = calendar.date(byAdding: .day, value: 2, to: .now)!
        let nextMonth = calendar.date(byAdding: .day, value: 30, to: .now)!
        store.board.tasks += [
            NestTask(title: "Renew passport", owner: store.me, due: lastWeek),
            NestTask(title: "Buy a gift", owner: store.partner, due: inTwoDays),
            NestTask(title: "Plan the summer", owner: store.me, due: nextMonth),
        ]
        let briefing = BriefingMaker.local(store)
        let should = briefing.should.map(\.title)
        let could = briefing.could.map(\.title)

        XCTAssertTrue(should.contains("Renew passport"))
        XCTAssertTrue(briefing.should.first { $0.title == "Renew passport" }!.why.hasPrefix("Overdue"))
        XCTAssertTrue(should.contains("Book the daycare meeting"), "due today")
        XCTAssertTrue(should.contains("Clean the shower"), "a routine due on my turn")
        XCTAssertTrue(could.contains("Buy a gift"))
        XCTAssertEqual(briefing.could.first { $0.title == "Buy a gift" }!.owner, store.partner)
        XCTAssertTrue(could.contains("Change the sheets"), "the partner's routine could be done")
        XCTAssertTrue(could.contains("Shop for Groceries"))
        XCTAssertFalse((should + could).contains("Plan the summer"), "too far away")
        XCTAssertTrue(briefing.items.allSatisfy { $0.link.map(store.exists) ?? false })
        XCTAssertTrue(briefing.intro.hasPrefix("\(briefing.should.count) things to do today"))
    }

    func testTheAIBriefingLinksRefsAndKeepsItemsWithUnknownRefs() throws {
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store, personal: true)
        let notes = run.context(question: "", attachedList: nil, attachedTask: nil)
        let line = try XCTUnwrap(notes.split(separator: "\n").first { $0.contains("“Book the daycare meeting”") })
        let ref = String(line.split(separator: " ")[0])
        let json = """
            {"intro":"A calm day.","items":[
            {"weight":"should","ref":"\(ref)","title":"Book the daycare meeting","why":"Due today","ask":""},
            {"weight":"could","ref":"x42","title":"Plan the Lapland trip","why":"In three weeks","ask":"Make a packing list for Lapland","button":"Make a packing list"},
            {"weight":"could","ref":"\(ref)","title":"Email the teacher","why":"The same task again","ask":""},
            {"weight":"could","ref":"","title":"  ","why":"","ask":""}]}
            """
        let briefing = try BriefingMaker.decode(json, run: run, via: "test")
        XCTAssertEqual(briefing.intro, "A calm day.")
        XCTAssertEqual(briefing.items.count, 2, "empty titles are dropped, and a second item about the same thing")
        let task = try XCTUnwrap(store.board.tasks.first { $0.title == "Book the daycare meeting" })
        XCTAssertEqual(briefing.should.first?.link, AgentLog.Link(kind: .task, id: task.id))
        XCTAssertNil(briefing.should.first?.ask)
        XCTAssertEqual(briefing.should.first?.owner, task.owner)
        XCTAssertNil(briefing.could.first?.link)
        XCTAssertEqual(briefing.could.first?.ask, "Make a packing list for Lapland")
        XCTAssertEqual(briefing.could.first?.button, "Make a packing list")
        XCTAssertThrowsError(try BriefingMaker.decode("not json", run: run, via: "test"))
    }
}
