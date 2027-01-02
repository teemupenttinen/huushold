import XCTest

@testable import Huushold

@MainActor
final class WatchTests: XCTestCase {
    private let route = OpenAIRoute(via: "Test", model: "test", keyed: true, token: { _ in "test" })
    private var file: URL!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appending(path: "WatchDesk-\(UUID()).json")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: file) }

    /// Adds a task as the AI would, and answers in the chat.
    private func answering(_ text: String = "Added.", title: String? = "Book the dentist", asked: @escaping () -> Void = {})
        -> (String, NestStore, OpenAIRoute) async -> AskRunner.Outcome
    {
        { _, store, _ in
            asked()
            let run = AgentRun(store: store)
            _ = run.context(question: "", attachedList: nil, attachedTask: nil)
            if let title { _ = run.perform("create_task", arguments: #"{"title":"\#(title)"}"#) }
            let line = ChatLine(author: "Huushold", text: text, assistant: true, actions: run.log())
            store.board.messages.append(line)
            return .answered(line.id)
        }
    }

    private func desk(_ store: NestStore, ask: @escaping (String, NestStore, OpenAIRoute) async -> AskRunner.Outcome) -> WatchDesk {
        let desk = WatchDesk(store: store, file: file)
        desk.route = { self.route }
        desk.agreed = { _ in true }
        desk.ask = ask
        return desk
    }

    func testMessagesSurviveTheTrip() {
        let said = WatchSaid(text: "Osta maitoa ja soita äidille")
        for talk in [WatchTalk.said(said), .undo(said.id), .reply(WatchReply(id: said.id, state: .done, lines: ["Added"], text: "Ok"))] {
            XCTAssertEqual(WatchTalk(talk.message), talk)
            XCTAssertTrue(PropertyListSerialization.propertyList(talk.message, isValidFor: .binary))
        }
        XCTAssertNil(WatchTalk([:]))
        XCTAssertNil(WatchTalk(["talk": Data("{}".utf8)]))
    }

    func testWhatWasSaidIsDoneOnceAndCanBeUndone() async throws {
        let store = NestStore(ephemeral: true)
        let before = store.board.tasks
        var asked = 0
        let desk = desk(store, ask: answering { asked += 1 })
        let said = WatchSaid(text: "Book the dentist")

        let reply = await desk.hear(said)
        XCTAssertEqual(reply.state, .done)
        XCTAssertEqual(reply.lines.count, 1)
        XCTAssertTrue(reply.lines[0].contains("Book the dentist"))
        XCTAssertEqual(store.board.tasks.count, before.count + 1)

        // The same words can arrive again when the first answer got lost, also after a restart.
        let second = await desk.hear(said)
        let restarted = await self.desk(store, ask: answering { asked += 1 }).hear(said)
        XCTAssertEqual(second, reply)
        XCTAssertEqual(restarted, reply)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(store.board.tasks.count, before.count + 1)

        XCTAssertEqual(desk.undo(said.id)?.state, .undone)
        XCTAssertEqual(store.board.tasks, before)
        XCTAssertEqual(desk.undo(said.id)?.state, .undone)
        XCTAssertNil(desk.undo(UUID()))
    }

    func testTheSameWordsArrivingWhileUnderWayJoinIn() async {
        let store = NestStore(ephemeral: true)
        var asked = 0
        let answer = answering { asked += 1 }
        let desk = desk(store) { text, store, route in
            try? await Task.sleep(for: .milliseconds(100))
            return await answer(text, store, route)
        }
        let said = WatchSaid(text: "Book the dentist")
        async let first = desk.hear(said)
        async let second = desk.hear(said)
        let replies = await [first, second]
        XCTAssertEqual(replies.map(\.state), [.done, .done])
        XCTAssertEqual(asked, 1)
    }

    func testAQuestionIsAnsweredWithoutLinks() async {
        let store = NestStore(ephemeral: true)
        let desk = desk(store, ask: answering("## Today\n**One** task: [Book it](huushold://task/1)", title: nil))
        let reply = await desk.hear(WatchSaid(text: "What's on today?"))
        XCTAssertEqual(reply.state, .answer)
        XCTAssertEqual(reply.text, "Today\nOne task: Book it")
        XCTAssertTrue(reply.lines.isEmpty)
    }

    func testNothingSaidIsLostWithoutAnAI() async {
        for (state, hasRoute, agreed, locked) in [(WatchReply.State.review, false, true, false), (.locked, false, true, true), (.consent, true, false, false)] {
            let store = NestStore(ephemeral: true)
            let desk = desk(store) { _, _, _ in
                XCTFail("Nothing may be sent")
                return .failed(nil)
            }
            if !hasRoute { desk.route = { nil } }
            desk.agreed = { _ in agreed }
            desk.locked = { locked }
            let said = WatchSaid(text: "Buy milk")
            let reply = await desk.hear(said)
            XCTAssertEqual(reply.state, state)
            XCTAssertEqual(store.shared.map(\.id), [said.id])
            XCTAssertEqual(store.shared.first?.text, "Buy milk")
            XCTAssertEqual(store.shared.first?.spoken, true)
        }
    }

    func testBeforeTheFirstUnlockItIsAskedAgainLater() async {
        let store = NestStore(ephemeral: true)
        let desk = desk(store, ask: answering())
        desk.readable = { false }
        let said = WatchSaid(text: "Book the dentist")
        var reply = await desk.hear(said)
        XCTAssertEqual(reply.state, .locked)
        XCTAssertTrue(store.shared.isEmpty)
        desk.readable = { true }
        reply = await desk.hear(said)
        XCTAssertEqual(reply.state, .done)
    }

    func testAFailureWaitsOnHomeAndCanBeTriedAgain() async {
        let store = NestStore(ephemeral: true)
        let desk = desk(store) { _, _, _ in .failed("No connection") }
        var said = WatchSaid(text: "Book the dentist")
        var reply = await desk.hear(said)
        XCTAssertEqual(reply.state, .failed)
        XCTAssertEqual(store.shared.map(\.id), [said.id])

        desk.ask = answering()
        // Arriving again by itself isn't a new try.
        reply = await desk.hear(said)
        XCTAssertEqual(reply.state, .failed)
        said.again = true
        reply = await desk.hear(said)
        XCTAssertEqual(reply.state, .done)
        XCTAssertTrue(store.shared.isEmpty)
    }

    func testATryAfterItWasHandledOnTheIPhoneDoesNothing() async throws {
        let store = NestStore(ephemeral: true)
        let desk = desk(store) { _, _, _ in .failed(nil) }
        var said = WatchSaid(text: "Book the dentist")
        _ = await desk.hear(said)
        store.finishShared(try XCTUnwrap(store.shared.first))
        desk.ask = { _, _, _ in
            XCTFail("It was done already")
            return .failed(nil)
        }
        said.again = true
        let reply = await desk.hear(said)
        XCTAssertEqual(reply.state, .answer)
        XCTAssertTrue(store.shared.isEmpty)
    }

    func testStoppedWorkWaitsOnHome() async {
        let store = NestStore(ephemeral: true)
        let desk = desk(store) { _, _, _ in
            try? await Task.sleep(for: .seconds(20))
            return .failed(nil)
        }
        let said = WatchSaid(text: "Book the dentist")
        let work = Task { await desk.hear(said) }
        try? await Task.sleep(for: .milliseconds(50))
        desk.stop(said.id)
        let reply = await work.value
        XCTAssertEqual(reply.state, .failed)
        XCTAssertEqual(store.shared.map(\.id), [said.id])
    }

    func testWorkCutOffByARestartWaitsWithoutOpeningByItself() async {
        let store = NestStore(ephemeral: true)
        let said = WatchSaid(text: "Book the dentist")
        var first: WatchDesk? = desk(store) { _, _, _ in
            try? await Task.sleep(for: .seconds(20))
            return .failed(nil)
        }
        let work = Task { [first] in await first?.hear(said) }
        try? await Task.sleep(for: .milliseconds(50))

        let next = NestStore(ephemeral: true)
        let reply = await desk(next, ask: answering()).hear(said)
        XCTAssertEqual(reply.state, .failed)
        XCTAssertEqual(next.shared.map(\.seen), [true])
        first?.stop(said.id)
        _ = await work.value
        first = nil
    }

    func testTheKeychainIsLooserOnlyWithAWatch() {
        let before = SecretAccess.whileLocked
        defer { SecretAccess.whileLocked = before }
        SecretAccess.whileLocked = false
        XCTAssertEqual(SecretAccess.level, kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        SecretAccess.whileLocked = true
        XCTAssertEqual(SecretAccess.level, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly)
    }
}
