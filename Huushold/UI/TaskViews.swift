import EventKitUI
import SwiftUI

struct TaskDetailView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var id: UUID
    @State private var edit = false
    @State private var calendar = false
    @State private var showHistory = false
    @State private var step = ""
    @State private var comment = ""
    @FocusState private var commenting: Bool
    var body: some View {
        if let task = store.board.tasks[id: id] {
            ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(task.title).font(.display(36)).tracking(-0.9).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            NestAvatar(name: task.owner, size: 22)
                            Text(task.owner).foregroundStyle(Color.ink)
                            if let due = task.due {
                                Text("·")
                                Text(due, format: .dateTime.weekday().day().month().hour().minute())
                            }
                            Text("·")
                            Label(task.area, systemImage: task.personal ? "lock" : "tag").labelStyle(.titleOnly)
                        }.font(.nest(14, .regular)).foregroundStyle(Color.muted).lineLimit(1)
                        if !task.notes.isEmpty {
                            Text(task.notes).font(.nest(15, .regular)).foregroundStyle(Color.muted).padding(.top, 2)
                        }
                    }
                    VStack(spacing: 0) {
                        NestHeading("Steps") { Button("Edit") { edit = true } }
                        ForEach(task.steps) { item in
                            HStack(spacing: 14) {
                                TickButton(item.done, label: item.done ? "Uncheck \(item.title)" : "Check \(item.title)") {
                                    store.board.tasks[id: id]?.steps[id: item.id]?.done.toggle()
                                }
                                RowText(title: item.title, done: item.done)
                                Menu {
                                    Button(store.me) { store.board.tasks[id: id]?.steps[id: item.id]?.owner = store.me }
                                    if !task.personal {
                                        Button(store.partner) {
                                            store.board.tasks[id: id]?.steps[id: item.id]?.owner = store.partner
                                        }
                                    }
                                    Button("Delete step", role: .destructive) {
                                        store.board.tasks[id: id]?.steps[id: item.id] = nil
                                    }
                                } label: {
                                    NestAvatar(name: item.owner)
                                }
                            }
                            Hairline(inset: 36)
                        }
                        HStack(spacing: 14) {
                            Image(systemName: "plus").font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                            TextField("Add a step", text: $step).font(.nest(16, .regular)).onSubmit { addStep() }
                            if !step.trimmed.isEmpty {
                                Button("Add step", systemImage: "arrow.up.circle.fill") { addStep() }
                                    .labelStyle(.iconOnly).font(.system(size: 24)).foregroundStyle(Color.violet)
                            }
                        }.frame(minHeight: 52)
                    }
                    comments(task)
                    VStack(alignment: .leading, spacing: 4) {
                        if let listID = task.listID, let list = store.board.lists[id: listID],
                            !list.personal || task.personal
                        {
                            NavigationLink(value: Route.list(listID)) {
                                Label(list.title, systemImage: list.kindIcon).font(.nest(15, .regular))
                                    .foregroundStyle(Color.ink).frame(minHeight: 40)
                            }.buttonStyle(.plain)
                        }
                        AccentLink("Add to Calendar", icon: "calendar.badge.plus") { calendar = true }
                        AccentLink("Draft an email with Huushold", icon: "sparkles") {
                            store.ask(task: id, prompt: "Draft an email for this task")
                        }
                        AccentLink("Break it down with Huushold", icon: "list.bullet.indent") {
                            store.ask(task: id, prompt: "Break this task into smaller steps")
                        }
                    }
                }.page()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: task.thread.count) { _, _ in
                withAnimation { scroller.scrollTo("comment.field", anchor: .bottom) }
            }
            .onChange(of: commenting) { _, now in
                if now { withAnimation { scroller.scrollTo("comment.field", anchor: .bottom) } }
            }
            }
            .safeAreaInset(edge: .bottom) {
                // Typing a comment needs the room; the button returns when the keyboard goes.
                if !commenting {
                PrimaryButton(task.completed == nil ? "Mark as done" : "Reopen task", icon: "checkmark") {
                    if task.completed == nil {
                        store.complete(task)
                    } else {
                        store.reopen(id)
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 8).background(Color.snow)
                }
            }
            .toolbar {
                Menu("Task options", systemImage: "ellipsis") {
                    Button("Edit", systemImage: "pencil") { edit = true }
                    Button("History", systemImage: "clock.arrow.circlepath") { showHistory = true }
                }.tint(Color.ink)
            }
            .sheet(isPresented: $edit) { TaskEditor(task: task) }
            .sheet(isPresented: $showHistory) {
                NavigationStack {
                    HistoryView(matching: ["task-\(task.id)"], title: task.title)
                        .toolbar { Button("Done") { showHistory = false } }
                }
            }
            .sheet(isPresented: $calendar) { AddEvent(task: task) }
            .onChange(of: store.board.tasks[id: id] == nil) { if store.board.tasks[id: id] == nil { dismiss() } }
        } else {
            ContentUnavailableView("Task removed", systemImage: "checkmark.circle")
        }
    }

    private func comments(_ task: NestTask) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NestHeading("Comments") {
                if !task.thread.isEmpty { Text("\(task.thread.count)").foregroundStyle(Color.muted) }
            }
            ForEach(task.thread) { item in
                CommentRow(comment: item, mine: item.author == store.me) {
                    store.board.tasks[id: id]?.comments?[id: item.id] = nil
                }
                Hairline(inset: 36)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField(task.personal ? "Add a note to yourself" : "Add a comment", text: $comment, axis: .vertical)
                    .lineLimit(1...5).font(.nest(15, .regular))
                    .focused($commenting)
                    .padding(.vertical, 11)
                    .accessibilityIdentifier("task.comment")
                DictationButton(text: $comment)
                if !comment.trimmed.isEmpty {
                    Button("Post comment", systemImage: "arrow.up.circle.fill") { addComment() }
                        .labelStyle(.iconOnly).font(.system(size: 28)).foregroundStyle(Color.violet)
                        .padding(.bottom, 6)
                }
            }
            .padding(.leading, 18).padding(.trailing, 6)
            .background(Color.field, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.top, 12)
            .id("comment.field")
            if !task.personal {
                Text("Visible to you and \(store.partner)").font(.nest(12, .regular)).foregroundStyle(Color.muted)
                    .padding(.top, 8).padding(.leading, 18)
            }
        }
    }

    private func addComment() {
        guard !comment.trimmed.isEmpty else { return }
        let new = TaskComment(author: store.me, text: comment.trimmed)
        store.board.tasks[id: id]?.comments = (store.board.tasks[id: id]?.comments ?? []) + [new]
        comment = ""
    }

    private func addStep() {
        guard !step.trimmed.isEmpty else { return }
        store.board.tasks[id: id]?.steps.append(WorkStep(title: step.trimmed, owner: store.me))
        step = ""
    }
}

private struct CommentRow: View {
    let comment: TaskComment
    let mine: Bool
    let delete: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NestAvatar(name: comment.author, size: 24).padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author).font(.nest(14, .medium)).foregroundStyle(Color.ink)
                    Text(comment.created, format: .relative(presentation: .named))
                        .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
                Text(comment.text).font(.nest(15, .regular)).foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = comment.text }
            if mine { Button("Delete comment", systemImage: "trash", role: .destructive, action: delete) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct TaskEditor: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var task: NestTask
    @State private var confirm = false
    /// The task as it was when the sheet opened. Saving applies only the fields
    /// edited here, so a partner's changes that synced in meanwhile are kept.
    private let original: NestTask

    init(task: NestTask) {
        _task = State(initialValue: task)
        original = task
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $task.title)
                TextField("Notes", text: $task.notes, axis: .vertical).lineLimit(3...8)
                if !task.personal {
                    Picker("Owner", selection: $task.owner) {
                        Text(store.me).tag(store.me)
                        Text(store.partner).tag(store.partner)
                    }
                }
                Picker("Area", selection: $task.area) {
                    ForEach(Array(Set(store.board.areas.map(\.title) + [task.area])).sorted(), id: \.self) { Text($0) }
                }
                Picker("List", selection: $task.listID) {
                    Text("None").tag(UUID?.none)
                    ForEach(store.board.lists.filter { !$0.personal || task.personal }) {
                        Text($0.title).tag(Optional($0.id))
                    }
                }
                Toggle("Set a due date", isOn: Binding(get: { task.due != nil }, set: { task.due = $0 ? .now : nil }))
                if let due = task.due {
                    DatePicker("Due", selection: Binding(get: { due }, set: { task.due = $0 }))
                }
                if !task.steps.isEmpty {
                    Section("Steps") {
                        ForEach($task.steps) { $item in TextField("Step", text: $item.title) }
                            .onDelete { task.steps.remove(atOffsets: $0) }
                            .onMove { task.steps.move(fromOffsets: $0, toOffset: $1) }
                    }
                }
                Button("Delete task", role: .destructive) { confirm = true }
            }
            .navigationTitle("Edit task").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }.disabled(task.title.trimmed.isEmpty)
                }
            }
            .confirmationDialog("Delete this task?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.board.tasks[id: task.id] = nil
                    dismiss()
                }
            }
        }
    }
}

extension TaskEditor {
    private func save() {
        // Deleted elsewhere while editing: don't bring it back.
        guard var current = store.board.tasks[id: task.id] else { return }
        func apply<T: Equatable>(_ path: WritableKeyPath<NestTask, T>) {
            if task[keyPath: path] != original[keyPath: path] { current[keyPath: path] = task[keyPath: path] }
        }
        apply(\.title)
        apply(\.notes)
        apply(\.owner)
        apply(\.area)
        apply(\.listID)
        apply(\.due)
        if task.steps != original.steps {
            let latest = Dictionary(uniqueKeysWithValues: current.steps.map { ($0.id, $0) })
            let known = Set(original.steps.map(\.id))
            var steps = task.steps.compactMap { step -> WorkStep? in
                guard var now = latest[step.id] else { return nil }  // removed elsewhere
                now.title = step.title
                return now
            }
            steps += current.steps.filter { !known.contains($0.id) }  // added elsewhere
            current.steps = steps
        }
        store.board.tasks[id: task.id] = current
    }
}

struct CompletionView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    let original: NestTask
    @State private var suggestions: [MemorySuggestion] = []
    @State private var kept: [String] = []
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                SheetTop(title: "")
                Image(systemName: "checkmark").font(.system(size: 30, weight: .semibold)).foregroundStyle(Color.paper)
                    .frame(width: 72, height: 72).background(Color.check, in: Circle())
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.8).accessibilityHidden(true)
                VStack(spacing: 7) {
                    Text("All done!").font(.display(33))
                    Text(original.title).multilineTextAlignment(.center).foregroundStyle(Color.muted)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("How it got done").font(.nest(18, .medium))
                    ForEach(original.steps) { step in
                        HStack {
                            NestAvatar(name: step.owner)
                            VStack(alignment: .leading) {
                                Text(step.owner).font(.nest(15, .bold))
                                Text(step.title).font(.nest(14))
                            }
                        }
                    }
                    if original.steps.isEmpty {
                        Label("Completed by \(original.owner)", systemImage: "checkmark.circle")
                    }
                }.panel()
                if !original.personal
                    && (original.owner == store.partner || original.steps.contains { $0.owner == store.partner })
                {
                    let thanked = store.board.tasks[id: original.id]?.thankedBy != nil
                    Button {
                        store.board.tasks[id: original.id]?.thankedBy = store.me
                    } label: {
                        Label(
                            thanked ? "Thanks sent to \(store.partner)" : "Thank \(store.partner)",
                            systemImage: thanked ? "heart.fill" : "heart"
                        )
                        .font(.nest(16, .bold)).panel(.butter)
                    }.buttonStyle(.plain).disabled(thanked)
                }
                if !suggestions.isEmpty || !kept.isEmpty { remember }
                PrimaryButton("Back to Today") {
                    store.path = []
                    store.tab = .today
                    dismiss()
                }
                Button("Undo completion") {
                    store.reopen(original.id)
                    dismiss()
                }.font(.nest(14, .semibold))
            }.page()
        }
        .background(Color.snow).onAppear { withAnimation(.spring(duration: 0.5)) { appeared = true } }
        .task { await suggest() }
        .sensoryFeedback(.success, trigger: appeared)
    }
}

extension CompletionView {
    /// Facts from the finished task worth keeping. Nothing is saved without a tap.
    private var remember: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Remember for next time?", systemImage: "brain.head.profile")
                .font(.nest(15, .semibold)).foregroundStyle(Color.violet)
            ForEach(kept, id: \.self) { text in
                Label(text, systemImage: "checkmark.circle.fill").font(.nest(15))
            }
            ForEach(suggestions) { suggestion in
                VStack(alignment: .leading, spacing: 8) {
                    Text(suggestion.text).font(.nest(16, .semibold))
                    Text(suggestion.topic).font(.nest(13)).foregroundStyle(Color.muted)
                    HStack {
                        LittleButton("Remember", dark: true) { keep(suggestion) }
                        LittleButton("No thanks") { suggestions.removeAll { $0 == suggestion } }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).panel(.butter)
        .accessibilityElement(children: .contain).accessibilityIdentifier("completion.memories")
    }

    private func keep(_ suggestion: MemorySuggestion) {
        var memory = Memory(
            text: suggestion.text, source: "\(original.title) · \(store.me)", personal: original.personal,
            added: .now)
        let topics = store.board.memories.compactMap(\.topic)
        memory.topic = topics.first { $0.lowercased() == suggestion.topic.lowercased() } ?? suggestion.topic
        store.board.memories.append(memory)
        suggestions.removeAll { $0 == suggestion }
        kept.append(suggestion.text)
    }

    /// Asks only when OpenAI is set up and the person agreed to send household data.
    private func suggest() async {
        guard agreed, let route = OpenAIRoute.current(key: apiKey, account: account, source: source) else { return }
        let visible = store.board.memories.filter { !$0.personal || original.personal }
        let task = store.board.tasks[id: original.id] ?? original
        if let found = try? await ChatGPTClient.memorySuggestions(for: task, memories: visible, route: route) {
            withAnimation { suggestions = found }
        }
    }
}

private struct AddEvent: UIViewControllerRepresentable {
    let task: NestTask
    @Environment(\.dismiss) private var dismiss

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        var close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }
        func eventEditViewController(
            _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
        ) { close() }
    }

    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let vc = EKEventEditViewController()
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = task.title
        event.startDate = task.due ?? Date.now.addingTimeInterval(3600)
        event.endDate = event.startDate.addingTimeInterval(1800)
        event.notes = task.notes
        vc.eventStore = store
        vc.event = event
        vc.editViewDelegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ uiViewController: EKEventEditViewController, context: Context) {}
}
