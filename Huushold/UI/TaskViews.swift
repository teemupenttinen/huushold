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
    @State private var addingLink = false
    @State private var address = ""
    @FocusState private var commenting: Bool
    @State private var describing = false
    var body: some View {
        if let task = store.board.tasks[id: id] {
            ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: .sectionGap) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(task.title).font(.page).tracking(-0.9).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            NestAvatar(name: task.owner, size: 22)
                            Text(task.owner).foregroundStyle(Color.ink)
                            if let due = task.due {
                                Text("·")
                                Text("\(TaskRow.day(due)) \(due.formatted(.dateTime.hour().minute()))")
                            }
                            if let rhythm = task.rhythm {
                                Text("·")
                                Text(rhythm)
                            }
                            if task.personal {
                                Text("·")
                                Text("Only you")
                            }
                        }.font(.nest(14, .regular)).foregroundStyle(Color.muted).lineLimit(1)
                        if !task.personal && task.completedBy != nil { TaskCredit(task: task) }
                        TaskDescription(task: task) { describing = $0 }
                    }
                    VStack(spacing: 0) {
                        NestHeading("Steps") { EmptyView() }
                        ForEach(task.steps) { item in
                            HStack(spacing: 14) {
                                TickButton(item.done, label: item.done ? "Uncheck \(item.title)" : "Check \(item.title)") {
                                    store.board.tasks[id: id]?.steps[id: item.id]?.tick(!item.done, by: store.me)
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
                        }
                        HStack(spacing: 14) {
                            Image(systemName: "plus").font(.system(size: 17)).foregroundStyle(Color.muted).frame(width: 22)
                            TextField("Add a step", text: $step).font(.nest(17, .regular)).onSubmit { addStep() }
                            if !step.trimmed.isEmpty {
                                Button("Add step", systemImage: "arrow.up.circle.fill") { addStep() }
                                    .labelStyle(.iconOnly).font(.system(size: 24)).foregroundStyle(Color.violet)
                            }
                        }.frame(minHeight: 52)
                    }
                    if let links = task.links, !links.isEmpty { saved(links) }
                    comments(task)
                    VStack(alignment: .leading, spacing: 0) {
                        if let listID = task.listID, let list = store.board.lists[id: listID],
                            !list.personal || task.personal
                        {
                            NavigationLink(value: Route.list(listID)) {
                                LibraryRow(title: list.title, subtitle: "", icon: list.kindIcon)
                            }.buttonStyle(.plain)
                        }
                    }
                    ChatView(context: ChatContext(task: id), style: .inline)
                }.page()
            }
            .scrollDismissesKeyboard(.interactively)
            // A tap beside a field ends typing, also with a hardware keyboard, which can't be pulled down.
            .contentShape(Rectangle())
            .onTapGesture {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            .onChange(of: task.thread.count) { _, _ in
                withAnimation { scroller.scrollTo("comment.field", anchor: .bottom) }
            }
            .onChange(of: commenting) { _, now in
                if now { withAnimation { scroller.scrollTo("comment.field", anchor: .bottom) } }
            }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { doneButton(task) }
                // Last, so the menu stays at the edge like on the other pages.
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Task options", systemImage: "ellipsis") {
                        Button("Edit", systemImage: "pencil") { edit = true }
                        Button("Add to Calendar", systemImage: "calendar.badge.plus") { calendar = true }
                        Button("Add a link", systemImage: "link") {
                            address = ""
                            addingLink = true
                        }
                        Button("History", systemImage: "clock.arrow.circlepath") { showHistory = true }
                    }.tint(Color.ink)
                }
            }
            .sheet(isPresented: $edit) { TaskEditor(task: task) }
            .alert("Add a link", isPresented: $addingLink) {
                TextField("Web address", text: $address).keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Cancel", role: .cancel) {}
                Button("Add") { addLink() }
            }
            .sheet(isPresented: $showHistory) {
                NavigationStack {
                    HistoryView(matching: ["task-\(task.id)"], title: "\(task.title)")
                        .toolbar { Button("Done") { showHistory = false } }
                }
            }
            .sheet(isPresented: $calendar) { AddEvent(task: task) }
            .onChange(of: store.board.tasks[id: id] == nil) { if store.board.tasks[id: id] == nil { dismiss() } }
        } else {
            ContentUnavailableView("Task removed", systemImage: "checkmark.circle")
        }
    }

    /// A bare checkmark until the task is done, then a filled one that reopens it.
    private func doneButton(_ task: NestTask) -> some View {
        let done = task.completed != nil
        let label: LocalizedStringKey = done ? "Reopen task" : "Mark as done"
        return Button(label, systemImage: done ? "checkmark.circle.fill" : "checkmark") {
            if done {
                store.reopen(id)
            } else {
                store.complete(task)
            }
        }
        .labelStyle(.iconOnly).tint(Color.violet)
        // A description is saved when typing ends, and a repeating task copies it to its next round.
        .disabled(describing)
    }

    private func saved(_ links: [WebLink]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NestHeading("Links") { EmptyView() }
            ForEach(links) { link in
                WebCard(link: link) {
                    Menu {
                        LinkMenuItems(link: link)
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            withAnimation { store.board.removeLink(link.id, task: id) }
                        }
                    } label: { CardIcon("ellipsis") }.accessibilityLabel("Options for \(link.title)")
                        .accessibilityIdentifier("task.link.options")
                }
            }
        }
    }

    private func addLink() {
        guard let link = WebLink.typed(address) else {
            store.message = String(localized: "That isn’t a web address.")
            return
        }
        store.board.save(link, task: id)
        Task {
            // The page's own name, once it answers, unless the link changed meanwhile.
            guard let title = await LinkPreview.title(of: link), let named = WebLink(link.id, title: title),
                store.board.tasks[id: id]?.links?[id: link.id] == link
            else { return }
            store.board.save(named, task: id)
        }
    }

    private func comments(_ task: NestTask) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CommentThread(
                comments: task.thread, prompt: task.personal ? "Add a note to yourself" : "Add a comment", focus: $commenting,
                post: { new in store.board.tasks[id: id]?.comments = (store.board.tasks[id: id]?.comments ?? []) + [new] },
                delete: { store.board.tasks[id: id]?.comments?[id: $0] = nil })
        }
    }

    private func addStep() {
        guard !step.trimmed.isEmpty else { return }
        store.board.tasks[id: id]?.steps.append(WorkStep(title: step.trimmed, owner: store.me))
        step = ""
    }
}

/// Comments and a field for the next one, on a task or a calendar event.
struct CommentThread: View {
    @Environment(NestStore.self) private var store
    let comments: [TaskComment]
    let prompt: LocalizedStringKey
    var focus: FocusState<Bool>.Binding
    let post: (TaskComment) -> Void
    let delete: (UUID) -> Void
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NestHeading("Comments") { EmptyView() }
            ForEach(comments) { item in
                CommentRow(comment: item, mine: item.author == store.me) { delete(item.id) }
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField(prompt, text: $draft, axis: .vertical)
                    .lineLimit(1...5).font(.nest(16, .regular))
                    .focused(focus)
                    .padding(.vertical, 11)
                    .accessibilityIdentifier("task.comment")
                DictationButton(text: $draft)
                if !draft.trimmed.isEmpty {
                    Button("Post comment", systemImage: "arrow.up.circle.fill") {
                        post(TaskComment(author: store.me, text: draft.trimmed))
                        draft = ""
                    }
                    .labelStyle(.iconOnly).font(.system(size: 28)).foregroundStyle(Color.violet)
                    .padding(.bottom, 6)
                }
            }
            .padding(.leading, 18).padding(.trailing, 6)
            .background(Color.field, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.top, 12)
            .id("comment.field")
        }
    }
}

/// The task's description, written right on its page. Saved when typing ends, so it's one change in the history.
private struct TaskDescription: View {
    @Environment(NestStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let task: NestTask
    let onTyping: (Bool) -> Void
    @State private var text: String
    /// What it said when typing began. Unchanged text isn't saved over what a partner wrote meanwhile.
    @State private var before: String
    @FocusState private var focused: Bool

    init(task: NestTask, onTyping: @escaping (Bool) -> Void) {
        self.task = task
        self.onTyping = onTyping
        _text = State(initialValue: task.notes)
        _before = State(initialValue: task.notes)
    }

    var body: some View {
        TextField("Add a description", text: $text, axis: .vertical)
            .focused($focused).font(.nest(15, .regular)).foregroundStyle(focused ? Color.ink : .muted)
            .frame(minHeight: 36, alignment: .topLeading).padding(.top, 2)
            .accessibilityLabel("Description").accessibilityIdentifier("task.description")
            .onChange(of: focused) {
                onTyping(focused)
                if !focused { save() }
            }
            .onChange(of: task.notes) { if !focused { (text, before) = (task.notes, task.notes) } }
            .onChange(of: phase) { if phase != .active { save() } }
            .onDisappear { save() }
    }

    private func save() {
        let new = text.trimmed
        guard text != before, new != before.trimmed else { return }
        store.board.tasks[id: task.id]?.notes = new
        before = new
        if !focused { text = new }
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
                TextField("Description", text: $task.notes, axis: .vertical).lineLimit(3...8)
                if !task.personal {
                    Picker("Owner", selection: $task.owner) {
                        Text(store.me).tag(store.me)
                        Text(store.partner).tag(store.partner)
                    }
                }
                Picker("Note", selection: $task.listID) {
                    Text("None").tag(UUID?.none)
                    ForEach(store.board.lists.filter { (!$0.personal || task.personal) && ($0.archived == nil || $0.id == task.listID) }) {
                        Text($0.title).tag(Optional($0.id))
                    }
                }
                Toggle("Set a due date", isOn: Binding(get: { task.due != nil }, set: { task.due = $0 ? Self.nextHour() : nil }))
                if let due = task.due {
                    DatePicker("Due", selection: Binding(get: { due }, set: { task.due = $0 }))
                }
                // A finished one has already made the next.
                if task.completed == nil { RepeatPicker(task: $task) }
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
    /// A new due date starts at the next full hour, still ahead so it can alert. Late in the evening it stays today.
    static func nextHour(after now: Date = .now) -> Date {
        let calendar = Calendar.current
        let next = calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? now
        return calendar.isDate(next, inSameDayAs: now) ? next : now
    }

    private func save() {
        // Deleted elsewhere while editing: don't bring it back.
        guard var current = store.board.tasks[id: task.id] else { return }
        func apply<T: Equatable>(_ path: WritableKeyPath<NestTask, T>) {
            if task[keyPath: path] != original[keyPath: path] { current[keyPath: path] = task[keyPath: path] }
        }
        apply(\.title)
        apply(\.notes)
        apply(\.owner)
        apply(\.listID)
        apply(\.due)
        apply(\.repeats)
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
