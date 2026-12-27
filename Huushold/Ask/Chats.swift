import SwiftUI

/// One conversation with Huushold: a general one, or one about a list or a task.
struct ChatThread: Hashable, Identifiable {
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

    static func new() -> ChatThread { ChatThread(topic: UUID()) }

    func isAvailable(in board: Board) -> Bool {
        if let list, board.lists[id: list]?.personal != false { return false }
        if let task, board.tasks[id: task]?.personal != false { return false }
        return true
    }
}

struct ChatSummary: Identifiable {
    let thread: ChatThread
    let title: String
    let icon: String
    let last: ChatLine?
    var id: ChatThread { thread }
    var hasDraft = false
}

/// Drafts live on this device for the current household session. A picker, scanner or
/// dictation callback keeps its original draft even when another chat is on screen.
@MainActor @Observable
final class ChatDraft {
    let thread: ChatThread
    let started = Date()
    var text = ""
    var images: [Data] = []
    var invited = false

    init(thread: ChatThread) { self.thread = thread }

    var isEmpty: Bool { text.trimmed.isEmpty && images.isEmpty }

    func clear() {
        text = ""
        images = []
        invited = false
    }

    func retry(_ question: String, photos: [Data] = [], discussion: Bool) {
        if text.trimmed.isEmpty {
            text = question
            invited = discussion
        }
        if images.isEmpty { images = photos }
    }
}

@MainActor
final class ChatDrafts {
    private var entries: [ChatThread: ChatDraft] = [:]
    private var discussions: [UUID: ChatDraft] = [:]

    /// An ordinary task comment must never become an AI question on the Ask tab.
    func discussion(for task: UUID) -> ChatDraft {
        if let existing = discussions[task] { return existing }
        let draft = ChatDraft(thread: ChatThread(task: task))
        discussions[task] = draft
        return draft
    }

    subscript(thread: ChatThread) -> ChatDraft {
        if let existing = entries[thread] { return existing }
        let draft = ChatDraft(thread: thread)
        entries[thread] = draft
        return draft
    }

    /// An unsent chat can be reopened in history without creating a shared message.
    func chats(in board: Board) -> [ChatSummary] {
        var chats = board.chats()
        let known = Set(chats.map(\.thread))
        for index in chats.indices {
            chats[index].hasDraft = entries[chats[index].thread]?.isEmpty == false
        }
        for draft in entries.values.sorted(by: { $0.started > $1.started }) {
            let thread = draft.thread
            guard !known.contains(thread), !draft.isEmpty, thread.isAvailable(in: board) else { continue }
            let icon = thread.list != nil ? "note.text" : thread.task != nil ? "checkmark.circle" : "bubble.left"
            chats.append(ChatSummary(thread: thread, title: board.title(of: thread), icon: icon, last: nil, hasDraft: true))
        }
        return chats
    }
}

/// Comments stay on the task. Questions and replies keep their own chat history.
enum TaskDiscussionItem: Identifiable {
    case comment(TaskComment)
    case chat(ChatLine)

    enum ID: Hashable {
        case comment(UUID)
        case chat(UUID)
    }

    var id: ID {
        switch self {
        case .comment(let comment): .comment(comment.id)
        case .chat(let line): .chat(line.id)
        }
    }

    var created: Date {
        switch self {
        case .comment(let comment): comment.created
        case .chat(let line): line.created
        }
    }
}

struct TaskDiscussionDraft {
    let asksHuushold: Bool
    let body: String

    init(_ text: String, invited: Bool) {
        let post = text.trimmed
        // Require a separate word, so email addresses and longer handles stay ordinary text.
        let question = post.replacingOccurrences(
            of: #"(?<!\S)(?:@Huushold|\(@Huushold\))[,:;.!?…]*(?=\s|$)\h*"#, with: "",
            options: [.regularExpression, .caseInsensitive])
        asksHuushold = invited || question != post
        body = question.trimmed
    }
}

extension Board {
    func discussion(for task: NestTask) -> [TaskDiscussionItem] {
        guard !task.personal else { return [] }
        let thread = ChatThread(task: task.id)
        let comments = task.thread.map(TaskDiscussionItem.comment)
        let lines = messages(in: thread).map(TaskDiscussionItem.chat)
        // Stable sorting preserves question/reply order even when their timestamps match.
        return (comments + lines).sorted { $0.created < $1.created }
    }

    /// Deleted attachments fall back to General. Legacy personal messages never enter a household chat.
    func thread(of line: ChatLine) -> ChatThread? {
        guard !line.personal else { return nil }
        if let id = line.listID, let list = lists[id: id] {
            return list.personal ? nil : ChatThread(list: id)
        }
        if let id = line.taskID, let task = tasks[id: id] {
            return task.personal ? nil : ChatThread(task: id)
        }
        return ChatThread(topic: line.topic)
    }

    func messages(in thread: ChatThread) -> [ChatLine] { messages.filter { self.thread(of: $0) == thread } }

    /// A chat goes by its note or task, by the name it was given, or by the first thing asked in it.
    func title(of thread: ChatThread) -> String {
        if let id = thread.list, let list = lists[id: id], !list.personal { return list.title }
        if let id = thread.task, let task = tasks[id: id], !task.personal { return task.title }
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
        let named = lines.compactMap { line -> (thread: ChatThread, name: String)? in
            guard let name = line.chatName, let thread = thread(of: line) else { return nil }
            return (thread, name)
        }
        messages.removeAll { ids.contains($0.id) }
        for chat in named { rename(chat.thread, to: chat.name) }
    }

    /// The question and the reply that belong with this message, itself included. Both people
    /// can ask at once, so a reply names its question; an older one follows it directly.
    func exchange(of line: ChatLine) -> [ChatLine] {
        guard let thread = thread(of: line) else { return [] }
        let all = messages(in: thread)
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
    func chats() -> [ChatSummary] {
        var latest = [ChatThread: ChatLine]()
        for line in messages {
            guard let thread = thread(of: line) else { continue }
            if let known = latest[thread], known.created > line.created { continue }
            latest[thread] = line
        }
        let general = ChatThread()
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
            Menu {
                Button("New chat", systemImage: "plus.bubble") { open(.new()) }
                Section("About a note") {
                    ForEach(store.board.openLists.filter { !$0.personal }) { list in
                        Button(list.title, systemImage: list.kindIcon) {
                            open(ChatThread(list: list.id))
                        }
                    }
                }
                Section("About a task") {
                    ForEach(store.board.tasks.filter { $0.completed == nil && !$0.personal }) { task in
                        Button(task.title, systemImage: "checkmark.circle") {
                            open(ChatThread(task: task.id))
                        }
                    }
                }
            } label: {
                Label("New chat", systemImage: "plus.bubble").font(.nest(16, .medium))
                    .foregroundStyle(Color.violet).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("ask.history.new")
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.chatDrafts.chats(in: store.board)) { chat in
                        Button {
                            open(chat.thread)
                        } label: {
                            row(chat)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("chat.\(chat.title)")
                        .contextMenu {
                            if chat.last != nil {
                                if chat.thread.canRename { Button("Rename chat", systemImage: "pencil") { rename(chat.thread) } }
                                Button(chat.thread.deleteLabel, systemImage: "trash", role: .destructive) { delete(chat.thread) }
                            }
                        }
                    }
                }
            }.scrollIndicators(.hidden)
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
        if chat.hasDraft { return String(localized: "Unsent draft") }
        guard let last = chat.last else { return String(localized: "Ask about anything at home") }
        let text = last.text.withoutReplyLinks.replacingOccurrences(of: "\n", with: " ")
        return last.author == store.me ? String(localized: "You: \(text)") : "\(last.author): \(text)"
    }

    private func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(.dateTime.hour().minute()) : TaskRow.day(date)
    }
}
