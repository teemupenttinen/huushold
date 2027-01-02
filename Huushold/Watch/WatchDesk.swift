import Foundation

/// Deals with what was said on the watch: the connected AI does it as when the middle button is held, and
/// without one it waits on Home. Nothing said is lost, and nothing is done twice.
@MainActor
final class WatchDesk {
    private struct Entry: Codable {
        var said: WatchSaid
        var reply: WatchReply
        /// The reply in the chat, for Undo.
        var line: UUID? = nil
    }

    static let kept = 40

    private let store: NestStore
    private let file: URL?
    private var entries: [Entry]
    private var running: [UUID: Task<WatchReply, Never>] = [:]
    // Replaced in tests.
    var route: () -> OpenAIRoute? = { nil }
    /// Claude at home and OpenAI are each allowed by themselves.
    var agreed: (OpenAIRoute) -> Bool = { _ in false }
    var locked: () -> Bool = { false }
    lazy var readable: () -> Bool = { [store] in store.loadError == nil }
    var ask: (String, NestStore, OpenAIRoute) async -> AskRunner.Outcome = { text, store, route in
        await AskRunner.run(text, intake: .spoken, store: store, route: route) { _ in }
    }

    init(store: NestStore, file: URL?) {
        self.store = store
        self.file = file
        entries = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        // iOS ended the app in the middle of these. Part of it may be done, so they wait on Home and don't start again by themselves.
        for index in entries.indices where entries[index].reply.state == .working {
            keep(entries[index].said, seen: true)
            entries[index].reply.state = .failed
        }
        save()
    }

    /// Starts on it, or joins the work already under way.
    func hear(_ said: WatchSaid) async -> WatchReply {
        // Right after a restart, before the first unlock, the household can't be read. Nothing is noted, so the watch asks again.
        guard readable() else { return WatchReply(id: said.id, state: .locked) }
        if let task = running[said.id] { return await task.value }
        if let old = entries.first(where: { $0.said.id == said.id }) {
            guard said.again, old.reply.state == .failed else { return old.reply }
            // Gone from Home: someone has dealt with it on the iPhone since.
            guard store.inbox?.items().contains(where: { $0.id == said.id }) == true else {
                return note(WatchReply(id: said.id, state: .answer, text: String(localized: "This was already taken care of on your iPhone.")))
            }
            store.forgetShared(said.id)
        }
        entries.removeAll { $0.said.id == said.id }
        entries.append(Entry(said: said, reply: WatchReply(id: said.id, state: .working)))
        entries = Array(entries.suffix(Self.kept))
        save()
        let task = Task { await work(said) }
        running[said.id] = task
        let reply = await task.value
        running[said.id] = nil
        return reply
    }

    /// iOS is about to suspend the app. What isn't done by then waits on Home.
    func stop(_ id: UUID) { running[id]?.cancel() }

    func undo(_ id: UUID) -> WatchReply? {
        guard let entry = entries.first(where: { $0.said.id == id }) else { return nil }
        guard entry.reply.state == .done, let line = entry.line else { return entry.reply }
        store.undoActions(of: line)
        guard store.board.messages[id: line]?.actions?.undone == true else { return entry.reply }
        var reply = entry.reply
        reply.state = .undone
        return note(reply, line: line)
    }

    private func work(_ said: WatchSaid) async -> WatchReply {
        let id = said.id
        guard store.started else { return note(WatchReply(id: id, state: .setup)) }
        guard let route = route() else {
            keep(said)
            return note(WatchReply(id: id, state: locked() ? .locked : .review))
        }
        guard agreed(route) else {
            keep(said)
            return note(WatchReply(id: id, state: .consent))
        }
        guard case .answered(let line) = await ask(said.text, store, route), let answer = store.board.messages[id: line] else {
            keep(said)
            return note(WatchReply(id: id, state: .failed))
        }
        let text = answer.text.withoutReplyLinks.trimmed
        guard let log = answer.actions else { return note(WatchReply(id: id, state: .answer, text: text), line: line) }
        return note(WatchReply(id: id, state: .done, lines: log.lines, text: text), line: line)
    }

    @discardableResult private func note(_ reply: WatchReply, line: UUID? = nil) -> WatchReply {
        if let index = entries.firstIndex(where: { $0.said.id == reply.id }) {
            entries[index].reply = reply
            entries[index].line = line
            save()
        }
        return reply
    }

    /// It opens by itself the next time Huushold is opened, unless it was `seen`.
    private func keep(_ said: WatchSaid, seen: Bool = false) {
        store.keepSpoken(SharedItem(id: said.id, created: said.at, text: said.text, seen: seen, spoken: true))
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
