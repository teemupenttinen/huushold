import XCTest

@testable import Huushold

@MainActor
final class BriefingTests: XCTestCase {
    /// Thursday 17 December 2026 at 7:15.
    private let morning = Day.date("2026-12-17")!.addingTimeInterval(7 * 3600 + 15 * 60)

    private func event(_ title: String, hours: Double, notes: String = "") -> DayEvent {
        let start = morning.addingTimeInterval(hours * 3600)
        return DayEvent(id: title, title: title, start: start, end: start.addingTimeInterval(3600), members: ["Anna"], notes: notes)
    }

    private func lines(_ part: Briefing, _ board: Board, _ events: [DayEvent] = []) -> [BriefLine] {
        BriefingLines(part: part, board: board, me: "Anna", partner: "Mikko", events: events, now: morning).lines
    }

    func testAnEmptyMorningIsCalm() {
        XCTAssertEqual(lines(.morning, Board()).map(\.id), ["calm"])
        XCTAssertEqual(lines(.evening, Board()).map(\.id), ["done"])
    }

    func testTheMorningTellsWhatTheDayHolds() {
        var board = Board()
        var help = NestTask(title: "Party", owner: "Mikko")
        help.help = .ask
        var waiting = NestTask(title: "Plumber", owner: "Anna")
        waiting.waiting = morning.addingTimeInterval(-3 * 24 * 3600)
        let secret = NestTask(title: "Gift", owner: "Anna", personal: true, due: morning)
        board.tasks = [NestTask(title: "Call", owner: "Anna", due: morning), NestTask(title: "His", owner: "Mikko", due: morning), secret, help, waiting]
        board.routines = [Routine(title: "Counters", room: "Kitchen", owner: "Anna", minutes: 5)]
        let found = lines(.morning, board, [event("Past", hours: -3), event("Concert", hours: 10, notes: "Hall B\nBring: indoor shoes.")])
        XCTAssertEqual(found.map(\.id), ["event-Concert", "list", "waiting", "cleaning", "help"])
        XCTAssertTrue(found[0].text.contains("indoor shoes"))
        XCTAssertEqual(found[1].text, "Call.")
    }

    func testTheEveningLooksAtTomorrow() {
        var board = Board()
        board.tasks = [NestTask(title: "Photos", owner: "Anna", completed: morning)]
        let found = lines(.evening, board, [event("Trip", hours: 25, notes: "Mukaan: eväät")])
        XCTAssertEqual(found.map(\.id), ["done", "event-Trip", "tonight"])
        XCTAssertTrue(found[0].text.contains("Photos"))
        XCTAssertFalse(found[1].text.contains("eväät"))
        XCTAssertTrue(found[2].text.contains("eväät"))
    }

    func testOnlyPlainWordsAreThingsToBring() {
        XCTAssertEqual(BriefingLines.bring("Bring: a towel"), "a towel")
        XCTAssertEqual(BriefingLines.bring("Hei!\nOta mukaan: pyyhe."), "pyyhe")
        XCTAssertNil(BriefingLines.bring("Address: Main Street 1"))
        XCTAssertNil(BriefingLines.bring("We bring the cake"))
    }

    func testNoticesComeOnlyWhenChosen() throws {
        let name = "briefing-tests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NestStore(ephemeral: true)
        XCTAssertEqual(BriefingNotices.plan(store, now: morning, defaults: defaults), [])
        defaults.set(true, forKey: Briefing.morning.onKey)
        let planned = BriefingNotices.plan(store, now: morning, defaults: defaults)
        XCTAssertEqual(planned.count, BriefingNotices.days - 1, "Today’s time has just passed")
        XCTAssertTrue(planned.allSatisfy { $0.category == .morning && !$0.body.isEmpty })
        defaults.set(480, forKey: Briefing.morning.timeKey)
        XCTAssertEqual(BriefingNotices.plan(store, now: morning, defaults: defaults).first?.at, morning.addingTimeInterval(45 * 60))
    }
}
