import XCTest

@testable import Huushold

@MainActor
final class StuckTests: XCTestCase {
    func testOnlyTheTaskAndSharedMemoryAreSent() throws {
        let step = WorkStep(title: "Call them", owner: "Anna")
        var task = NestTask(
            title: "Book the dentist", owner: "Anna", notes: "For Ella", steps: [step], comments: [TaskComment(author: "Mikko", text: "Not on Monday")],
            links: [WebLink("https://example.com/a", title: "Smile", price: "50 €")!])
        let memories = [Memory(text: "Dentist: 09 123"), Memory(text: "Surprise party", personal: true)]
        func input(_ reason: StuckHelp.Reason) throws -> String {
            try XCTUnwrap(StuckHelp.body(reason, task: task, step: step, memories: memories)["input"] as? String)
        }
        let sent = try input(.write)
        for part in ["Book the dentist", "Call them", "For Ella", "Not on Monday", "Smile, 50 €", "Dentist: 09 123"] { XCTAssertTrue(sent.contains(part), part) }
        XCTAssertFalse(sent.contains("Surprise"))
        XCTAssertFalse(try input(.big).contains("Dentist: 09 123"), "splitting needs only the task")
        task.personal = true
        XCTAssertTrue(try input(.choose).contains("Surprise"))
        for reason in StuckHelp.Reason.allCases {
            XCTAssertTrue(JSONSerialization.isValidJSONObject(StuckHelp.body(reason, task: task, step: nil, memories: [])))
        }
    }

    func testAnswersAreChecked() throws {
        XCTAssertEqual(try StuckHelp.decode(.write, #"{"draft":" Hi! "}"#), .ready(.draft("Hi!")))
        XCTAssertThrowsError(try StuckHelp.decode(.write, #"{"draft":" "}"#))
        XCTAssertEqual(try StuckHelp.decode(.find, #"{"known":"09 123","query":""}"#), .lookup(known: "09 123", query: ""))
        XCTAssertThrowsError(try StuckHelp.decode(.find, #"{"known":"","query":""}"#))
        let three = #"{"options":[{"title":"A","why":"a"},{"title":"B","why":"b"},{"title":"C","why":"c"}]}"#
        XCTAssertEqual(try StuckHelp.decode(.choose, three), .ready(.options([.init(title: "A", why: "a"), .init(title: "B", why: "b")])))
        XCTAssertThrowsError(try StuckHelp.decode(.choose, #"{"options":[]}"#))
    }

    func testAChoiceIsKeptInTheDescription() {
        var task = NestTask(title: "Meeting", owner: "Anna")
        task.decide("Tuesday")
        XCTAssertEqual(task.notes, "Chosen: Tuesday")
        task.notes = "Bring the form."
        task.decide("Friday")
        XCTAssertEqual(task.notes, "Bring the form.\nChosen: Friday")
    }
}
