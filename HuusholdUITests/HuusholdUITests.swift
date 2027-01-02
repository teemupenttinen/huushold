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
    static let cleanSettings = ["-AppleLanguages", "(en)", "-ask.source", "local", "-dev.localClaude", "NO", "-calendar.selected", "()", "-ask.agentAgreed", "NO", "-calendar.mode", "month"]

    /// The same, in the language the app has until another is chosen.
    static let finnish = cleanSettings.map { $0 == "(en)" ? "(fi)" : $0 }

    private func launch(_ extra: [String] = [], saying speech: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_SPEECH"] = speech
        app.launchArguments += ["-uitest"] + Self.cleanSettings + extra
        app.launch()
        XCTAssertTrue(app.buttons["tab.Notes"].waitForExistence(timeout: 8))
        return app
    }

    private func launchInFinnish() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-uitest"] + Self.finnish
        app.launch()
        XCTAssertTrue(app.buttons["tab.Notes"].waitForExistence(timeout: 8))
        return app
    }

    /// Check both custom pickers and the older switches, in either app language.
    private func assertNoAudienceControls(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let identifiers = ["note.audience", "note.visibility", "chat.audience", "ask.visibility"]
        let labels = [
            "Visibility", "Only me", "Only you", "You and Mikko", "New private chat", "New shared chat",
            "Visible to you and Mikko", "Only you can see this chat",
            "Näkyvyys", "Vain minä", "Vain sinä", "Sinä ja Mikko", "Uusi yksityinen keskustelu", "Uusi yhteinen keskustelu",
            "Sinä ja Mikko näette tämän keskustelun", "Vain sinä näet tämän keskustelun",
        ]
        let removed = NSPredicate(format: "identifier IN %@ OR label IN %@", identifiers as NSArray, labels as NSArray)
        let control = app.descendants(matching: .any).matching(removed).firstMatch
        XCTAssertFalse(control.exists, "Unexpected audience control: \(control)", file: file, line: line)
    }

    /// Finds a button by its Finnish text, opens it, and leaves a picture to check for cut-off words.
    private func open(_ button: String, in app: XCUIApplication, _ picture: String) {
        let named = NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", button, button)
        let target = app.buttons.matching(named).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), button)
        if !target.isHittable { scroll(to: target, in: app) }
        target.tap()
        sleep(1)
        snapshot("fi-\(picture)")
    }

    func testFinnishHomeAndTasks() {
        let app = launchInFinnish()
        XCTAssertEqual(app.buttons["tab.Household"].label, "Kotitalous")
        XCTAssertTrue(app.buttons["routines.open"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["capture"].label, "Lisää tehtävä")
        XCTAssertTrue(app.staticTexts["25 min yhteensä"].exists)
        snapshot("fi-home")
        open("calendar.open", in: app, "calendar")
        app.buttons["tab.Home"].tap()
        open("tasks.open", in: app, "tasks")
        app.staticTexts["Varaa vasukeskustelu"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Keskustelu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars.buttons["Merkitse tehdyksi"].exists)
        snapshot("fi-task")
        app.swipeUp()
        snapshot("fi-task-end")
        open("Tehtävän asetukset", in: app, "task-menu")
        open("Muokkaa", in: app, "task-edit")
        open("Peru", in: app, "task-back")
        app.buttons["tab.Home"].tap()
        open("capture.open", in: app, "capture")
    }

    func testCaptureSavesToTheHousehold() {
        let app = launchInFinnish()
        app.buttons["capture.open"].tap()
        let review = app.buttons["capture.review"]
        let memory = app.buttons["capture.memory"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertFalse(review.isEnabled)
        XCTAssertFalse(memory.isEnabled)
        assertNoAudienceControls(app)
        XCTAssertEqual(memory.label, "Tallenna kodin muistiin")
        let note = app.descendants(matching: .any)["capture.note"].firstMatch
        note.tap()
        note.typeText("Osta maitoa\nVaraa aika")
        XCTAssertEqual(review.label, "Tarkista 2 tehtävää")
        XCTAssertTrue(memory.isEnabled)
        snapshot("fi-capture-review")
        review.tap()
        XCTAssertTrue(app.buttons["Lisää tehtäviin"].waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
    }

    func testTaskFilterShowsNewOwnerAndProgress() {
        let app = launch()
        openTasks(app)
        let owner = app.buttons["tasks.newOwner"]
        XCTAssertTrue(app.buttons["Everyone"].isSelected)
        XCTAssertTrue(owner.label.contains("Anna"))
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch
        XCTAssertTrue(row.label.contains("2 of 3 done"))
        XCTAssertFalse(row.label.contains("Today"))
        app.buttons["Mikko"].tap()
        XCTAssertTrue(app.buttons["Mikko"].isSelected)
        XCTAssertTrue(owner.label.contains("Mikko"))
        app.buttons["capture"].tap()
        let field = app.textFields["newtask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("Pick up the keys\n")
        XCTAssertTrue(app.buttons["Complete Pick up the keys"].waitForExistence(timeout: 4))
    }

    func testAskKeepsSeparateDraftsByTopic() {
        let app = launchInFinnish()
        app.buttons["tab.Ask"].tap()
        let field = app.descendants(matching: .any)["ask.message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        let chats = app.buttons["ask.chats"]
        XCTAssertEqual(chats.label, "Keskustelut")
        assertNoAudienceControls(app)
        field.tap()
        field.typeText("Kauppalista")
        snapshot("fi-ask-draft")
        let new = app.buttons["ask.new"]
        XCTAssertTrue(new.waitForExistence(timeout: 4))
        new.tap()
        XCTAssertTrue(app.staticTexts["Uusi keskustelu"].waitForExistence(timeout: 4))
        XCTAssertNotEqual(field.value as? String, "Kauppalista")
        field.tap()
        field.typeText("Kesäloma")
        chats.tap()
        let general = app.buttons["chat.Yleinen"]
        let topic = app.buttons["chat.Uusi keskustelu"]
        XCTAssertTrue(topic.waitForExistence(timeout: 4))
        XCTAssertTrue(general.label.contains("Lähettämätön luonnos"))
        XCTAssertTrue(topic.label.contains("Lähettämätön luonnos"))
        assertNoAudienceControls(app)
        general.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "Kauppalista")
        chats.tap()
        topic.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "Kesäloma")
        XCTAssertFalse(app.buttons["reply.options"].firstMatch.exists)
    }

    func testNewNoteOpensAndSavesWithoutVisibilityChoices() {
        let app = launchInFinnish()
        app.buttons["tab.Notes"].tap()
        app.buttons["Uusi muistio"].tap()
        let title = app.descendants(matching: .any)["note.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        snapshot("fi-note-new")
        title.tap()
        title.typeText("Mökkiviikonloppu")
        app.navigationBars.buttons.firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mökkiviikonloppu'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
    }

    func testEachNoteKeepsItsOwnQuestionDraft() {
        let app = launchInFinnish()
        app.buttons["tab.Notes"].tap()
        let field = app.descendants(matching: .any)["ask.message"].firstMatch
        func openNote(_ name: String) {
            let note = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(note.waitForExistence(timeout: 4))
            note.tap()
            XCTAssertTrue(app.descendants(matching: .any)["note.title"].firstMatch.waitForExistence(timeout: 4))
            scroll(to: field, in: app)
            XCTAssertTrue(field.isHittable)
            assertNoAudienceControls(app)
        }
        openNote("Joulu 2026")
        field.tap()
        field.typeText("Milloin haetaan kakku?")
        snapshot("fi-note-chat")
        app.navigationBars.buttons.firstMatch.tap()
        openNote("Ruokaostokset")
        XCTAssertNotEqual(field.value as? String, "Milloin haetaan kakku?")
        field.tap()
        field.typeText("Tarvitaanko maitoa?")
        app.navigationBars.buttons.firstMatch.tap()
        openNote("Joulu 2026")
        XCTAssertEqual(field.value as? String, "Milloin haetaan kakku?")
        app.navigationBars.buttons.firstMatch.tap()
        openNote("Ruokaostokset")
        XCTAssertEqual(field.value as? String, "Tarvitaanko maitoa?")
    }

    func testWeeklyRotationAndDatePreview() {
        let app = launch()
        app.buttons["tab.Household"].tap()
        let weekly = app.buttons["Weekly check-in"]
        scroll(to: weekly, in: app)
        weekly.tap()
        let enable = app.buttons["weekly.rotation.accept"]
        XCTAssertTrue(enable.waitForExistence(timeout: 4))
        scroll(to: enable, in: app)
        XCTAssertTrue(app.staticTexts["Anna starts"].exists)
        XCTAssertTrue(app.staticTexts["Next up, Mikko"].exists)
        enable.tap()
        let undo = app.buttons["weekly.rotation.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        snapshot("weekly-confirmation")
        undo.tap()
        XCTAssertTrue(enable.waitForExistence(timeout: 4))
        app.buttons["weekly.rotation.skip"].tap()
        XCTAssertFalse(enable.exists)
        app.buttons["Finish check-in"].tap()
        let dates = app.buttons["Dates to remember"]
        XCTAssertTrue(dates.waitForExistence(timeout: 4))
        dates.tap()
        app.buttons["dates.add"].tap()
        let preview = app.staticTexts["date.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        let initial = preview.label
        XCTAssertFalse(app.buttons["Save date"].isEnabled)
        app.buttons["date.lead"].tap()
        app.buttons["1 week before"].firstMatch.tap()
        XCTAssertNotEqual(preview.label, initial)
    }

    func testFinnishRoomsAndRoutineCompletion() {
        let app = launchInFinnish()
        app.buttons["tab.Household"].tap()
        let summary = app.staticTexts["household.rooms.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 4))
        XCTAssertEqual(summary.label, "2 rutiinia tänään · 25 min")
        let bathroom = app.buttons["household.room.Kylpyhuone"]
        XCTAssertEqual(bathroom.label, "Kylpyhuone")
        XCTAssertEqual(bathroom.value as? String, "1 tekemättä · 15 min")
        XCTAssertEqual(app.buttons["household.room.Keittiö"].value as? String, "Valmis tänään")
        scroll(to: bathroom, in: app)
        snapshot("fi-rooms")

        // The second tick is inside the expanded room, below the one in today's list.
        let ticks = app.buttons.matching(NSPredicate(format: "label == %@", "Merkitse tehdyksi: Pese suihku"))
        XCTAssertEqual(ticks.count, 1)
        bathroom.tap()
        let inRoom = ticks.element(boundBy: 1)
        XCTAssertTrue(inRoom.waitForExistence(timeout: 4))
        scroll(to: inRoom, in: app)
        let shower = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pese suihku' AND label CONTAINS 'Tekemättä'")).firstMatch
        XCTAssertTrue(shower.label.contains("Anna"))
        snapshot("fi-room-expanded")
        inRoom.tap()
        XCTAssertEqual(summary.label, "1 rutiini tänään · 10 min")
        XCTAssertEqual(bathroom.value as? String, "Valmis tänään")
        XCTAssertEqual(app.buttons["household.room.Makuuhuone"].value as? String, "1 tekemättä · 10 min")
        bathroom.tap()
        XCTAssertFalse(app.buttons["Lisää rutiini tähän huoneeseen"].exists)
    }

    func testFinnishNotesHouseholdAndAsk() {
        let app = launchInFinnish()
        app.buttons["tab.Notes"].tap()
        sleep(1)
        snapshot("fi-notes")
        let note = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Joulu 2026'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 4))
        note.tap()
        sleep(1)
        snapshot("fi-note")
        open("Muistion asetukset", in: app, "note-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        app.buttons["tab.Ask"].tap()
        sleep(1)
        snapshot("fi-ask")
        app.buttons["tab.Household"].tap()
        sleep(1)
        snapshot("fi-household")
        for part in 1...3 {
            app.swipeUp()
            snapshot("fi-household-\(part)")
        }
        open("Lisää rutiini", in: app, "routine")
        open("Sulje", in: app, "routine-back")
        open("Viikkokatsaus", in: app, "check-in")
        app.terminate()

        let again = launchInFinnish()
        again.buttons["tab.Household"].tap()
        open("Kodin asetukset", in: again, "settings")
        again.swipeUp()
        snapshot("fi-settings-end")
        again.terminate()

        let dates = launchInFinnish()
        dates.buttons["tab.Household"].tap()
        open("Tärkeät päivät", in: dates, "dates")
        open("dates.add", in: dates, "date-new")
    }

    func testHomeTaskAndRoutineHeadings() {
        let app = launch()
        XCTAssertEqual(app.buttons["capture"].label, "Add a task")
        openTasks(app)
        XCTAssertTrue(app.buttons["Complete Book the daycare meeting"].exists)
        XCTAssertFalse(app.buttons["Complete Clean the shower"].exists)

        app.buttons["tab.Home"].tap()
        let routines = app.buttons["routines.open"]
        XCTAssertTrue(routines.waitForExistence(timeout: 4))
        scroll(to: routines, in: app)
        routines.tap()
        XCTAssertTrue(app.buttons["Add a routine"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["tab.Household"].isSelected)
        XCTAssertTrue(app.buttons["Complete Clean the shower"].exists)
    }

    func testHomeRoutineNamesOpenTheirInstructions() {
        let app = launch()
        for (title, minutes) in [("Clean the shower", 15), ("Change the sheets", 10)] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 4), title)
            XCTAssertTrue(row.label.contains("\(minutes) min"), row.label)
            scroll(to: row, in: app)
            row.tap()
            let edit = app.buttons["clean.edit"]
            XCTAssertTrue(edit.waitForExistence(timeout: 4))
            XCTAssertTrue(app.buttons["clean.suggest"].exists, "the app knows how this is done")
            scroll(to: edit, in: app)
            edit.tap()
            let editor = app.staticTexts["Edit routine"]
            XCTAssertTrue(editor.waitForExistence(timeout: 4))
            XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == %@", title)).firstMatch.exists)
            // The instructions' own is under this one.
            app.buttons.matching(identifier: "Close").allElementsBoundByIndex.last { $0.isHittable }?.tap()
            XCTAssertTrue(editor.waitForNonExistence(timeout: 4))
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(edit.waitForNonExistence(timeout: 4))
            XCTAssertTrue(app.buttons["tab.Home"].isSelected)
            XCTAssertTrue(app.buttons["Complete \(title)"].exists, "opening a routine leaves it due")
        }
    }

    func testHomeCanAddATaskWhenEverythingIsDone() {
        let app = launch()
        for title in ["Book the daycare meeting", "Clean the shower", "Change the sheets"] {
            let tick = app.buttons["Complete \(title)"]
            XCTAssertTrue(tick.waitForExistence(timeout: 4))
            scroll(to: tick, in: app)
            tick.tap()
            XCTAssertTrue(tick.waitForNonExistence(timeout: 4))
        }
        XCTAssertTrue(app.buttons["6 done today"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["routines.open"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' min total'")).firstMatch.exists)
        let add = app.buttons["capture"]
        if !add.isHittable { app.swipeDown() }
        XCTAssertEqual(add.label, "Add a task")
        add.tap()
        let field = app.textFields["newtask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("Buy stamps\n")
        XCTAssertTrue(app.buttons["Complete Buy stamps"].waitForExistence(timeout: 4))
    }

    /// Home folds tasks independently of the routines due today.
    func testHomeStaysShort() {
        let app = launch()
        app.buttons["capture"].tap()
        let field = app.textFields["newtask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        for title in ["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Zeta", "Eta"] {
            field.typeText(title + "\n")
            XCTAssertTrue(app.buttons["Complete \(title)"].waitForExistence(timeout: 4), "what's just typed shows")
        }
        field.typeText("\n")
        let more = app.buttons["tasks.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertEqual(more.label, "Show all · 2 more")
        XCTAssertFalse(app.buttons["Complete Gamma"].exists)
        XCTAssertFalse(app.buttons["Complete Delta"].exists)
        XCTAssertTrue(app.buttons["Complete Eta"].exists)
        XCTAssertTrue(app.buttons["Complete Clean the shower"].exists)
        XCTAssertTrue(app.buttons["Complete Change the sheets"].exists)
        sleep(1)
        snapshot("home-short")
        scroll(to: more, in: app)
        more.tap()
        XCTAssertTrue(app.buttons["Complete Gamma"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Complete Delta"].exists)
    }

    /// A shared school message opens by itself, and only what's approved is added.
    func testReviewingSomethingShared() {
        let app = launch(["-uitestShared"])
        XCTAssertTrue(app.staticTexts["Shared with Huushold"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["News from school"].exists)
        let titles = app.descendants(matching: .any).matching(identifier: "shared.title")
        XCTAssertTrue(titles.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(titles.count, 2)
        assertNoAudienceControls(app)
        snapshot("nest-shared-review")
        app.buttons["Leave out The spring concert"].tap()
        let add = app.buttons["shared.add"]
        XCTAssertEqual(add.label, "Add 1")
        scroll(to: add, in: app)
        add.tap()
        XCTAssertTrue(app.buttons["Complete Return the photo form"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Complete The spring concert"].exists)
        XCTAssertFalse(app.buttons["shared.waiting"].exists)
    }

    /// Kept as a note, it opens and there's nothing left to review.
    func testSavingSomethingSharedAsANote() {
        let app = launch(["-uitestShared"])
        let save = app.buttons["shared.note"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        assertNoAudienceControls(app)
        save.tap()
        XCTAssertTrue(app.staticTexts["Shared with Huushold"].waitForNonExistence(timeout: 5))
        let words = NSPredicate(format: "label CONTAINS 'spring concert' OR value CONTAINS 'spring concert'")
        XCTAssertTrue(app.descendants(matching: .any).matching(words).firstMatch.waitForExistence(timeout: 5))
        snapshot("nest-shared-note")
        XCTAssertFalse(app.buttons["shared.waiting"].exists)
    }

    /// Closed without deciding, it waits on Home.
    func testSomethingSharedWaitsOnTodayUntilHandled() {
        let app = launch(["-uitestShared"])
        XCTAssertTrue(app.staticTexts["Shared with Huushold"].waitForExistence(timeout: 8))
        app.buttons["Close"].firstMatch.tap()
        let waiting = app.buttons["shared.waiting"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 5))
        snapshot("nest-shared-waiting")
        waiting.tap()
        let discard = app.buttons["shared.discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        scroll(to: discard, in: app)
        discard.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Discard' AND identifier != 'shared.discard'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 4))
        confirm.tap()
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 5))
    }

    /// What comes round again is brought up in time, and one tap makes it someone's task.
    func testLookingAhead() {
        let app = launch()
        let take = app.buttons["Create a task for Mikko"].firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: 5))
        // Clear of the tab bar too, which would take the tap.
        for _ in 0..<4 where take.frame.maxY > app.buttons["tab.Home"].frame.minY - 20 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.staticTexts["Ella turns 8 in 3 weeks. There’s no task for a gift yet."].exists)
        snapshot("nest-ahead")
        take.tap()
        XCTAssertTrue(app.buttons["Complete Figure out a gift for Ella"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Ella turns 8 in 3 weeks. There’s no task for a gift yet."].exists)

        app.buttons["tab.Household"].tap()
        let dates = app.buttons["Dates to remember"]
        XCTAssertTrue(dates.waitForExistence(timeout: 5))
        scroll(to: dates, in: app)
        dates.tap()
        XCTAssertTrue(app.staticTexts["Mikko’s passport"].waitForExistence(timeout: 5))
        snapshot("nest-dates")
        app.buttons["dates.add"].tap()
        let title = app.textFields["date.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Grandpa’s birthday")
        snapshot("nest-date-editor")
        app.buttons["Save date"].tap()
        XCTAssertTrue(app.staticTexts["Grandpa’s birthday"].waitForExistence(timeout: 5))
    }

    /// The section stays when there's nothing to suggest, and Refresh is there either way.
    func testSuggestionsStayOnHomeWhenThereAreNone() {
        let app = launch()
        let refresh = app.buttons["ahead.refresh"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        let empty = app.staticTexts["ahead.empty"]
        let more = app.buttons["ahead.more"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertFalse(empty.exists)
        let edge = app.buttons["tab.Home"].frame.minY - 20
        for _ in 0..<5 where !empty.exists {
            for _ in 0..<6 where more.frame.maxY > edge { app.swipeUp(velocity: .slow) }
            more.tap()
            let decline = app.buttons["Not needed this time"]
            XCTAssertTrue(decline.waitForExistence(timeout: 4))
            decline.tap()
            _ = empty.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(empty.exists)
        XCTAssertEqual(empty.label, "No suggestions")
        snapshot("nest-no-suggestions")
        refresh.tap()
        XCTAssertTrue(refresh.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Suggestions"].exists)
    }

    /// The AI's ideas come with ready changes: one tap makes one, and Undo takes it back.
    func testSuggestionsMakeChangesInOneTap() {
        let app = launch(["-uitestIdeas"])
        let add = app.buttons["Add to Groceries"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        let edge = app.buttons["tab.Home"].frame.minY - 20
        for _ in 0..<6 where add.frame.maxY > edge { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.staticTexts["Adds Flour and Strawberry jam to “Groceries”"].exists)
        snapshot("nest-ideas")
        add.tap()
        let undo = app.buttons["ahead.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(add.exists)
        snapshot("nest-ideas-done")
        undo.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.exists)

        let delete = app.buttons["Delete it"]
        for _ in 0..<6 where delete.frame.maxY > edge { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["Move it"].exists)
        snapshot("nest-ideas-choice")
        delete.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Complete Book the daycare meeting"].exists)
    }

    /// Which AI answers is chosen in the chat's own menu, also before the first message.
    func testChoosingWhatAnswers() {
        let app = launch(["-localClaude"])
        app.buttons["tab.Ask"].tap()
        let options = app.buttons["ask.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 4))
        snapshot("ask-plain")
        options.tap()
        XCTAssertTrue(app.buttons["Answers from"].waitForExistence(timeout: 4))
        app.buttons["Answers from"].tap()
        XCTAssertTrue(app.buttons["This iPhone"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Claude on this Mac"].exists)
        XCTAssertTrue(app.buttons["Add an OpenAI API key"].exists)
        snapshot("ask-answers-from")
    }

    /// The pop-up chat about the open note, from its options.
    private func askAboutNote(_ app: XCUIApplication) {
        app.buttons["Note options"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Ask Huushold"].waitForExistence(timeout: 4))
        app.buttons["Ask Huushold"].tap()
    }

    /// Scrolls until the element is clear of the bottom edge, where a tap goes to the home indicator.
    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !element.exists || !element.isHittable || element.frame.maxY > app.frame.maxY - 50 {
            app.swipeUp(velocity: .slow)
        }
    }

    /// In settings, which are longer than a small phone's screen.
    private func openHistory(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 5), "settings opened")
        snapshot("settings-top")
        let history = app.buttons.matching(NSPredicate(format: "label CONTAINS 'History'")).firstMatch
        scroll(to: history, in: app)
        XCTAssertTrue(history.waitForExistence(timeout: 4))
        history.tap()
    }

    /// Every task, behind the "Tasks" title on Home.
    private func openTasks(_ app: XCUIApplication) {
        app.buttons["tab.Home"].tap()
        XCTAssertTrue(app.buttons["tasks.open"].waitForExistence(timeout: 4))
        app.buttons["tasks.open"].tap()
        XCTAssertTrue(app.buttons["Everyone"].waitForExistence(timeout: 4))
    }

    func testNavigationAndHouseholdAsk() {
        let app = launch()
        XCTAssertTrue(app.buttons["capture"].isHittable)
        snapshot("nest-today")
        let capture = app.buttons["capture.open"]
        XCTAssertEqual(capture.frame.midX, app.frame.midX, accuracy: 1, "Quick capture is in the middle of the bar")
        app.buttons["tab.Household"].tap()
        XCTAssertTrue(capture.isHittable, "on every tab")
        for tab in ["Notes", "Household"] {
            app.buttons["tab.\(tab)"].tap()
            XCTAssertTrue(app.buttons["tab.Ask"].firstMatch.waitForExistence(timeout: 4))
            XCTAssertTrue(app.buttons["tab.Ask"].firstMatch.isHittable, "Ask is in the bar on \(tab)")
        }
        XCTAssertTrue(app.buttons["Plan a 30-minute reset"].waitForExistence(timeout: 4))
        app.buttons["tab.Ask"].tap()
        let field = app.descendants(matching: .any)["ask.message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        field.tap()
        field.typeText("Add pears to Groceries")
        app.buttons["Send"].tap()
        let apply = app.buttons["ask.review.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        XCTAssertEqual(apply.label, "Add to note")
        snapshot("nest-household-ask")
        apply.tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        undo.tap()
        XCTAssertTrue(apply.waitForExistence(timeout: 4))
    }

    func testAskIsAPageThatKeepsItsPlace() {
        let app = launch()
        app.buttons["tab.Ask"].tap()
        let field = app.textFields["ask.message"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        XCTAssertTrue(app.buttons["tab.Ask"].isSelected)
        XCTAssertTrue(app.buttons["tab.Home"].isHittable, "the bar stays")
        XCTAssertFalse(app.buttons["Close"].exists, "it isn't a sheet")
        snapshot("ask-page")

        field.tap()
        field.typeText("Half a question")
        snapshot("ask-page-typing")
        // Below the prompts, where the conversation is empty.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4), "a tap beside the field ends typing")
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout: 4), "and the bar comes back")

        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        // The bar is out of the way while typing: pull the keyboard down first.
        // By place: the keyboard's suggestions are a scroll view too. Beside the prompts, below the header.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.98)))
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout: 5))
        app.buttons["tab.Home"].tap()
        XCTAssertTrue(app.buttons["Household settings"].waitForExistence(timeout: 4))
        XCTAssertFalse(field.exists, "out of reach on another tab")
        app.buttons["tab.Ask"].tap()
        XCTAssertEqual(field.value as? String, "Half a question")

        app.buttons["ask.chats"].tap()
        XCTAssertTrue(app.buttons["chat.General"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.'")).count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "ask.history.new").count, 1)
        assertNoAudienceControls(app)
        snapshot("ask-page-chats")
        app.buttons["ask.back"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
    }

    func testNotesAreOneListAndPinningMovesANoteUp() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        let pins = app.buttons.matching(NSPredicate(format: "label == 'Pin'"))
        let pinned = app.buttons.matching(NSPredicate(format: "label == 'Unpin'"))
        XCTAssertTrue(pins.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Recent"].exists, "no sections")
        snapshot("notes-list")
        let before = pinned.count
        let last = pins.element(boundBy: pins.count - 1)
        let title = last.value as? String ?? ""
        XCTAssertFalse(title.isEmpty, "the pin says which note it's for")
        for _ in 0..<4 where !last.isHittable { app.swipeUp() }
        last.tap()

        let mine = app.buttons.matching(NSPredicate(format: "label == 'Unpin' AND value == %@", title)).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 4), "the row stays on the list, not opened")
        XCTAssertEqual(pinned.count, before + 1)
        sleep(1)
        XCTAssertLessThan(mine.frame.minY, pins.firstMatch.frame.minY, "pinned notes come first")
        snapshot("notes-pinned")
        for _ in 0..<4 where !mine.isHittable { app.swipeDown() }
        mine.tap()
        XCTAssertTrue(mine.waitForNonExistence(timeout: 4))
        XCTAssertEqual(pinned.count, before)
    }

    func testHoldingTheMiddleButtonSuggestsFromWhatIsSaid() {
        let app = launch(saying: "We're out of milk and honey. Call the plumber tomorrow")
        let button = app.buttons["capture.open"]
        let middle = button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 1, thenDragTo: middle.withOffset(CGVector(dx: -150, dy: 0)))
        XCTAssertFalse(app.staticTexts["You said"].waitForExistence(timeout: 2), "sliding aside cancels")

        button.press(forDuration: 2)
        XCTAssertTrue(app.staticTexts["You said"].waitForExistence(timeout: 5))
        let titles = app.descendants(matching: .any).matching(identifier: "shared.title")
        XCTAssertTrue(titles.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(titles.allElementsBoundByIndex.map { $0.value as? String }, ["Milk", "Honey", "Call the plumber"])
        assertNoAudienceControls(app)
        snapshot("recording-suggestions")
        app.buttons["Leave out Milk"].tap()
        let add = app.buttons["shared.add"]
        XCTAssertEqual(add.label, "Add 2")
        scroll(to: add, in: app)
        add.tap()
        XCTAssertTrue(app.buttons["Complete Call the plumber"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shared.waiting"].exists)

        button.tap()
        XCTAssertTrue(app.staticTexts["Quick capture"].waitForExistence(timeout: 4), "a tap opens it as before")
    }

    func testSlidingUpLocksTheRecordingAndEmptiesTheHead() {
        let app = launch(saying: "We're out of milk and honey. Call the plumber. And that thing with granny")
        let middle = app.buttons["capture.open"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 1, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -160)))
        let stop = app.buttons["dump.stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "it goes on without the finger")
        snapshot("dump-listening")

        // Closed in the middle, it waits on Home.
        app.buttons["dump.close"].tap()
        let waiting = app.buttons["shared.waiting"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 5))
        waiting.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()

        let save = app.buttons["dump.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertEqual(save.label, "Save 3")
        snapshot("dump-sorted")
        app.buttons["dump.forget"].tap()
        XCTAssertTrue(app.buttons["Save 2"].waitForExistence(timeout: 3))
        save.tap()
        XCTAssertTrue(app.buttons["Complete Call the plumber"].waitForExistence(timeout: 5))
        let undo = app.buttons["dump.undo"]
        XCTAssertTrue(undo.exists)
        undo.tap()
        XCTAssertTrue(app.buttons["Complete Call the plumber"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(waiting.waitForExistence(timeout: 5))
    }

    /// With an AI connected, what was said goes there first. When it can't be reached, the iPhone still helps.
    func testARecordingGoesToTheConnectedAI() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_SPEECH"] = "Call the plumber tomorrow"
        app.launchArguments += [
            "-uitest", "-AppleLanguages", "(en)", "-localClaude", "-ask.source", "claude", "-ask.agentAgreed", "NO", "-dev.localClaudeURL", "http://127.0.0.1:9/v1",
        ]
        app.launch()
        let button = app.buttons["capture.open"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        button.press(forDuration: 2)
        let consent = app.alerts.buttons["Continue"]
        XCTAssertTrue(consent.waitForExistence(timeout: 5), "asked once before anything is sent")
        consent.tap()
        let suggest = app.buttons["capture.suggest"]
        XCTAssertTrue(suggest.waitForExistence(timeout: 15))
        XCTAssertEqual(app.descendants(matching: .any)["capture.note"].firstMatch.value as? String, "Call the plumber tomorrow", "nothing said is lost")
        snapshot("recording-unreachable")
        suggest.tap()
        let title = app.descendants(matching: .any).matching(identifier: "shared.title").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Call the plumber")
    }

    func testARecordingWithClaudeOnThisMac() async throws {
        let bridge = URL(string: "http://127.0.0.1:8787/v1/models")!
        let status = try? await (URLSession.shared.data(from: bridge).1 as? HTTPURLResponse)?.statusCode
        try XCTSkipUnless(status == 200, "Start python3 Tools/claude-bridge.py to run this test.")
        await MainActor.run {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchEnvironment["UITEST_SPEECH"] = "Mark book the daycare meeting as done and remind me to call the plumber tomorrow. What's left on the groceries?"
            app.launchArguments += [
                "-uitest", "-AppleLanguages", "(en)", "-localClaude", "-ask.source", "claude", "-ask.agentAgreed", "YES", "-dev.localClaudeURL", "http://127.0.0.1:8787/v1",
            ]
            app.launch()
            let button = app.buttons["capture.open"]
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            button.press(forDuration: 2)
            let via = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Via Claude'")).firstMatch
            XCTAssertTrue(via.waitForExistence(timeout: 180))
            snapshot("recording-claude")
            XCTAssertTrue(app.staticTexts["This is also in your general household chat in Ask Huushold."].exists)
            assertNoAudienceControls(app)
            let done = app.buttons["Done"].firstMatch
            scroll(to: done, in: app)
            snapshot("recording-claude-end")
            done.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'plumber'")).firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["shared.waiting"].exists)
        }
    }

    func testWritingADescriptionOnTheTaskPage() {
        let app = launch()
        let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        XCTAssertFalse(task.label.contains("School"), "no area")
        task.tap()
        let field = app.descendants(matching: .any)["task.description"].firstMatch
        let done = app.buttons["Mark as done"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertTrue(done.isHittable)
        snapshot("task-description")
        field.tap()
        field.typeText("Bring the form. ")
        field.tap()
        field.typeText("Ask about lunch. ")
        XCTAssertTrue((field.value as? String ?? "").contains("Ask about lunch."), "a tap in the field keeps it open")
        snapshot("task-description-typing")
        app.staticTexts["Book the daycare meeting"].firstMatch.tap()
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: done)
        wait(for: [enabled], timeout: 4)  // A tap elsewhere ends typing.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(task.waitForExistence(timeout: 4))
        task.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        let saved = field.value as? String ?? ""
        XCTAssertTrue(saved.contains("Bring the form.") && saved.contains("Ask about lunch.") && saved.contains("Email Ella"), saved)
    }

    func testFinishingAndReopeningOnTheTaskPage() {
        let app = launch()
        let task = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        task.tap()
        let done = app.navigationBars.buttons["Mark as done"]
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        snapshot("task-open")
        done.tap()
        let reopen = app.navigationBars.buttons["Reopen task"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 4), "it stays on the page")
        XCTAssertTrue(app.buttons["done.by"].exists)
        snapshot("task-done")
        reopen.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 4))
    }

    func testSwipingDeletesATask() {
        let app = launch()
        func check(_ page: String) {
            let tick = app.buttons["Complete Book the daycare meeting"]
            XCTAssertTrue(tick.waitForExistence(timeout: 5))
            for _ in 0..<4 where tick.frame.maxY > app.frame.maxY - 160 { app.swipeUp(velocity: .slow) }
            let delete = app.buttons["task.delete"]
            func drag(_ from: CGFloat, _ to: CGFloat) {
                let line = tick.frame.midY
                let start = app.coordinate(withNormalizedOffset: .zero)
                start.withOffset(CGVector(dx: app.frame.width * from, dy: line)).press(
                    forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: app.frame.width * to, dy: line)), withVelocity: .default,
                    thenHoldForDuration: 0.1)
            }
            drag(0.7, 0.45)
            XCTAssertTrue(delete.waitForExistence(timeout: 3), "a short swipe shows Delete on \(page)")
            snapshot("task-swipe-\(page)")
            drag(0.4, 0.7)
            XCTAssertTrue(delete.waitForNonExistence(timeout: 3), "swiping back hides it")
            XCTAssertTrue(tick.exists)
            drag(0.7, 0.45)
            XCTAssertTrue(delete.waitForExistence(timeout: 3))
            delete.tap()
            XCTAssertTrue(tick.waitForNonExistence(timeout: 3))
            snapshot("task-deleted-\(page)")
            app.buttons["tasks.undo"].tap()
            XCTAssertTrue(tick.waitForExistence(timeout: 3), "Undo brings it back")
            sleep(1)
            drag(0.9, 0.05)
            XCTAssertTrue(tick.waitForNonExistence(timeout: 3), "a full swipe deletes")
            app.buttons["tasks.undo"].tap()
            XCTAssertTrue(tick.waitForExistence(timeout: 3))
        }
        check("home")
        XCTAssertTrue(app.buttons["Household settings"].exists, "swiping never opens the task")
        app.swipeDown()
        app.buttons["tasks.open"].tap()
        XCTAssertTrue(app.staticTexts["Tasks"].waitForExistence(timeout: 4))
        sleep(1)
        check("tasks")
    }

    func testSwipingArchivesAndDeletesANote() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        func note(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }
        let christmas = note("Christmas 2026")
        XCTAssertTrue(christmas.waitForExistence(timeout: 5))
        christmas.swipeLeft()
        XCTAssertTrue(app.buttons["Archive"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Delete"].exists)
        snapshot("notes-swipe")
        app.buttons["Archive"].tap()
        XCTAssertTrue(app.buttons["notes.undo"].waitForExistence(timeout: 3))
        XCTAssertTrue(christmas.waitForNonExistence(timeout: 3))
        snapshot("notes-archived")

        let archive = app.buttons["notes.archive"]
        for _ in 0..<4 where !archive.isHittable { app.swipeUp() }
        archive.tap()
        XCTAssertTrue(app.staticTexts["Archive"].waitForExistence(timeout: 4))
        XCTAssertTrue(christmas.waitForExistence(timeout: 4))
        sleep(1)
        snapshot("notes-archive")
        christmas.tap()
        XCTAssertTrue(app.buttons["note.unarchive"].waitForExistence(timeout: 4))
        snapshot("notes-archived-open")
        app.buttons["note.unarchive"].tap()
        XCTAssertTrue(app.buttons["note.unarchive"].waitForNonExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Archive"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["New note"].waitForExistence(timeout: 4))
        for _ in 0..<3 where !christmas.isHittable { app.swipeDown() }

        christmas.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(christmas.waitForNonExistence(timeout: 3))
        app.buttons["notes.undo"].tap()
        XCTAssertTrue(christmas.waitForExistence(timeout: 4))
    }

    func testChristmasLinkAndUndo() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        let christmas = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Christmas 2026'")).firstMatch
        XCTAssertTrue(christmas.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["New note"].isHittable)
        snapshot("nest-lists")
        christmas.tap()
        XCTAssertTrue(
            app.staticTexts["Pick up the cake"].waitForExistence(timeout: 5)
                || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pick up the cake'")).count > 0)
        askAboutNote(app)
        XCTAssertTrue(app.buttons["Check the schedule"].waitForExistence(timeout: 4))
        snapshot("nest-ask")
        app.buttons["Check the schedule"].tap()
        XCTAssertTrue(app.buttons["Link to day"].waitForExistence(timeout: 5))
        snapshot("nest-review")
        app.buttons["Link to day"].tap()
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Link to day"].waitForExistence(timeout: 5))
    }

    func testChatsPerListAndTask() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Christmas 2026'")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["note.title"].firstMatch.waitForExistence(timeout: 5))
        askAboutNote(app)
        XCTAssertTrue(app.buttons["Check the schedule"].waitForExistence(timeout: 4))
        app.buttons["Check the schedule"].tap()
        XCTAssertTrue(app.buttons["Link to day"].waitForExistence(timeout: 5))
        snapshot("chat-list-topic")

        app.buttons["ask.chats"].tap()
        let christmas = app.buttons["chat.Christmas 2026"]
        XCTAssertTrue(christmas.waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        app.buttons["chat.General"].tap()
        XCTAssertTrue(app.staticTexts["Ask Huushold"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Link to day"].exists, "The general chat doesn't show the list's messages")

        app.buttons["ask.chats"].tap()
        app.buttons["ask.history.new"].tap()
        app.buttons["Book the daycare meeting"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Break it into steps"].waitForExistence(timeout: 4))
        app.buttons["Break it into steps"].tap()
        XCTAssertTrue(app.staticTexts["Huushold"].waitForExistence(timeout: 20))
        let chats = app.buttons["ask.chats"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: chats)
        waitForExpectations(timeout: 30)
        chats.tap()
        XCTAssertTrue(app.buttons["chat.Book the daycare meeting"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["chat.General"].exists)
        XCTAssertTrue(christmas.exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat.'")).count, 3)
        snapshot("chats")
        christmas.tap()
        XCTAssertTrue(app.buttons["Link to day"].waitForExistence(timeout: 4))
    }

    private func deleteTaskAIMessages(_ app: XCUIApplication) {
        let options = app.buttons["ask.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 4))
        // The menu is in the discussion header, above the exchanges.
        for _ in 0..<4 where !options.isHittable { app.swipeDown() }
        options.tap()
        let delete = app.buttons["Delete AI messages"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 4))
        delete.tap()
        XCTAssertTrue(app.staticTexts["Delete all AI questions and answers?"].waitForExistence(timeout: 4))
        delete.tap()
        XCTAssertTrue(app.buttons["ask.undoDelete"].waitForExistence(timeout: 4))
    }

    func testFindsFromTheWebAreCards() {
        let app = launch(["-uitestFinds"])
        openTasks(app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy winter shoes'")).firstMatch.tap()
        // The chat is on the task's own page.
        let cards = app.descendants(matching: .any).matching(identifier: "web.card")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 5))
        snapshot("task-chat")
        let save = app.buttons["Save Kuoma Lumi winter boots"]
        scroll(to: save, in: app)
        XCTAssertEqual(cards.count, 3)
        snapshot("web-cards")
        save.tap()
        XCTAssertTrue(app.buttons["Saved. Remove Kuoma Lumi winter boots"].waitForExistence(timeout: 4))
        let reima = app.buttons["Options for Reima Vikkelä winter shoes, amber"]
        scroll(to: reima, in: app)
        reima.tap()
        XCTAssertTrue(app.buttons["Not this one"].waitForExistence(timeout: 4))
        app.buttons["Not this one"].tap()
        XCTAssertTrue(app.buttons["web.undo"].waitForExistence(timeout: 4))
        XCTAssertTrue(reima.waitForNonExistence(timeout: 4))
        snapshot("web-card-turned-down")
        app.buttons["web.undo"].tap()
        XCTAssertTrue(reima.waitForExistence(timeout: 4))

        // The task keeps the saved link after removing the AI exchange.
        deleteTaskAIMessages(app)
        XCTAssertTrue(app.staticTexts["Links"].waitForExistence(timeout: 5))
        XCTAssertEqual(cards.count, 1)
        snapshot("task-links")
        app.buttons["task.link.options"].tap()
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(cards.firstMatch.waitForNonExistence(timeout: 4))
        app.buttons["Task options"].tap()
        app.buttons["Add a link"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("martat.fi/reseptit")
        app.alerts.buttons["Add"].tap()
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(cards.firstMatch.label.contains("martat.fi"))
    }

    func testANoteHasItsChatOnThePage() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Groceries'")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["note.title"].firstMatch.waitForExistence(timeout: 5))
        let field = app.descendants(matching: .any)["ask.message"].firstMatch
        for _ in 0..<5 where !field.exists || !field.isHittable { app.swipeUp() }
        field.tap()
        field.typeText("What’s left?")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.buttons["reply.options"].firstMatch.waitForExistence(timeout: 30))
        snapshot("note-chat")
        app.swipeUp()
        app.buttons["reply.options"].firstMatch.tap()
        app.buttons["Delete question and answer"].tap()
        XCTAssertTrue(app.buttons["reply.options"].firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["ask.undoDelete"].exists)
    }

    func testStartingMoreGeneralChats() {
        let app = launch()
        let field = app.descendants(matching: .any)["ask.message"].firstMatch
        func ask(_ text: String) {
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(text)
            app.buttons["Send"].tap()
            XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: 5))
            expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: app.buttons["ask.chats"])
            waitForExpectations(timeout: 15)
        }
        app.buttons["tab.Ask"].tap()
        ask("What is left today?")
        app.buttons["ask.new"].tap()
        XCTAssertTrue(app.staticTexts["New chat"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["What is left today?"].exists, "it starts empty")
        ask("Plan the summer trip")
        snapshot("chat-new")

        app.buttons["ask.chats"].tap()
        XCTAssertTrue(app.buttons["chat.Plan the summer trip"].waitForExistence(timeout: 4))
        snapshot("chats-general")
        func rename(from old: String, to new: String) {
            XCTAssertTrue(app.buttons["Rename chat"].waitForExistence(timeout: 4))
            app.buttons["Rename chat"].tap()
            let name = app.alerts.textFields.firstMatch
            XCTAssertTrue(name.waitForExistence(timeout: 4))
            XCTAssertEqual(name.value as? String, old)
            name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + new)
            app.alerts.buttons["Rename"].tap()
            // On iOS 27 the keyboard can slide back in after typing and move the alert from under the tap.
            if !app.alerts.firstMatch.waitForNonExistence(timeout: 2) { app.alerts.buttons["Rename"].tap() }
        }
        app.buttons["chat.Plan the summer trip"].press(forDuration: 1)
        rename(from: "Plan the summer trip", to: "Summer")
        XCTAssertTrue(app.buttons["chat.Summer"].waitForExistence(timeout: 4))
        app.buttons["chat.Summer"].tap()
        XCTAssertTrue(app.buttons["ask.options"].waitForExistence(timeout: 4))
        app.buttons["ask.options"].tap()
        rename(from: "Summer", to: "Summer by train")
        XCTAssertTrue(app.staticTexts["Summer by train"].waitForExistence(timeout: 4))
        snapshot("chat-renamed")

        app.buttons["ask.chats"].tap()
        app.buttons["chat.General"].tap()
        XCTAssertTrue(app.staticTexts["What is left today?"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Plan the summer trip"].exists)

        app.buttons["ask.chats"].tap()
        XCTAssertTrue(app.buttons["chat.Summer by train"].waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        app.buttons["ask.history.new"].tap()
        app.buttons.matching(NSPredicate(format: "label == 'New chat' AND identifier != 'ask.history.new'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["New chat"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["reply.options"].firstMatch.exists)
    }

    func testDeletingChatMessages() {
        let app = launch()
        func bubble(_ text: String) -> XCUIElement { app.staticTexts[text].firstMatch }
        app.buttons["tab.Ask"].tap()
        app.buttons["What’s left today?"].tap()
        let options = app.buttons["reply.options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 20))
        let chats = app.buttons["ask.chats"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: chats)
        waitForExpectations(timeout: 30)
        options.tap()
        XCTAssertTrue(app.buttons["Delete question and answer"].waitForExistence(timeout: 4))
        snapshot("chat-delete-menu")
        app.buttons["Delete question and answer"].tap()
        XCTAssertTrue(app.staticTexts["2 messages deleted"].waitForExistence(timeout: 4))
        XCTAssertFalse(bubble("What’s left today?").exists && options.exists)
        snapshot("chat-deleted")
        app.buttons["ask.undoDelete"].tap()
        XCTAssertTrue(options.waitForExistence(timeout: 4))

        // Only the question, from the message itself.
        bubble("What’s left today?").press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Delete only the question"].waitForExistence(timeout: 4))
        app.buttons["Delete only the question"].tap()
        XCTAssertTrue(app.staticTexts["Message deleted"].waitForExistence(timeout: 4))
        XCTAssertTrue(options.exists, "the answer stays")

        // The whole chat asks first.
        app.buttons["ask.options"].tap()
        app.buttons["Clear chat"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Delete all messages in this chat?"].waitForExistence(timeout: 4))
        snapshot("chat-clear")
        app.buttons["Clear chat"].firstMatch.tap()
        XCTAssertTrue(app.buttons["What’s left today?"].waitForExistence(timeout: 4), "an empty chat suggests questions again")
        XCTAssertFalse(options.exists)
    }

    func testAccountSettings() {
        let app = launch()
        app.buttons["Household settings"].tap()
        let connect = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sign in with ChatGPT'")).firstMatch
        XCTAssertTrue(app.switches["settings.reminders"].waitForExistence(timeout: 4))
        snapshot("settings-reminders")
        scroll(to: connect, in: app)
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
        app.buttons["capture.review"].tap()
        app.buttons["Add to Tasks"].tap()
        let done = app.buttons["Complete Book the cabin"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        snapshot("nest-completion")
        let undo = app.buttons["tasks.reopen"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(done.exists)
        undo.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
    }

    func testFeedbackNotesCanBeWrittenAnywhereAndCopied() {
        let app = launch()
        app.buttons["Household settings"].tap()
        let toggle = app.switches["settings.devnotes"]
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        scroll(to: toggle, in: app)
        toggle.switches.firstMatch.tap()
        let button = app.buttons["devnotes.button"]
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        app.buttons["Done"].firstMatch.tap()

        app.buttons["tab.Notes"].tap()
        app.buttons["capture.open"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["capture.note"].waitForExistence(timeout: 5))
        XCTAssertTrue(button.waitForExistence(timeout: 4), "The button shows over a sheet too")
        button.tap()
        let text = app.textFields["devnotes.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Where: Notes › Quick capture"].exists)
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

        app.buttons["tab.Household"].tap()
        let memory = app.buttons["Household memory"]
        XCTAssertTrue(app.buttons["Weekly check-in"].waitForExistence(timeout: 5))
        scroll(to: memory, in: app)
        memory.tap()
        let search = app.textFields["memory.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        assertNoAudienceControls(app)
        app.buttons["Add a memory"].tap()
        XCTAssertTrue(app.buttons["Save memory"].waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 4))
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
        XCTAssertTrue(app.buttons["tab.Notes"].waitForExistence(timeout: 8))

        app.buttons["tab.Ask"].tap()
        let task = app.buttons["ask.change.0"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        snapshot("nest-actions")
        task.tap()
        let discussion = app.staticTexts["Discussion"]
        XCTAssertTrue(discussion.waitForExistence(timeout: 5))
        sleep(1)
        snapshot("chat-peek")
        XCTAssertTrue(app.descendants(matching: .any)["task.comment"].firstMatch.exists, "the task has its own discussion here too")
        XCTAssertTrue(app.buttons["task.discussion.invite"].exists)

        // It's on top of the chat: closing it goes back to the same place.
        app.buttons["peek.close"].tap()
        XCTAssertTrue(discussion.waitForNonExistence(timeout: 5))
        let routine = app.buttons["ask.change.2"]
        XCTAssertTrue(routine.waitForExistence(timeout: 5) && routine.isHittable)
        task.tap()
        XCTAssertTrue(discussion.waitForExistence(timeout: 5))
        sleep(1)
        let top = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09))
        top.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        XCTAssertTrue(discussion.waitForNonExistence(timeout: 5), "a swipe down closes it too")
        XCTAssertTrue(routine.isHittable, "only the page went, not the chat")
        routine.tap()
        XCTAssertTrue(app.buttons["clean.edit"].waitForExistence(timeout: 5))
    }

    func testSuggestionsWithClaudeOnThisMac() async throws {
        let bridge = URL(string: "http://127.0.0.1:8787/v1/models")!
        let status = try? await (URLSession.shared.data(from: bridge).1 as? HTTPURLResponse)?.statusCode
        try XCTSkipUnless(status == 200, "Start python3 Tools/claude-bridge.py to run this test.")
        await MainActor.run {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments += ["-uitest", "-AppleLanguages", "(en)", "-localClaude", "-ask.source", "claude", "-ahead.ai", "YES"]
            app.launch()
            let looking = app.staticTexts["Seeing what’s coming…"]
            _ = looking.waitForExistence(timeout: 5)
            XCTAssertTrue(looking.waitForNonExistence(timeout: 100))
            XCTAssertTrue(app.otherElements["ahead.card"].firstMatch.waitForExistence(timeout: 5))
            for _ in 0..<3 { app.swipeUp() }
            snapshot("suggestions-claude")
        }
    }

    func testAddTasksInPlaceThenOpenOne() {
        let app = launch()
        app.buttons["capture"].tap()
        let field = app.textFields["newtask.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        // With a hardware keyboard iOS can report an offscreen keyboard. AppRoot keeps the dock in that case.
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 2), keyboard.frame.intersection(app.frame).height > 120 {
            XCTAssertTrue(app.buttons["capture.open"].waitForNonExistence(timeout: 4), "the software keyboard replaces the dock")
        } else {
            XCTAssertTrue(field.isHittable)
        }
        field.typeText("Buy stamps\n")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Buy stamps'")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        field.typeText("Return library books\n")
        snapshot("add-in-place")
        field.typeText("\n")
        XCTAssertFalse(field.waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Quick capture"].exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Return library books'")).firstMatch.tap()
        let addStep = app.buttons["Add a step"]
        XCTAssertTrue(addStep.waitForExistence(timeout: 4))
        let addDescription = app.buttons["Add a description"]
        XCTAssertTrue(addDescription.exists)
        XCTAssertFalse(app.staticTexts["Steps"].exists)
        addDescription.tap()
        let description = app.descendants(matching: .any)["task.description"].firstMatch
        XCTAssertTrue(description.waitForExistence(timeout: 4))
        description.typeText("Use the outdoor return slot")
        app.staticTexts["Return library books"].firstMatch.tap()
        XCTAssertEqual(description.value as? String, "Use the outdoor return slot")
        addStep.tap()
        let step = app.textFields["Add a step"]
        XCTAssertTrue(step.waitForExistence(timeout: 4))
        step.tap()
        step.typeText("Find the receipts\n")
        XCTAssertTrue(app.buttons["Check Find the receipts"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Steps"].exists)
    }

    func testTheNewTaskLineLeavesWhenItIsNotUsed() {
        let app = launch()
        let field = app.textFields["newtask.field"]
        var top: CGFloat = 0
        func start() {
            app.buttons["capture"].tap()
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
            _ = settled()
        }
        // Measured right before the line closes: on a busy Mac the page can scroll to the line late.
        func settled() -> CGFloat {
            var (last, still) = (app.buttons["tasks.open"].frame.minY, 0)
            for _ in 0..<20 where still < 3 {
                usleep(400_000)
                let now = app.buttons["tasks.open"].frame.minY
                still = abs(now - last) < 1 ? still + 1 : 0
                last = now
            }
            return last
        }
        func gone(_ how: String) {
            XCTAssertTrue(field.waitForNonExistence(timeout: 4), "the line goes on \(how)")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4), "the keyboard closes on \(how)")
            XCTAssertEqual(app.buttons["tasks.open"].frame.minY, top, accuracy: 30, "the page stays put on \(how)")
        }
        start()
        XCTAssertLessThan(field.frame.maxY, app.keyboards.firstMatch.frame.minY - 15, "clear of the keyboard")
        snapshot("new-task-line")
        field.typeText("ab")
        field.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(field.exists, "clearing the text keeps the line")
        top = settled()
        field.typeText(XCUIKeyboardKey.delete.rawValue)
        gone("delete")

        start()
        top = settled()
        app.buttons["tasks.open"].coordinate(withNormalizedOffset: CGVector(dx: 2.5, dy: 0.5)).tap()
        gone("a tap elsewhere")
        XCTAssertFalse(app.buttons["Complete New task"].exists)

        start()
        field.typeText("Water the plants")
        top = settled()
        app.buttons["tasks.open"].coordinate(withNormalizedOffset: CGVector(dx: 2.5, dy: 0.5)).tap()
        gone("a tap elsewhere")
        XCTAssertTrue(app.buttons["Complete Water the plants"].exists, "what was typed is kept")

        start()
        top = settled()
        field.typeText("\n")
        gone("return in an empty line")

        start()
        field.typeText("Sweep the hall")
        app.buttons["capture"].tap()
        XCTAssertTrue(app.buttons["Complete Sweep the hall"].waitForExistence(timeout: 4))
        sleep(1)
        XCTAssertTrue(field.exists && app.keyboards.firstMatch.exists, "+ starts another line right away")
        field.typeText("Oil the door\n")
        XCTAssertTrue(app.buttons["Complete Oil the door"].waitForExistence(timeout: 4))
    }

    func testTourOfTheScreens() {
        let app = launch()
        func starting(_ text: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
        }
        openTasks(app)
        XCTAssertTrue(app.buttons["Everyone"].waitForExistence(timeout: 4))
        snapshot("tour-tasks")
        XCTAssertLessThan(
            app.buttons["capture"].firstMatch.frame.maxY,
            app.staticTexts.matching(identifier: "Today").allElementsBoundByIndex.map(\.frame.minY).max() ?? 0,
            "adding a task isn't part of a section")
        let fold = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'completed'")).firstMatch
        fold.tap()
        let finished = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reopen '")).firstMatch
        XCTAssertTrue(finished.waitForExistence(timeout: 4))
        sleep(1)
        XCTAssertLessThan(finished.frame.minY - fold.frame.maxY, 20, "finished tasks sit right under their heading")
        snapshot("tasks-completed")
        fold.tap()
        starting("Book the daycare meeting").tap()
        XCTAssertTrue(app.staticTexts["Discussion"].waitForExistence(timeout: 4), "the discussion is on the page")
        snapshot("tour-task")
        app.buttons["tab.Household"].tap()
        XCTAssertTrue(app.buttons["Weekly check-in"].waitForExistence(timeout: 4))
        snapshot("tour-home")
        app.swipeUp()
        snapshot("tour-home-end")
        app.buttons["tab.Notes"].tap()
        starting("Christmas 2026").tap()
        XCTAssertTrue(app.buttons["list.add"].waitForExistence(timeout: 4) || app.swipeUpUntil("list.add"))
        snapshot("tour-list")
        app.buttons["tab.Notes"].tap()
        starting("Christmas schedule").tap()
        XCTAssertTrue(app.descendants(matching: .any)["note.title"].firstMatch.waitForExistence(timeout: 4))
        snapshot("tour-schedule")
        app.buttons["tab.Household"].tap()
        let memory = app.buttons["Household memory"]
        XCTAssertTrue(app.buttons["Weekly check-in"].waitForExistence(timeout: 4))
        scroll(to: memory, in: app)
        memory.tap()
        XCTAssertTrue(app.textFields["memory.search"].waitForExistence(timeout: 4))
        snapshot("tour-memory")
    }

    /// Dust over the app never gets in the way of a tap, and doing the routines clears it.
    func testDustLetsTouchesThrough() {
        let app = launch(["-dust.shown", "YES"])
        snapshot("dust-half-fresh")
        app.buttons["tab.Household"].tap()
        let summary = app.staticTexts["household.rooms.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 4))
        XCTAssertEqual(summary.label, "2 routines today · 25 min")
        XCTAssertEqual(app.buttons["household.room.Bathroom"].value as? String, "1 left · 15 min")
        snapshot("dust-household")
        for routine in ["Change the sheets", "Clean the shower"] {
            app.buttons["Complete \(routine)"].firstMatch.tap()
        }
        XCTAssertEqual(summary.label, "All done today")
        XCTAssertEqual(app.buttons["household.room.Bathroom"].value as? String, "All done today")
        sleep(2)
        snapshot("dust-gone")
    }

    /// One tap pauses every routine, and another brings them back. With dust turned off, nothing gathers.
    func testRoutinesPauseTogether() {
        let app = launch(["-uitestDusty", "-dust.shown", "NO"])
        snapshot("dust-off-home")
        app.buttons["tab.Household"].tap()
        let summary = app.staticTexts["household.rooms.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 4))
        XCTAssertEqual(summary.label, "4 routines today · 45 min")
        snapshot("dust-off-household")
        let pause = app.buttons["Pause routines"]
        scroll(to: pause, in: app)
        pause.tap()
        let resume = app.buttons["Resume routines"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        app.swipeDown()
        XCTAssertTrue(app.staticTexts["Routines are paused, so nothing is due."].waitForExistence(timeout: 4))
        XCTAssertEqual(summary.label, "Paused")
        XCTAssertEqual(app.buttons["household.room.Bathroom"].value as? String, "Paused")
        XCTAssertFalse(app.buttons["Complete Clean the shower"].exists)
        snapshot("routines-paused")
        scroll(to: resume, in: app)
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 4))
        XCTAssertEqual(summary.label, "4 routines today · 45 min")
        app.buttons["tab.Home"].tap()
        app.buttons["Household settings"].tap()
        let dust = app.switches["settings.dust"]
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4))
        scroll(to: dust, in: app)
        XCTAssertEqual(dust.value as? String, "0")
        XCTAssertFalse(app.descendants(matching: .any)["settings.freshness"].firstMatch.exists)
        snapshot("dust-setting")
    }

    /// Whoever ticks a task gets the credit. It can be given to the partner, and then thanked.
    func testCreditAndThanksGoToWhoDidIt() {
        let app = launch()
        app.buttons["Complete Book the daycare meeting"].firstMatch.tap()
        let fold = app.buttons["4 done today"]
        XCTAssertTrue(fold.waitForExistence(timeout: 4))
        // Clear of the bar that offers Undo for a while.
        app.swipeUp(velocity: .slow)
        fold.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch.tap()
        let by = app.buttons["done.by"]
        XCTAssertTrue(by.waitForExistence(timeout: 5))
        XCTAssertTrue(by.label.contains("Anna"), by.label)
        snapshot("credit-mine")
        by.tap()
        app.buttons["Mikko"].firstMatch.tap()
        let thank = app.buttons["Thank Mikko"]
        XCTAssertTrue(thank.waitForExistence(timeout: 4))
        sleep(1)
        snapshot("credit-partner")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(thank.firstMatch.waitForExistence(timeout: 4))
        snapshot("credit-home")
        thank.firstMatch.tap()
        XCTAssertTrue(app.images["Thanks sent to Mikko"].firstMatch.waitForExistence(timeout: 4))
        snapshot("credit-thanked")
    }

    /// A rhythm can be chosen without the AI.
    func testATaskCanRepeat() {
        let app = launch()
        app.staticTexts["Book the daycare meeting"].firstMatch.tap()
        let options = app.buttons["Task options"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        app.buttons["Edit"].tap()
        let rhythm = app.buttons["task.repeat"].firstMatch
        XCTAssertTrue(rhythm.waitForExistence(timeout: 4))
        rhythm.tap()
        XCTAssertTrue(app.buttons["Every month"].waitForExistence(timeout: 4))
        snapshot("repeat-choices")
        app.buttons["Another interval"].tap()
        XCTAssertTrue(app.steppers.firstMatch.waitForExistence(timeout: 4))
        snapshot("repeat-custom")
        rhythm.tap()
        app.buttons["Every month"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Every month"].waitForExistence(timeout: 4))
        snapshot("repeat-task")
    }

    /// Home folds away what was done today, routines too. Reopening a task takes it out again.
    func testHomeShowsWhatWasDoneToday() {
        let app = launch()
        let fold = app.buttons["3 done today"]
        XCTAssertTrue(fold.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["25 min total"].exists)
        let shower = app.buttons["Complete Clean the shower"].firstMatch
        scroll(to: shower, in: app)
        shower.tap()
        XCTAssertTrue(app.staticTexts["10 min total"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["25 min total"].exists)
        XCTAssertTrue(app.buttons["Complete Change the sheets"].exists)
        let more = app.buttons["4 done today"]
        XCTAssertTrue(more.waitForExistence(timeout: 4), "a routine counts")
        scroll(to: more, in: app)
        more.tap()
        let routine = app.buttons["Done Clean the shower"]
        XCTAssertTrue(routine.waitForExistence(timeout: 4))
        XCTAssertFalse(routine.isEnabled)
        sleep(1)
        snapshot("done-today")
        let reopen = app.buttons["Reopen Order school photos"]
        scroll(to: reopen, in: app)
        reopen.tap()
        XCTAssertTrue(app.buttons["3 done today"].waitForExistence(timeout: 4))
    }

    /// Dust also settles on sheets and full-screen pages, and they still work under it.
    func testDustSettlesOnEveryScreen() {
        let app = launch(["-uitestDusty", "-dust.shown", "YES"])
        XCTAssertTrue(app.buttons["tasks.open"].waitForExistence(timeout: 5))
        snapshot("dusty-home")
        app.buttons["Household settings"].tap()
        let reminders = app.switches["settings.reminders"]
        XCTAssertTrue(reminders.waitForExistence(timeout: 4))
        XCTAssertTrue(reminders.isHittable)
        sleep(1)
        snapshot("dusty-settings")
        scroll(to: app.switches["settings.dust"], in: app)
        let freshness = app.descendants(matching: .any)["settings.freshness"].firstMatch
        XCTAssertTrue(freshness.waitForExistence(timeout: 4))
        XCTAssertTrue(freshness.label.contains("0% fresh") || freshness.value as? String == "0% fresh" || app.staticTexts["0% fresh"].exists)
        app.terminate()
        app.launch()
        app.buttons["tab.Household"].tap()
        let summary = app.staticTexts["household.rooms.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 4))
        XCTAssertEqual(summary.label, "4 routines today · 45 min")
        let weekly = app.buttons["Weekly check-in"]
        scroll(to: weekly, in: app)
        weekly.tap()
        XCTAssertTrue(app.buttons["Finish check-in"].waitForExistence(timeout: 4))
        sleep(1)
        snapshot("dusty-check-in")
        app.buttons["Finish check-in"].tap()
        XCTAssertTrue(app.buttons["Weekly check-in"].waitForExistence(timeout: 4))
    }

    func testEventInvitationStartsAFreshHouseholdDraftWithoutMessages() {
        let app = launchInFinnish()
        app.buttons["tab.Ask"].tap()
        app.buttons["Mitä tälle päivälle on jäljellä?"].tap()
        let reply = app.buttons["reply.options"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 10))
        app.buttons["tab.Home"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hammaslääkäri'")).firstMatch.tap()
        let invite = app.buttons["event.discussion.invite"]
        XCTAssertTrue(invite.waitForExistence(timeout: 5))
        XCTAssertEqual(invite.label, "Avaa Kysy-näkymä")
        snapshot("fi-event-discussion")
        let message = app.descendants(matching: .any)["event.comment"].firstMatch
        message.tap()
        message.typeText("Muista paperit")
        app.buttons["event.discussion.send"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Muista paperit'")).firstMatch.waitForExistence(timeout: 4))
        message.tap()
        message.typeText("Lähdetään ajoissa")
        invite.tap()
        let question = app.descendants(matching: .any)["ask.message"].firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Uusi keskustelu"].exists)
        assertNoAudienceControls(app)
        let draft = question.value as? String ?? ""
        XCTAssertTrue(draft.contains("Hammaslääkäri"))
        XCTAssertFalse(draft.contains("Muista paperit"))
        XCTAssertFalse(draft.contains("Lähdetään ajoissa"))
        XCTAssertFalse(draft.contains("Töölön hammasklinikka"))
        XCTAssertFalse(reply.exists)
        snapshot("fi-event-ask")
        app.buttons["ask.chats"].tap()
        let topic = app.buttons["chat.Uusi keskustelu"]
        XCTAssertTrue(topic.waitForExistence(timeout: 4))
        XCTAssertTrue(topic.label.contains("Lähettämätön luonnos"))
        app.buttons["chat.Yleinen"].tap()
        XCTAssertTrue(reply.waitForExistence(timeout: 4), "the previous conversation is still in General")
        XCTAssertNotEqual(question.value as? String, draft)
    }

    func testTodayShowsCalendarEvents() {
        let app = launch()
        XCTAssertTrue(app.buttons["calendar.open"].waitForExistence(timeout: 4))
        snapshot("today-calendar")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dentist'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Töölö dental clinic"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Open in Apple Calendar"].exists)
        snapshot("event-detail")
        let field = app.descendants(matching: .any)["event.comment"].firstMatch
        field.tap()
        field.typeText("Bring the referral")
        app.buttons["event.discussion.send"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Bring the referral'")).firstMatch.waitForExistence(timeout: 4))
        snapshot("event-comment")
        app.navigationBars.buttons.firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dentist' AND label CONTAINS '1 comment'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 4), "the day shows there is one")
    }

    func testMonthCalendarShowsEventsByDay() {
        let app = launch()
        app.buttons["calendar.open"].firstMatch.tap()
        let header = app.staticTexts[Date.now.formatted(.dateTime.month(.wide).year())]
        XCTAssertTrue(header.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["2 events"].exists)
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
        openTasks(app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Discussion"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["ask.message"].firstMatch.exists, "there is no separate AI composer")
        let field = app.descendants(matching: .any)["task.comment"].firstMatch
        scroll(to: field, in: app)
        field.tap()
        field.typeText("I’ll send the email tonight")
        let send = app.buttons["task.discussion.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 4))
        XCTAssertEqual(send.label, "Send message")
        send.tap()
        let posted = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'I’ll send the email tonight'")).firstMatch
        XCTAssertTrue(posted.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tuesday afternoon works'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["reply.options"].firstMatch.exists, "a normal message doesn't ask the assistant")
        snapshot("task-comments")
    }

    func testInvitingHuusholdForOneTaskMessage() {
        let app = launch()
        app.staticTexts["Book the daycare meeting"].firstMatch.tap()
        let invite = app.buttons["task.discussion.invite"]
        XCTAssertTrue(invite.waitForExistence(timeout: 5))
        scroll(to: invite, in: app)
        invite.tap()
        let field = app.descendants(matching: .any)["task.comment"].firstMatch
        field.tap()
        field.typeText("Break it into steps")
        let send = app.buttons["task.discussion.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 4))
        XCTAssertEqual(send.label, "Ask")
        send.tap()

        let answers = app.buttons.matching(identifier: "reply.options")
        XCTAssertTrue(answers.firstMatch.waitForExistence(timeout: 20))
        let question = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Break it into steps'")).firstMatch
        XCTAssertTrue(question.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tuesday afternoon works'")).firstMatch.exists)
        snapshot("task-discussion")

        scroll(to: field, in: app)
        field.tap()
        field.typeText("Thanks, I can take it from here")
        XCTAssertTrue(send.waitForExistence(timeout: 4))
        XCTAssertEqual(send.label, "Send message", "the invitation applies only to the previous message")
        send.tap()
        let comment = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'I can take it from here'")).firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 4))
        XCTAssertEqual(answers.count, 1)

        deleteTaskAIMessages(app)
        XCTAssertTrue(answers.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertFalse(question.exists)
        XCTAssertTrue(comment.exists, "deleting AI exchanges keeps household messages")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tuesday afternoon works'")).firstMatch.exists)
    }

    func testFinnishMentionAndReviewingStepsInTheDiscussion() {
        let app = launchInFinnish()
        app.staticTexts["Varaa vasukeskustelu"].firstMatch.tap()
        let field = app.descendants(matching: .any)["task.comment"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        scroll(to: field, in: app)
        field.tap()
        field.typeText("@Huushold lisää vaihe: Soita Marille")
        let send = app.buttons["task.discussion.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 4))
        XCTAssertEqual(send.label, "Kysy")
        assertNoAudienceControls(app)
        XCTAssertFalse(app.staticTexts["Kysymys ja vastaus näkyvät teille molemmille."].exists)
        snapshot("fi-task-question")
        send.tap()
        let accept = app.buttons["ask.review.apply"]
        XCTAssertTrue(accept.waitForExistence(timeout: 8))
        XCTAssertEqual(accept.label, "Lisää vaihe")
        scroll(to: accept, in: app)
        let step = app.buttons["Merkitse Soita Marille"]
        XCTAssertFalse(step.exists)
        snapshot("fi-task-discussion")
        accept.tap()
        XCTAssertTrue(step.waitForExistence(timeout: 4))
        let undo = app.buttons["Kumoa"].firstMatch
        scroll(to: undo, in: app)
        undo.tap()
        XCTAssertTrue(step.waitForNonExistence(timeout: 4))
    }

    func testTaskQuestionFromAskJoinsTheTaskDiscussion() {
        let app = launch()
        app.buttons["tab.Ask"].tap()
        app.buttons["ask.chats"].tap()
        app.buttons["ask.history.new"].tap()
        app.buttons["Book the daycare meeting"].firstMatch.tap()
        let steps = app.buttons["Break it into steps"]
        XCTAssertTrue(steps.waitForExistence(timeout: 4))
        assertNoAudienceControls(app)
        steps.tap()
        XCTAssertTrue(app.buttons["reply.options"].firstMatch.waitForExistence(timeout: 20))

        openTasks(app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Book the daycare meeting'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Discussion"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tuesday afternoon works'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Break it into steps'")).firstMatch.exists)
        XCTAssertEqual(app.buttons.matching(identifier: "reply.options").count, 1)
        XCTAssertTrue(app.buttons["ask.review.apply"].exists)
        assertNoAudienceControls(app)
        snapshot("task-question-from-ask")
    }

    /// Runs only while Tools/claude-bridge.py is running on the Mac.
    func testAskWithClaudeOnThisMac() async throws {
        let bridge = URL(string: "http://127.0.0.1:8787/v1/models")!
        let status = try? await (URLSession.shared.data(from: bridge).1 as? HTTPURLResponse)?.statusCode
        try XCTSkipUnless(status == 200, "Start python3 Tools/claude-bridge.py to run this test.")
        await MainActor.run {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments += ["-uitest", "-AppleLanguages", "(en)", "-localClaude", "-ask.source", "claude", "-ask.agentAgreed", "YES"]
            app.launch()
            app.buttons["tab.Ask"].tap()
            let field = app.textFields["ask.message"]
            field.tap()
            field.typeText("Add a task for Mikko to fix the bike tomorrow")
            app.buttons["Send"].tap()
            XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 90))
            snapshot("ask-local-claude")
            openTasks(app)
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
        XCTAssertTrue(notice.waitForNonExistence(timeout: 5))
        app.buttons["Household settings"].tap()
        openHistory(app)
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
        app.buttons["capture.review"].tap()
        app.buttons["Add to Tasks"].tap()
        XCTAssertTrue(app.buttons["Complete Book the cabin"].waitForExistence(timeout: 5))
        XCTAssertTrue(note.waitForNonExistence(timeout: 5), "the sheet has closed")
        sleep(1)
        app.buttons["Household settings"].tap()
        openHistory(app)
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

    /// A note started from Home is pinned, so it's there on the way back. One left empty isn't kept.
    func testNewPinnedNoteFromToday() {
        let app = launch()
        let add = app.buttons["pinned.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        let edge = app.buttons["tab.Home"].frame.minY - 20
        for _ in 0..<6 where add.frame.maxY > edge - 80 { app.swipeUp(velocity: .slow) }
        snapshot("pinned-add")
        add.tap()
        let title = app.descendants(matching: .any)["note.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["New note"].exists)
        add.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Wifi and codes")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Wifi and codes'")).firstMatch.waitForExistence(timeout: 5))
        snapshot("pinned-added")
    }

    func testSectionsPerPerson() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        app.buttons["New note"].tap()
        let title = app.descendants(matching: .any)["note.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Cabin trip")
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

    func testANoteMixesTextChecklistAndTable() {
        let app = launch()
        func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        app.buttons["tab.Notes"].tap()
        app.buttons["New note"].tap()
        XCTAssertTrue(any("note.title").waitForExistence(timeout: 5))
        any("note.title").tap()
        // Return goes on to the text, as in Apple Notes.
        any("note.title").typeText("Ski trip\n")
        XCTAssertTrue(any("note.body").waitForExistence(timeout: 4))
        any("note.body").typeText("Rental opens at nine.\nAsk for Pekka.")
        app.buttons["table.add"].tap()
        let cell = any("table.cell.1.1")
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        cell.typeText("Who\n")
        any("table.cell.1.2").typeText("Boots\n")
        any("table.cell.2.1").typeText("Ella\n")
        any("table.cell.2.2").typeText("33\n")
        XCTAssertTrue(any("table.cell.3.1").waitForExistence(timeout: 4), "Return in the last cell starts a row")
        snapshot("note-table")
        app.buttons["Done"].firstMatch.tap()
        app.buttons["list.add"].tap()
        any("quick.item").typeText("Wax the skis\n")
        XCTAssertTrue(app.buttons["Wax the skis"].waitForExistence(timeout: 4))
        app.buttons["Done"].firstMatch.tap()
        snapshot("note-mixed")

        // It's all there after leaving and coming back.
        app.buttons["tab.Notes"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ski trip'")).firstMatch.tap()
        XCTAssertTrue(any("note.body").waitForExistence(timeout: 4))
        XCTAssertEqual(any("note.body").value as? String, "Rental opens at nine.\nAsk for Pekka.")
        XCTAssertEqual(any("table.cell.2.2").value as? String, "33")
        XCTAssertLessThan(any("note.body").frame.minY, any("table.cell.1.1").frame.minY, "text started first stays first")
        XCTAssertTrue(app.buttons["Check Wax the skis"].exists)
    }

    func testClearingAnEntryRemovesItsLine() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Groceries'")).firstMatch.tap()
        let entry = app.buttons["Check Avocados"]
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Avocados'")).firstMatch
        func clear() {
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            let field = app.descendants(matching: .any).matching(NSPredicate(format: "value == 'Avocados'")).firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            // Not tapped again: the line has the keyboard as soon as it opens, also after Undo.
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, "the line has the keyboard")
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10))
        }
        clear()
        sleep(2)  // Longer than the pause that saves.
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(entry.waitForNonExistence(timeout: 4), "no empty line and no old text")
        XCTAssertTrue(app.buttons["Check Baby spinach"].exists)
        snapshot("note-line-removed")
        app.buttons["Undo"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 4))

        clear()
        app.typeText("\n")
        XCTAssertTrue(entry.waitForNonExistence(timeout: 4))
        app.buttons["Undo"].tap()
        clear()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Groceries'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Check Baby spinach"].waitForExistence(timeout: 5))
        XCTAssertFalse(entry.exists, "leaving the page counts too")
    }

    func testAnUntouchedNewNoteIsNotKept() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New note'"))
        app.buttons["New note"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["note.title"].firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["New note"].waitForExistence(timeout: 4))
        XCTAssertEqual(rows.count, 1, "only the add button")
    }

    func testNewListAndQuickEntry() {
        let app = launch()
        app.buttons["tab.Notes"].tap()
        app.buttons["New note"].tap()
        let title = app.descendants(matching: .any)["note.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Cottage weekend")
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

extension XCUIApplication {
    /// Scrolls down until a button in a lazy list exists.
    fileprivate func swipeUpUntil(_ id: String) -> Bool {
        for _ in 0..<4 where !buttons[id].exists { swipeUp() }
        return buttons[id].exists
    }
}
