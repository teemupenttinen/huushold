import SwiftUI

/// One conversation with Huushold: a general one, or one about a list or a task.
/// Household chats sync to both people; personal ones stay with their owner.
struct ChatThread: Hashable, Identifiable {
    var personal: Bool
    var list: UUID? = nil
    var task: UUID? = nil
    /// Tells the general chats apart. The first one has none, as in older messages.
    var topic: UUID? = nil
    var id: Self { self }
    /// The general chat that's always there.
    var isFirst: Bool { list == nil && task == nil && topic == nil }
    /// A chat about a note or task goes by that one's name.
    var canRename: Bool { list == nil && task == nil }
    /// The first chat stays, empty.
    var deleteLabel: String { isFirst ? String(localized: "Clear chat") : String(localized: "Delete chat") }

    /// It's listed once it has a message.
    static func new(personal: Bool) -> ChatThread { ChatThread(personal: personal, topic: UUID()) }
}

struct ChatSummary: Identifiable {
    let thread: ChatThread
    let title: String
    let icon: String
    let last: ChatLine?
    var id: ChatThread { thread }
}

extension Board {
    /// The chat a message belongs to. When its list or task is gone, or has become
    /// private while the message is shared, it falls back to the general chat.
    func thread(of line: ChatLine) -> ChatThread {
        if let id = line.listID, let list = lists[id: id], line.personal || !list.personal {
            return ChatThread(personal: line.personal, list: id)
        }
        if let id = line.taskID, let task = tasks[id: id], line.personal || !task.personal {
            return ChatThread(personal: line.personal, task: id)
        }
        return ChatThread(personal: line.personal, topic: line.topic)
    }

    func messages(in thread: ChatThread) -> [ChatLine] { messages.filter { self.thread(of: $0) == thread } }

    /// A chat goes by its note or task, by the name it was given, or by the first thing asked in it.
    func title(of thread: ChatThread) -> String {
        if let title = thread.list.flatMap({ lists[id: $0]?.title }) ?? thread.task.flatMap({ tasks[id: $0]?.title }) { return title }
        let lines = messages(in: thread)
        if let name = lines.lazy.compactMap(\.chatName).first { return name }
        if thread.isFirst { return String(localized: "General") }
        let first = (lines.first { !$0.assistant } ?? lines.first)?.text.withoutReplyLinks.trimmed.components(separatedBy: .newlines)[0] ?? ""
        guard first.count > 60 else { return first.isEmpty ? String(localized: "New chat") : first }
        return first.prefix(60).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// An empty name brings back the chat's own.
    mutating func rename(_ thread: ChatThread, to name: String) {
        guard thread.canRename else { return }
        let lines = messages(in: thread), name = String(name.trimmed.prefix(60))
        for line in lines where line.chatName != nil { messages[id: line.id]?.chatName = nil }
        if !name.isEmpty, let first = lines.first { messages[id: first.id]?.chatName = name }
    }

    /// Delete messages. A chat that still has others keeps its name.
    mutating func remove(_ lines: [ChatLine]) {
        let ids = Set(lines.map(\.id))
        let named = lines.filter { $0.chatName != nil }.map { (thread: thread(of: $0), name: $0.chatName ?? "") }
        messages.removeAll { ids.contains($0.id) }
        for chat in named { rename(chat.thread, to: chat.name) }
    }

    /// The question and the reply that belong with this message, itself included. Both people
    /// can ask at once, so a reply names its question; an older one follows it directly.
    func exchange(of line: ChatLine) -> [ChatLine] {
        let all = messages(in: thread(of: line))
        guard let index = all.firstIndex(where: { $0.id == line.id }) else { return [] }
        func question(at place: Int) -> UUID? {
            guard all[place].assistant else { return nil }
            if let id = all[place].replyTo { return id }
            return place > 0 && !all[place - 1].assistant ? all[place - 1].id : nil
        }
        let asked = line.assistant ? question(at: index) : line.id
        return all.indices.filter { all[$0].id == line.id || (asked != nil && (all[$0].id == asked || question(at: $0) == asked)) }
            .map { all[$0] }
    }

    /// Put deleted messages back where they were.
    mutating func putBack(_ lines: [ChatLine]) {
        messages += lines.filter { messages[id: $0.id] == nil }
        messages.sort { $0.created < $1.created }
    }

    /// The first general chat on top, even while empty, then the others by their latest message.
    func chats(personal: Bool) -> [ChatSummary] {
        var latest = [ChatThread: ChatLine]()
        for line in messages where line.personal == personal {
            let thread = thread(of: line)
            if let known = latest[thread], known.created > line.created { continue }
            latest[thread] = line
        }
        let general = ChatThread(personal: personal)
        let others = latest.filter { !$0.key.isFirst }.sorted { $0.value.created > $1.value.created }
        return [ChatSummary(thread: general, title: title(of: general), icon: "bubble.left", last: latest[general])]
            + others.map { thread, line in
                let list = thread.list.flatMap { lists[id: $0] }
                return ChatSummary(
                    thread: thread, title: title(of: thread),
                    icon: list?.kindIcon ?? (thread.task == nil ? "bubble.left" : "checkmark.circle"), last: line)
            }
    }
}

/// Every conversation: those shared with the partner, then the private ones.
struct ChatsList: View {
    @Environment(NestStore.self) private var store
    let open: (ChatThread) -> Void
    let rename: (ChatThread) -> Void
    let delete: (ChatThread) -> Void
    /// Back to the open chat, on the Ask page. In a sheet, Close is there instead.
    var back: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let back {
                PageHeader(String(localized: "Chats")) {
                    Button(action: back) {
                        Image(systemName: "xmark").font(.system(size: 19, weight: .regular)).frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Back to chat").accessibilityIdentifier("ask.back")
                }
            } else {
                SheetTop(title: "Chats")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: .sectionGap) {
                    section("Shared with \(store.partner)", personal: false)
                    section("Only you", personal: true)
                }
            }.scrollIndicators(.hidden)
        }
    }

    private func section(_ title: LocalizedStringKey, personal: Bool) -> some View {
        VStack(spacing: 0) {
            NestHeading(title) {
                Menu {
                    Button("New chat", systemImage: "plus.bubble") { open(.new(personal: personal)) }
                    Section("About a note") {
                        ForEach(store.board.openLists.filter { personal || !$0.personal }) { list in
                            Button(list.title, systemImage: list.kindIcon) {
                                open(ChatThread(personal: personal, list: list.id))
                            }
                        }
                    }
                    Section("About a task") {
                        ForEach(store.board.tasks.filter { $0.completed == nil && (personal || !$0.personal) }) { task in
                            Button(task.title, systemImage: "checkmark.circle") {
                                open(ChatThread(personal: personal, task: task.id))
                            }
                        }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 16))
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .accessibilityLabel(personal ? "New private chat" : "New shared chat")
            }
            ForEach(store.board.chats(personal: personal)) { chat in
                Button {
                    open(chat.thread)
                } label: {
                    row(chat)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat.\(personal ? "private" : "shared").\(chat.title)")
                .contextMenu {
                    if chat.last != nil {
                        if chat.thread.canRename { Button("Rename chat", systemImage: "pencil") { rename(chat.thread) } }
                        Button(chat.thread.deleteLabel, systemImage: "trash", role: .destructive) { delete(chat.thread) }
                    }
                }
            }
        }
    }

    private func row(_ chat: ChatSummary) -> some View {
        HStack(spacing: 14) {
            Image(systemName: chat.icon).font(.system(size: 17)).foregroundStyle(Color.muted).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(chat.title).font(.nest(17, .regular)).foregroundStyle(Color.ink)
                    Spacer(minLength: 8)
                    if let last = chat.last {
                        Text(when(last.created)).font(.nest(13, .regular)).foregroundStyle(Color.faint)
                    }
                }
                Text(preview(chat)).font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }.lineLimit(1)
        }
        .frame(minHeight: 60).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func preview(_ chat: ChatSummary) -> String {
        guard let last = chat.last else { return String(localized: "Ask about anything at home") }
        let text = last.text.withoutReplyLinks.replacingOccurrences(of: "\n", with: " ")
        return last.author == store.me ? String(localized: "You: \(text)") : "\(last.author): \(text)"
    }

    private func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(.dateTime.hour().minute()) : TaskRow.day(date)
    }
}
