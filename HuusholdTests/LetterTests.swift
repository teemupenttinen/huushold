import XCTest

@testable import Huushold

@MainActor
final class LetterTests: XCTestCase {
    private let names = ["Anna", "Mikko"]
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    func testOneGoAtTheTextLeavesOneEarlierVersion() {
        var letter = Letter(by: "Anna", created: start)
        letter.edit("Hello", by: "Anna", at: at(1))
        XCTAssertTrue(letter.old.isEmpty, "Nothing was there before")
        letter.edit("Hello there", by: "Mikko", at: at(2))
        letter.edit("Hello there, all", by: "Mikko", at: at(3), continuing: "Hello there")
        XCTAssertEqual(letter.old.map(\.text), ["Hello"])
        XCTAssertEqual(letter.old.first?.who, "Anna")
        // Anna saved hers while Mikko was still typing.
        letter.edit("Hi", by: "Anna", at: at(4))
        letter.edit("Hello there, everyone", by: "Mikko", at: at(5), continuing: "Hello there, all")
        XCTAssertEqual(letter.old.map(\.text), ["Hello", "Hello there, all", "Hi"])

        letter.takeBack()
        XCTAssertEqual(letter.text, "Hi")
        XCTAssertEqual(letter.editedBy, "Anna")
        XCTAssertEqual(letter.editedAt, at(4))
        XCTAssertEqual(letter.old.count, 2)
    }

    func testAFieldNobodyTouchedFollowsTheOtherOne() {
        var field = TypedText("Tuesday")
        field.follow("Wednesday")
        XCTAssertEqual(field.now, "Wednesday")
        XCTAssertNil(field.save(), "An untouched field is never saved over a change")
        field.now = "Thursday "
        field.follow("Friday")
        XCTAssertEqual(field.now, "Thursday ")
        XCTAssertEqual(field.save(), "Thursday")
        XCTAssertNil(field.save())
    }

    func testLookingAndSending() {
        var letter = Letter(to: "Daycare", by: "Anna", text: "Hello")
        letter.ask("Mikko")
        XCTAssertEqual(letter.look, "Mikko")
        letter.approve(by: "Mikko")
        XCTAssertNil(letter.look)
        XCTAssertEqual(letter.ok, "Mikko")
        letter.edit("Hello again", by: "Anna")
        XCTAssertNil(letter.ok, "It was said of the earlier text")
        letter.markSent(by: "Anna", at: start)
        XCTAssertEqual(letter.sentBy, "Anna")
        XCTAssertTrue(letter.waiting)
        let days = Calendar.current.date(byAdding: .day, value: 2, to: start)!
        XCTAssertNotEqual(letter.standing(me: "Anna", partner: "Mikko", now: days), letter.standing(me: "Anna", partner: "Mikko", now: start))
    }

    func testWritingWithoutAnAI() {
        var letter = Letter(by: "Anna")
        letter.ideas = [Letter.Idea(who: "Anna", text: "tuesday works"), Letter.Idea(who: "Mikko", text: "Is Thursday full?")]
        letter.text = LetterWork.write.local(letter, names: names)
        XCTAssertTrue(letter.text.contains("Tuesday works. Is Thursday full?"), letter.text)
        XCTAssertTrue(letter.text.contains("Anna") && letter.text.contains("Mikko"))
        XCTAssertEqual(LetterWork.shorter.local(letter, names: names), letter.text, "There is nothing to take away yet")

        let plain = letter.text
        letter.text = LetterWork.warmer.local(letter, names: names)
        XCTAssertNotEqual(letter.text, plain)
        XCTAssertTrue(letter.text.hasSuffix(plain.components(separatedBy: "\n\n").last!), "The names stay last")
        XCTAssertEqual(LetterWork.warmer.local(letter, names: names), letter.text, "Kind words come only once")
        XCTAssertEqual(LetterWork.shorter.local(letter, names: names), plain)
    }

    func testAMessageLeftEmptyIsNotKept() throws {
        let store = NestStore(ephemeral: true)
        store.board.letters = []
        store.startLetter()
        let id = try XCTUnwrap(store.newLetter?.id)
        XCTAssertEqual(store.path.last, .letter(id))
        XCTAssertNotNil(store.letter(id))
        store.leaveLetter(id)
        XCTAssertTrue(store.board.letters.isEmpty)

        store.changeLetter(id) { $0.to = "Daycare" }
        XCTAssertEqual(store.board.letters.map(\.id), [id])
        XCTAssertNil(store.newLetter)
        store.changeLetter(id) { $0.to = "" }
        store.leaveLetter(id)
        XCTAssertTrue(store.board.letters.isEmpty)
    }

    func testATaskOpensItsOwnMessage() throws {
        let store = NestStore(ephemeral: true)
        store.board.letters = []
        let duty = UUID()
        var task = NestTask(title: "Book the meeting", owner: "Anna")
        task.duty = duty
        let first = store.letter(about: task)
        store.changeLetter(first) { $0.to = "Daycare" }
        XCTAssertEqual(store.letter(about: task), first)
        store.changeLetter(first) { $0.markSent(by: "Anna") }
        XCTAssertNotEqual(store.letter(about: task), first, "One that has gone isn’t written again")

        store.startLetter(to: "Daycare", about: "Thursday", ideas: ["A shorter day", " "])
        XCTAssertEqual(store.board.letters.first?.ideas.map(\.text), ["A shorter day"])
    }

    func testWhatTheAIGetsAndGives() throws {
        var letter = Letter(to: "Daycare", about: "The meeting", by: "Anna", text: "Old text")
        letter.ideas = [Letter.Idea(who: "Mikko", text: "Thursday doesn’t work")]
        let write = LetterWriter.request(.write, letter, names: names)
        XCTAssertTrue(write.hasPrefix("Do: write\nFrom: Anna and Mikko\nTo: Daycare"))
        XCTAssertTrue(write.contains("- Mikko: Thursday doesn’t work"))
        XCTAssertFalse(write.contains("Old text"))
        XCTAssertTrue(LetterWriter.request(.warmer, letter, names: names).hasSuffix("Text:\nOld text"))
        XCTAssertEqual(try LetterWriter.decode(#"{"text":" Hi! "}"#), "Hi!")
        XCTAssertThrowsError(try LetterWriter.decode(#"{"text":" "}"#))
        XCTAssertThrowsError(try LetterWriter.decode("Hi!"))
    }
}
