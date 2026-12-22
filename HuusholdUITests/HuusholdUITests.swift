import XCTest

@MainActor
final class HuusholdUITests: XCTestCase {
    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
    /// Overrides what a developer chose in this simulator, such as Claude on the Mac or their calendars.
    static let cleanSettings = ["-ask.source", "local", "-dev.localClaude", "NO", "-calendar.selected", "()", "-ask.agentAgreed", "NO", "-calendar.mode", "month"]

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-uitest"] + Self.cleanSettings
        app.launch()
        XCTAssertTrue(app.buttons["tab.Lists"].waitForExistence(timeout: 8))
        return app
    }

    func testNavigationAndPrivateAsk() {
        let app = launch()
        XCTAssertTrue(app.buttons["capture"].isHittable)
        snapshot("nest-today")
        app.buttons["tab.Home"].tap()
        XCTAssertTrue(app.buttons["Plan a 30-minute reset"].waitForExistence(timeout: 4))
        app.buttons["Manage areas"].tap()
        XCTAssertTrue(app.staticTexts["Your household"].waitForExistence(timeout: 4))
        app.buttons["ask"].tap()
        app.buttons["Private"].tap()
        XCTAssertTrue(app.staticTexts["Only you can see this chat"].waitForExistence(timeout: 4))
        app.buttons["Plan a surprise gift"].tap()
        XCTAssertTrue(app.buttons["Add to list"].waitForExistence(timeout: 4))
        snapshot("nest-private")
        app.buttons["Add to list"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 4))
        app.buttons["Household"].tap()
        XCTAssertFalse(app.buttons["Undo"].exists)
    }

    func testChristmasLinkAndUndo() {
        let app = launch()
        app.buttons["tab.Lists"].tap()
        let christmas = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Christmas 2026'")).firstMatch
        XCTAssertTrue(christmas.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["New list"].isHittable)
        snapshot("nest-lists")
        christmas.tap()
        XCTAssertTrue(
            app.staticTexts["Pick up the cake"].waitForExistence(timeout: 5)
                || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pick up the cake'")).count > 0)
        app.buttons["ask"].tap()
        XCTAssertTrue(app.buttons["Check the schedule"].waitForExistence(timeout: 4))
        snapshot("nest-ask")
        app.buttons["Check the schedule"].tap()
        XCTAssertTrue(app.buttons["Link to day"].waitForExistence(timeout: 5))
        snapshot("nest-review")
        app.buttons["Link to day"].tap()
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Link to day"].waitForExistence(timeout: 5))
    }

    func testAccountSettings() {
        let app = launch()
        app.buttons["Household settings"].tap()
        let connect = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sign in with ChatGPT'")).firstMatch
        XCTAssertTrue(connect.waitForExistence(timeout: 4))
        connect.tap()
        XCTAssertTrue(app.staticTexts["What stays private"].waitForExistence(timeout: 5))
        snapshot("nest-account")
    }

    func testCaptureAndComplete() {
        let app = launch()
        app.buttons["capture.open"].tap()
        let note = app.descendants(matching: .any)["capture.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("Book the cabin")
        app.buttons["Review tasks"].tap()
        app.buttons["Add to Today"].tap()
        let done = app.buttons["Complete Book the cabin"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        snapshot("nest-completion")
        XCTAssertTrue(app.staticTexts["All done!"].waitForExistence(timeout: 5))
        app.buttons["Undo completion"].tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
    }

    func testFeedbackNotesCanBeWrittenAnywhereAndCopied() {
        let app = launch()
        app.buttons["Household settings"].tap()
        let toggle = app.switches["settings.devnotes"]
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        toggle.switches.firstMatch.tap()
        let button = app.buttons["devnotes.button"]
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        app.buttons["Done"].firstMatch.tap()

        app.buttons["tab.Lists"].tap()
        app.buttons["ask"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 4), "The button shows over the chat sheet too")
        button.tap()
        let text = app.textFields["devnotes.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Where: Lists › Ask Huushold"].exists)
        text.typeText("Send button is hard to reach")
        snapshot("devnotes-editor")
        app.buttons["devnotes.save"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 4))

        button.press(forDuration: 1.0)
        XCTAssertTrue(app.staticTexts["Send button is hard to reach"].waitForExistence(timeout: 5))
        app.buttons["devnotes.copy"].tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 3))
        snapshot("devnotes-list")
    }

    func testBrainDumpToMemoryAndSearch() {
        let app = launch()
        app.buttons["capture.open"].tap()
        let note = app.descendants(matching: .any)["capture.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("Gate code is 4512\nLumi shoe size 28")
        app.buttons["capture.memory"].tap()
        XCTAssertTrue(app.staticTexts["Saved 2 to memory"].waitForExistence(timeout: 4))
        app.buttons["Close"].firstMatch.tap()

        app.buttons["Household settings"].tap()
        app.buttons["Household memory"].tap()
        let search = app.textFields["memory.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("gate")
        XCTAssertTrue(app.staticTexts["Gate code is 4512"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Lumi shoe size 28"].exists)
        XCTAssertFalse(app.staticTexts["Pack the car charger for road trips."].exists)
        snapshot("nest-memory-search")
    }

    func testChangesInTheChatOpenTheItem() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-uitest", "-uitestActions"] + Self.cleanSettings
        app.launch()
        XCTAssertTrue(app.buttons["tab.Lists"].waitForExistence(timeout: 8))

        app.buttons["ask"].tap()
        let task = app.buttons["ask.change.0"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        snapshot("nest-actions")
        task.tap()
        XCTAssertTrue(app.staticTexts["Book winter tyres"].waitForExistence(timeout: 5))

        app.buttons["ask"].tap()
        let routine = app.buttons["ask.change.2"]
        XCTAssertTrue(routine.waitForExistence(timeout: 5))
        routine.tap()
        XCTAssertTrue(app.staticTexts["Edit routine"].waitForExistence(timeout: 5))
    }

    func testBriefingShowsWhatToDoAndOpensIt() {
        let app = launch()
        XCTAssertTrue(app.buttons["briefing"].label.contains("3 things for today"))
        app.buttons["briefing"].tap()
        let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Should do today"].exists)
        XCTAssertTrue(app.staticTexts["Could do soon"].exists)
        snapshot("nest-briefing")
        item.tap()
        XCTAssertTrue(
            app.staticTexts["Email Ella’s teacher with times that work for both of us."].waitForExistence(timeout: 5))
    }

    func testAddTasksInPlaceThenOpenOne() {
        let app = launch()
        app.buttons["capture"].tap()
        let field = app.textFields["newtask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("Buy stamps\n")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy stamps'")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        field.typeText("Return library books\n")
        snapshot("add-in-place")
        field.typeText("\n")
        XCTAssertFalse(field.waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Quick capture"].exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Return library books'")).firstMatch.tap()
        let step = app.textFields["Add a step"]
        XCTAssertTrue(step.waitForExistence(timeout: 4))
        step.tap()
        step.typeText("Find the receipts\n")
        XCTAssertTrue(app.buttons["Check Find the receipts"].waitForExistence(timeout: 4))
    }

    func testTodayShowsCalendarEvents() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Calendar"].waitForExistence(timeout: 4))
        snapshot("today-calendar")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dentist'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Töölö dental clinic"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Open in Apple Calendar"].exists)
        snapshot("event-detail")
    }

    func testMonthCalendarShowsEventsByDay() {
        let app = launch()
        app.buttons["calendar.open"].firstMatch.tap()
        let header = app.staticTexts[Date.now.formatted(.dateTime.month(.wide).year())]
        XCTAssertTrue(header.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dentist'")).firstMatch.exists)
        snapshot("calendar-month")
        let inTwo = Calendar.current.date(byAdding: .day, value: 2, to: .now)!
        let name = inTwo.formatted(.dateTime.weekday(.wide).day().month(.wide))
        app.buttons["\(name), 1 event"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dinner at Liisa’s'")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Today"].exists)
        snapshot("calendar-day")
        app.buttons["Next month"].tap()
        let next = Calendar.current.date(byAdding: .month, value: 1, to: .now)!
        XCTAssertTrue(app.staticTexts[next.formatted(.dateTime.month(.wide).year())].waitForExistence(timeout: 4))
    }

    func testWeekCalendarListsEveryDay() {
        let app = launch()
        app.buttons["calendar.open"].firstMatch.tap()
        app.buttons["Week"].tap()
        XCTAssertTrue(app.buttons["Next week"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dentist'")).firstMatch.exists)
        snapshot("calendar-week")
        app.buttons["Next week"].tap()
        let week = Calendar.current.dateInterval(of: .weekOfYear, for: .now)!
        let next = Calendar.current.date(byAdding: .day, value: 7, to: week.start)!
        let heading = next.formatted(.dateTime.weekday(.wide).day().month(.wide))
        XCTAssertTrue(app.staticTexts[heading].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Add event on \(heading)"].exists)
        XCTAssertTrue(app.buttons["Today"].exists)
        snapshot("calendar-next-week")
    }

    func testCommentOnATask() {
        let app = launch()
        app.buttons["tab.Tasks"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Comments"].waitForExistence(timeout: 5))
        let field = app.textFields["task.comment"]
        app.swipeUp()
        field.tap()
        field.typeText("I’ll send the email tonight")
        app.buttons["Post comment"].tap()
        let posted = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'I’ll send the email tonight'")).firstMatch
        XCTAssertTrue(posted.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tuesday afternoon works'")).firstMatch.exists)
        snapshot("task-comments")
    }

    /// Runs only while Tools/claude-bridge.py is running on the Mac.
    func testAskWithClaudeOnThisMac() async throws {
        let bridge = URL(string: "http://127.0.0.1:8787/v1/models")!
        let status = try? await (URLSession.shared.data(from: bridge).1 as? HTTPURLResponse)?.statusCode
        try XCTSkipUnless(status == 200, "Start python3 Tools/claude-bridge.py to run this test.")
        await MainActor.run {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments += ["-uitest", "-localClaude", "-ask.source", "claude", "-ask.agentAgreed", "YES"]
            app.launch()
            app.buttons["ask"].tap()
            XCTAssertTrue(app.buttons["Using Claude on this Mac"].waitForExistence(timeout: 4))
            let field = app.textFields["ask.message"]
            field.tap()
            field.typeText("Add a task for Mikko to fix the bike tomorrow")
            app.buttons["Send"].tap()
            XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 90))
            snapshot("ask-local-claude")
            app.buttons["Close"].firstMatch.tap()
            app.buttons["tab.Tasks"].tap()
            let task = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'bike'")).firstMatch
            XCTAssertTrue(task.waitForExistence(timeout: 5))
        }
    }

    func testSimultaneousEditShowsNoticeAndKeepsOtherVersion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-uitest", "-uitestClash"] + Self.cleanSettings
        app.launch()
        let notice = app.buttons["notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        XCTAssertTrue(notice.label.contains("You and Mikko both changed the task “Return the skis” (title)"))
        snapshot("nest-clash-notice")
        notice.tap()
        app.buttons["Household settings"].tap()
        let history = app.buttons.matching(NSPredicate(format: "label CONTAINS 'History'")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 4))
        history.tap()
        let entry = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'at the same time'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        entry.swipeLeft()
        app.buttons["Restore"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Put back the version that wasn’t kept?"].waitForExistence(timeout: 4))
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Only the title goes back'")).firstMatch.exists)
        snapshot("nest-clash-dialog")
        app.buttons["Restore"].firstMatch.tap()  // confirm
        let restored = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'renamed the task “Return the skis” to “Pick up the skis”'")
        ).firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 5))
        XCTAssertTrue(entry.exists, "the conflict entry stays")
        snapshot("nest-clash-history")
    }

    func testHistoryShowsAndRestoresChanges() {
        let app = launch()
        app.buttons["capture.open"].tap()
        let note = app.descendants(matching: .any)["capture.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("Book the cabin")
        app.buttons["Review tasks"].tap()
        app.buttons["Add to Today"].tap()
        XCTAssertTrue(app.buttons["Complete Book the cabin"].waitForExistence(timeout: 5))
        app.buttons["Household settings"].tap()
        let history = app.buttons.matching(NSPredicate(format: "label CONTAINS 'History'")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 4))
        history.tap()
        let entry = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'added the task “Book the cabin”'"))
            .firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        snapshot("nest-history")
        entry.swipeLeft()
        app.buttons["Remove"].firstMatch.tap()
        app.buttons["Remove"].firstMatch.tap()  // confirm
        let removal = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'deleted the task “Book the cabin”'"))
            .firstMatch
        XCTAssertTrue(removal.waitForExistence(timeout: 5))
        snapshot("nest-history-restored")
    }

    func testSectionsPerPerson() {
        let app = launch()
        app.buttons["tab.Lists"].tap()
        app.buttons["New list"].tap()
        let title = app.textFields["List name"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Cabin trip")
        app.buttons["Create list"].tap()
        for (person, thing) in [("Anna", "Toothbrush"), ("Mikko", "Charger")] {
            let add = app.buttons["section.add"]
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            let name = app.textFields["section.name"]
            XCTAssertTrue(name.waitForExistence(timeout: 4))
            name.typeText("\(person)\n")
            let entry = app.descendants(matching: .any)["quick.item"]
            XCTAssertTrue(entry.waitForExistence(timeout: 4))
            entry.typeText("\(thing)\n")
            XCTAssertTrue(app.buttons[thing].waitForExistence(timeout: 4))
            entry.typeText("\n")
        }
        XCTAssertTrue(app.staticTexts["Anna"].exists)
        XCTAssertTrue(app.staticTexts["Mikko"].exists)
        snapshot("list-sections")
        app.buttons["Mikko options"].tap()
        app.buttons["Rename section"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText(" & Ella")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.staticTexts["Mikko & Ella"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Charger"].exists)
    }

    func testNewListAndQuickEntry() {
        let app = launch()
        app.buttons["tab.Lists"].tap()
        app.buttons["New list"].tap()
        let title = app.textFields["List name"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Cottage weekend")
        app.buttons["Create list"].tap()
        let add = app.buttons["list.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 6))
        add.tap()
        let entry = app.descendants(matching: .any)["quick.item"]
        XCTAssertTrue(entry.waitForExistence(timeout: 4))
        entry.typeText("Beach towels\n")
        XCTAssertTrue(app.buttons["Beach towels"].waitForExistence(timeout: 4))
        entry.typeText("Sunscreen\n")
        XCTAssertTrue(app.buttons["Sunscreen"].waitForExistence(timeout: 4))
        snapshot("list-add-in-place")
        entry.typeText("\n")
        XCTAssertFalse(entry.waitForExistence(timeout: 2))
        app.buttons["Check Beach towels"].tap()
        app.buttons["Check Sunscreen"].tap()
        XCTAssertTrue(app.staticTexts["All done!"].waitForExistence(timeout: 5))
    }
}
