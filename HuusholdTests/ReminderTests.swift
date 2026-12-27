import XCTest

@testable import Huushold

@MainActor
final class ReminderTests: XCTestCase {
    /// Wednesday 23 December 2026 in local time.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 23) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    // MARK: Alerts

    func testOnlyMyOpenTasksAheadGetAnAlertSoonestFirst() {
        let now = at(12)
        let tasks = [
            NestTask(title: "Later", owner: "Anna", due: at(9, day: 24)),
            NestTask(title: "Soon", owner: "Anna", due: at(18)),
            NestTask(title: "Legacy private task", owner: "Anna", personal: true, due: at(19)),
            NestTask(title: "Partner's", owner: "Mikko", due: at(18)),
            NestTask(title: "Passed", owner: "Anna", due: at(11)),
            NestTask(title: "Done", owner: "Anna", due: at(18), completed: now),
            NestTask(title: "Undated", owner: "Anna"),
        ]
        XCTAssertEqual(TaskAlert.plan(tasks, for: "Anna", now: now).map(\.title), ["Soon", "Later"])
        XCTAssertEqual(TaskAlert.plan(tasks, for: "Mikko", now: now).map(\.title), ["Partner's"])
    }

    func testAlertsStayUnderTheSystemLimitAndMidnightMeansMorning() {
        let now = at(12)
        let many = (1...100).map { NestTask(title: "\($0)", owner: "Anna", due: now.addingTimeInterval(Double(101 - $0) * 60)) }
        let plan = TaskAlert.plan(many, for: "Anna", now: now)
        XCTAssertEqual(plan.count, 60)
        XCTAssertEqual(plan.first?.title, "100")
        let day = TaskAlert.plan([NestTask(title: "Day", owner: "Anna", due: at(0, day: 24))], for: "Anna", now: now)
        XCTAssertEqual(day.first?.at, at(9, day: 24))
        XCTAssertEqual(TaskAlert.task(in: day[0].id), day[0].task)
        XCTAssertNil(TaskAlert.task(in: "something-else"))
    }

    func testANewDueDateStartsAheadButStaysToday() {
        XCTAssertEqual(TaskEditor.nextHour(after: at(14, 37)), at(15))
        XCTAssertEqual(TaskEditor.nextHour(after: at(23, 20)), at(23, 20))
    }

    // MARK: What was said

    func testSpokenTimes() {
        let cases: [(String, Date, String, Date?)] = [
            ("take the cake out at six", at(16), "Take the cake out", at(18)),
            ("take the cake out at six", at(4), "Take the cake out", at(6)),
            ("take the cake out at 6", at(19), "Take the cake out", at(6, day: 24)),
            ("remind me to call mum at half past seven", at(16), "Call mum", at(19, 30)),
            ("Take the cake out in 20 minutes.", at(16), "Take the cake out", at(16, 20)),
            ("in an hour check the oven", at(16), "Check the oven", at(17)),
            ("check the oven in half an hour", at(16), "Check the oven", at(16, 30)),
            ("check the dough in an hour and a half", at(16), "Check the dough", at(17, 30)),
            ("water the plants in two days", at(16), "Water the plants", at(16, day: 25)),
            ("bins out at 18:30", at(16), "Bins out", at(18, 30)),
            ("bins out at 6:30", at(16), "Bins out", at(18, 30)),
            ("feed the cat at 12", at(16), "Feed the cat", at(0, day: 24)),
            ("buy tickets for Sunday", at(16), "Buy tickets for Sunday", nil),
            ("buy 2 litres of milk", at(16), "Buy 2 litres of milk", nil),
            ("look at 3 flats", at(16), "Look at 3 flats", nil),
            ("call mum", at(16), "Call mum", nil),
            ("at six", at(16), "", at(18)),
        ]
        for (text, now, title, due) in cases {
            let result = SpokenReminder.parse(text, now: now)
            XCTAssertEqual(result.title, title, text)
            XCTAssertEqual(result.due, due, text)
        }
    }

    /// The system's detector works from the real clock, so these are relative to it.
    func testSpokenDays() throws {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now))!
        func hour(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: tomorrow)! }
        for (text, title, due) in [
            ("call mum tomorrow", "Call mum", hour(9)),
            ("call mum tomorrow at nine", "Call mum", hour(9)),
            ("call mum tomorrow at 6 pm", "Call mum", hour(18)),
            ("tomorrow at 14:00 call mum", "Call mum", hour(14)),
        ] {
            let result = SpokenReminder.parse(text)
            XCTAssertEqual(result.title, title, text)
            XCTAssertEqual(result.due, due, text)
        }
        let friday = try XCTUnwrap(SpokenReminder.parse("pay the rent on Friday").due)
        XCTAssertEqual(calendar.component(.weekday, from: friday), 6)
        XCTAssertEqual(calendar.component(.hour, from: friday), 9)
        XCTAssertGreaterThan(friday, .now)
    }

    func testAReminderBecomesMyHouseholdTaskAndTheAnswerSaysIfNoAlertWillCome() throws {
        let store = NestStore(ephemeral: true)
        let task = try SpokenActions.addReminder("Take the cake out", at: at(18), store: store)
        XCTAssertEqual(store.board.tasks.first, task)
        XCTAssertEqual(task.owner, store.me)
        XCTAssertFalse(task.personal)
        func answer(_ enabled: Bool, _ allowed: Bool, _ asked: Bool) -> String {
            SpokenActions.confirmation(task.title, at: at(18), enabled: enabled, allowed: allowed, asked: asked, now: at(16))
        }
        XCTAssertTrue(answer(true, true, true).hasPrefix("Saved: Take the cake out, today at"))
        XCTAssertFalse(answer(true, true, true).contains("alert"))
        XCTAssertTrue(answer(true, false, false).contains("Open Huushold once"))
        XCTAssertTrue(answer(true, false, true).contains("Settings"))
        XCTAssertTrue(answer(false, true, true).contains("turned off"))
    }

    // MARK: Lists and today

    func testSpokenItemsAreSplitByListKind() {
        XCTAssertEqual(SpokenActions.items(in: "milk, eggs and coffee", kind: .groceries), ["Milk", "Eggs", "Coffee"])
        XCTAssertEqual(SpokenActions.items(in: "Add milk and eggs.", kind: .groceries), ["Milk", "Eggs"])
        XCTAssertEqual(SpokenActions.items(in: "milk, eggs, and coffee", kind: .packing), ["Milk", "Eggs", "Coffee"])
        XCTAssertEqual(SpokenActions.items(in: "wrap and label the gifts", kind: .checklist), ["Wrap and label the gifts"])
        XCTAssertEqual(SpokenActions.items(in: " , ", kind: .groceries), [])
    }

    func testAddingByVoiceUsesHouseholdListsOnly() throws {
        let store = NestStore(ephemeral: true)
        let hidden = NestList(title: "Legacy gift ideas", personal: true)
        store.board.lists.append(hidden)
        let lists = SpokenActions.lists(store)
        XCTAssertEqual(lists.first?.title, "Groceries")
        XCTAssertFalse(lists.contains { $0.personal || $0.kind == .schedule || $0.kind == .template })

        let groceries = try XCTUnwrap(lists.first)
        let answer = try SpokenActions.add("milk, clementines and rye bread", to: groceries.id, store: store)
        XCTAssertEqual(answer, "Added Milk, Clementines, and Rye bread to Groceries.")
        let items = try XCTUnwrap(store.board.lists[id: groceries.id]).items
        XCTAssertEqual(items.first { $0.title == "Milk" }?.section, "Chilled")
        XCTAssertEqual(items.first { $0.title == "Clementines" }?.detail, "7×", "adds to the entry already there")

        XCTAssertThrowsError(try SpokenActions.add("a watch", to: hidden.id, store: store))
        XCTAssertEqual(store.board.lists[id: hidden.id], hidden)
    }

    func testTodayReadsHouseholdItemsAndNeverPrivateOnes() throws {
        let store = NestStore(ephemeral: true)
        store.board.routines = []
        store.board.tasks = [
            NestTask(title: "Secret gift", owner: store.me, personal: true, due: .now),
            NestTask(title: "Next month", owner: store.me, due: .now.addingTimeInterval(30 * 86_400)),
        ]
        XCTAssertEqual(try SpokenActions.today(store), "Nothing is due today.")
        store.board.tasks += [
            NestTask(title: "Return the skis", owner: store.partner, due: .now),
            NestTask(title: "Renew passport", owner: store.me, due: .now.addingTimeInterval(-3 * 86_400)),
        ]
        store.board.routines = [Routine(title: "Vacuum", room: "Hall", owner: store.me)]
        let text = try SpokenActions.today(store)
        XCTAssertTrue(text.hasPrefix("3 things for today. Renew passport, overdue. Return the skis at "), text)
        XCTAssertTrue(text.contains("for \(store.partner)"))
        XCTAssertTrue(text.contains("Vacuum"))
        XCTAssertFalse(text.contains("Secret"))
        XCTAssertTrue(try SpokenActions.today(store, limit: 1).hasSuffix("And 2 more in Huushold."))
    }
}
