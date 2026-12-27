import XCTest

@testable import Huushold

@MainActor
final class LinkTests: XCTestCase {
    private let shoes = WebLink(
        "https://www.prisma.fi/tuotteet/1?utm_source=openai&koko=27", title: "Kuoma Lumi [27]", price: "64,95 €",
        detail: "size 27 · new", note: "Warm lining.")!

    func testOnlyOrdinaryWebAddressesBecomeLinks() {
        XCTAssertEqual(shoes.id, "https://www.prisma.fi/tuotteet/1?koko=27", "tracking goes")
        XCTAssertEqual(shoes.site, "prisma.fi")
        XCTAssertEqual(WebLink("https://a.fi/x_(1)")?.id, "https://a.fi/x_%281%29")
        XCTAssertEqual(WebLink.typed(" prisma.fi/kengat ")?.id, "https://prisma.fi/kengat")
        for bad in ["javascript:alert(1)", "huushold://task/1", "file:///etc/hosts", "https://", "https://localhost/x", "https://prisma.fi@evil.example/x", "two words"] {
            XCTAssertNil(WebLink(bad), bad)
        }
    }

    func testAnyLinkOnItsOwnLineIsACard() {
        XCTAssertEqual(ReplyBlock.parse(shoes.markdown), [.web(shoes)], "what the app writes reads back the same")
        let bare = WebLink("https://martat.fi/reseptit/pulla", title: "Pulla")!
        XCTAssertEqual(ReplyBlock.parse(bare.markdown), [.web(bare)])
        XCTAssertEqual(ReplyBlock.parse("- [Pulla](https://martat.fi/reseptit/pulla)"), [.web(bare)])
        XCTAssertEqual(ReplyBlock.parse("https://martat.fi/a"), [.web(WebLink("https://martat.fi/a")!)])
        guard case .web(let loose)? = ReplyBlock.parse("[Lumi](https://a.fi/1) – 52 € · size 27 · fits").first else { return XCTFail() }
        XCTAssertEqual([loose.price, loose.detail, loose.note], ["52 €", "size 27", "fits"])
        guard case .web(let plain)? = ReplyBlock.parse("[Lumi](https://a.fi/1) | 56,95 | new").first else { return XCTFail() }
        XCTAssertEqual([plain.price, plain.detail], ["56,95", "new"])
        for sentence in ["See [Prisma](https://prisma.fi/1) for more", "[A](https://a.fi/1) or - [B](https://b.fi/1)"] {
            XCTAssertEqual(ReplyBlock.parse(sentence), [.text(sentence)])
        }
        XCTAssertEqual("Try [Prisma](https://prisma.fi/1).".withoutReplyLinks, "Try Prisma.")
        XCTAssertEqual("Try [Prisma](https://prisma.fi/1).".copyableReply, "Try Prisma (https://prisma.fi/1).")
    }

    func testASearchBecomesCardsThatCanBeSavedAndTurnedDown() async throws {
        let store = NestStore(ephemeral: true)
        store.start(.example(), demo: true)
        let task = store.board.tasks.first { !$0.personal && $0.completed == nil }!
        let run = AgentRun(store: store)
        run.inFinland = true
        let notes = run.context(question: "", attachedList: nil, attachedTask: task.id)
        var asked = ""
        let found = try await run.search(#"{"request":"winter shoes size 27","marketplace_words":"talvikengät 27"}"#) { request, _ in
            asked = request
            XCTAssertEqual(run.searching, request)
            func find(_ title: String, _ url: String, _ checked: Bool) -> WebFinds.Find {
                .init(title: title, url: url, price: "50 €", details: "size 27", note: "Warm.", checked: checked)
            }
            return WebFinds(answer: "Two fit.", finds: [
                find("Lumi", "https://prisma.fi/1", true), find("Vikkelä", "https://ninyes.fi/2", false),
                find("Fake", "javascript:x", true), find("Lumi again", "https://prisma.fi/1", true),
            ])
        }
        XCTAssertEqual(asked, "winter shoes size 27", "nothing else about the household goes to the search")
        XCTAssertNil(run.searching)
        XCTAssertFalse(notes.contains("ninyes"))
        XCTAssertFalse(found.contains("Fake") || found.contains("Lumi again"))
        let refs = found.matches(of: #/(?m)^(w\d+)\s/#).map { String($0.1) }
        XCTAssertEqual(refs.count, 4, "two finds, then Tori and Vinted: \(found)")

        let reply = run.linked("I'd take the first.\n[[\(refs[0])]]\n- [[\(refs[1])]]\n[[\(refs[2])]]\nSee [[\(refs[0])]] first.")
        let blocks = ReplyBlock.parse(reply)
        XCTAssertEqual(blocks.count, 5)
        guard case .web(let first) = blocks[1], case .web(let second) = blocks[2], case .web(let tori) = blocks[3] else { return XCTFail(reply) }
        XCTAssertEqual([first.title, first.price, first.detail, first.note], ["Lumi", "50 €", "size 27", "Warm."])
        XCTAssertTrue(second.detail.contains("price not checked"))
        XCTAssertEqual(tori.id, "https://www.tori.fi/recommerce/forsale/search?q=talvikeng%C3%A4t%2027")
        XCTAssertEqual(blocks[4], .text("See [Lumi](https://prisma.fi/1) first."))

        // Later in the same chat the cards still have refs, except the one turned down.
        store.board.messages.append(
            ChatLine(author: "Huushold", text: reply, assistant: true, taskID: task.id, hidden: [second]))
        let next = AgentRun(store: store)
        next.inFinland = false
        let later = next.context(question: "", attachedList: nil, attachedTask: task.id)
        XCTAssertTrue(later.contains("Pages turned down, don't suggest again: Vikkelä (ninyes.fi)"))
        let key = try XCTUnwrap(later.firstMatch(of: /(w\d+) Lumi \| 50 €/)).1
        let taskKey = try XCTUnwrap(later.firstMatch(of: /opened this chat from task (t\d+)/)).1
        let again = try await next.search(#"{"request":"more"}"#) { _, unwanted in
            XCTAssertEqual(unwanted, ["Vikkelä"])
            return WebFinds(answer: "", finds: [.init(title: "Vikkelä", url: "https://ninyes.fi/2", price: "", details: "", note: "", checked: true)])
        }
        XCTAssertTrue(again.contains("No pages to show"))
        XCTAssertEqual(next.perform("save_links", arguments: #"{"to":"\#(taskKey)","pages":["\#(key)"]}"#), "Saved.")
        XCTAssertEqual(store.board.tasks[id: task.id]?.links, [first])
        let answer = ChatLine(author: "Huushold", text: "Saved.", assistant: true, actions: next.log())
        store.board.messages.append(answer)
        store.undoActions(of: answer.id)
        XCTAssertNil(store.board.tasks[id: task.id]?.links)
    }

    func testAFailedSearchIsToldAndTheThirdIsTheLast() async throws {
        let store = NestStore(ephemeral: true)
        let run = AgentRun(store: store)
        run.inFinland = false
        for _ in 0..<3 {
            let result = try await run.search(#"{"request":"x"}"#) { _, _ in throw ChatFailure.offline }
            XCTAssertTrue(result.contains("The search failed"))
        }
        let fourth = try await run.search(#"{"request":"x"}"#) { _, _ in XCTFail(); throw ChatFailure.offline }
        XCTAssertTrue(fourth.hasPrefix("Error"))
    }

    func testSavedPagesSyncOnceEach() throws {
        var board = Board()
        let task = NestTask(title: "Buy shoes", owner: "Anna")
        board.tasks = [task]
        board.lists = [NestList(title: "Wishes")]
        board.save(shoes, task: task.id)
        board.save(shoes, list: board.lists[0].id)
        board.save(shoes, list: board.lists[0].id)
        let back = try BoardCodec.decode(BoardCodec.encode(board, previous: []))
        XCTAssertEqual(back.tasks[0].links, [shoes])
        XCTAssertEqual(back.lists[0].items.map(\.link), [shoes], "the same page once")
        XCTAssertFalse(back.lists[0].items[0].isCheck)
        XCTAssertEqual(back.lists[0].items[0].title, shoes.title, "older versions show it as an item")
        board.removeLink(shoes.id, task: task.id)
        XCTAssertNil(board.tasks[0].links)
        // Tasks from before links still load.
        let old = try JSONEncoder().encode(task)
        XCTAssertNil(try JSONDecoder().decode(NestTask.self, from: old).links)
    }

    // MARK: Task discussion

    func testHuusholdJoinsOnlyByButtonOrStandaloneMention() {
        let question = "Mitä vielä tarvitaan?"
        let invited = TaskDiscussionDraft("  \(question)\n", invited: true)
        XCTAssertTrue(invited.asksHuushold)
        XCTAssertEqual(invited.body, question)

        for text in ["@Huushold, \(question)", "Mitä @HUUSHOLD vielä tarvitaan?", "\(question)\n@huushold", "(@Huushold) \(question)"] {
            let draft = TaskDiscussionDraft(text, invited: false)
            XCTAssertTrue(draft.asksHuushold, text)
            XCTAssertEqual(draft.body, question, text)
        }
        XCTAssertEqual(TaskDiscussionDraft("@Huushold: \(question)", invited: true).body, question)
        let empty = TaskDiscussionDraft(" @Huushold ", invited: false)
        XCTAssertTrue(empty.asksHuushold)
        XCTAssertEqual(empty.body, "")

        for text in ["Huushold auttaa", "Lähetä tämä\n  Annalle", "anna@Huushold.fi", "ää@Huushold", "@Huushold.fi", "@Huusholdilta", "@Huushold_2"] {
            let draft = TaskDiscussionDraft(" \(text)\n", invited: false)
            XCTAssertFalse(draft.asksHuushold, text)
            XCTAssertEqual(draft.body, text)
        }
    }

    func testTaskDiscussionExcludesLegacyAndOtherTaskChats() {
        let shared = NestTask(title: "Shoes", owner: "Anna")
        let other = NestTask(title: "Boots", owner: "Mikko")
        let personal = NestTask(title: "Gift", owner: "Anna", personal: true)
        let question = ChatLine(author: "Anna", text: "Which size?", taskID: shared.id)
        let secret = ChatLine(author: "Anna", text: "Gift ideas?", personal: true, taskID: personal.id)
        var board = Board()
        board.tasks = [shared, other, personal]
        board.messages = [
            question, secret,
            ChatLine(author: "Anna", text: "My budget", personal: true, taskID: shared.id),
            ChatLine(author: "Mikko", text: "Which boots?", taskID: other.id),
            ChatLine(author: "Anna", text: "General"),
            ChatLine(author: "Anna", text: "Previously shared", taskID: personal.id),
        ]
        XCTAssertEqual(board.discussion(for: shared).map(\.id), [.chat(question.id)])
        XCTAssertTrue(board.discussion(for: personal).isEmpty)
        XCTAssertNil(board.thread(of: secret))
        XCTAssertEqual(board.messages(in: ChatThread()).map(\.text), ["General"])
    }

    func testTaskDiscussionInterleavesMessagesAndKeepsCommentsAfterDeletingAnExchange() {
        let time = Date(timeIntervalSinceReferenceDate: 1_000)
        let first = TaskComment(author: "Anna", text: "We need shoes", created: time)
        let last = TaskComment(author: "Mikko", text: "Ordered", created: time.addingTimeInterval(2))
        let task = NestTask(title: "Shoes", owner: "Anna", comments: [last, first])
        let question = ChatLine(id: first.id, author: "Anna", text: "Which pair?", created: time, taskID: task.id)
        let reply = ChatLine(author: "Huushold", text: "These", assistant: true, created: time, taskID: task.id, replyTo: question.id)
        var board = Board()
        board.tasks = [task]
        board.messages = [question, reply]
        let items = board.discussion(for: task)
        XCTAssertEqual(items.map(\.id), [.comment(first.id), .chat(question.id), .chat(reply.id), .comment(last.id)])
        XCTAssertEqual(items.map(\.created), [time, time, time, last.created])

        board.remove(board.exchange(of: reply))
        XCTAssertEqual(board.discussion(for: board.tasks[0]).map(\.id), [.comment(first.id), .comment(last.id)])
        XCTAssertEqual(board.tasks[0].thread, [first, last])
    }
}
