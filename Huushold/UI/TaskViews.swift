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
    @State private var addingStep = false
    @FocusState private var stepFocused: Bool
    @State private var describing = false

    var body: some View {
        if let task = store.board.tasks[id: id] {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        header(task)
                        TaskHelp(task: task)
                        TaskLetterButton(task: task)
                        details(task)
                        if let links = task.links, !links.isEmpty { saved(links) }
                        if let listID = task.listID, let list = store.board.lists[id: listID] {
                            NavigationLink(value: Route.list(listID)) {
                                LibraryRow(title: list.title, subtitle: "", icon: list.kindIcon)
                            }.buttonStyle(.plain)
                        }
                        ChatView(context: ChatContext(task: id), style: .inline) { typing in
                            if typing { scroller.scrollTo("discussion.field", anchor: .bottom) }
                        }
                    }.page()
                }
                .scrollDismissesKeyboard(.interactively)
                .contentShape(Rectangle())
                .onTapGesture {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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

    private func header(_ task: NestTask) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(task.title).font(.page).tracking(-0.9).fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { owner(task); metadata(task) }
                VStack(alignment: .leading, spacing: 6) { owner(task); metadata(task) }
            }
            .font(.nest(14, .regular)).foregroundStyle(Color.muted)
            if task.completed != nil { TaskCredit(task: task) }
        }
    }

    private func owner(_ task: NestTask) -> some View {
        HStack(spacing: 7) {
            NestAvatar(name: task.owner, size: 24).accessibilityHidden(true)
            Text("Assigned to")
            Text(task.owner).font(.nest(14, .medium)).foregroundStyle(Color.ink)
        }.accessibilityElement(children: .combine)
    }

    private func metadata(_ task: NestTask) -> some View {
        HStack(spacing: 8) {
            if let due = task.due {
                Label("\(TaskRow.day(due)) \(due.formatted(.dateTime.hour().minute()))", systemImage: "calendar")
            }
            if let rhythm = task.rhythm { Label(rhythm, systemImage: "repeat") }
        }
    }

    private func details(_ task: NestTask) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.hairline.frame(height: 1)
            TaskDescription(task: task) { describing = $0 }
            Color.hairline.frame(height: 1)
            if !task.steps.isEmpty {
                NestHeading("Steps") {
                    Text("\(task.steps.filter(\.done).count) of \(task.steps.count) done")
                }.padding(.top, 10)
                ForEach(task.steps) { item in
                    HStack(spacing: 14) {
                        TickButton(item.done, label: item.done ? "Uncheck \(item.title)" : "Check \(item.title)") {
                            store.board.tasks[id: id]?.steps[id: item.id]?.tick(!item.done, by: store.me)
                        }
                        RowText(title: item.title, done: item.done)
                        Menu {
                            Button(store.me) { store.board.tasks[id: id]?.steps[id: item.id]?.owner = store.me }
                            Button(store.partner) {
                                store.board.tasks[id: id]?.steps[id: item.id]?.owner = store.partner
                            }
                            Button("Delete step", role: .destructive) { store.board.tasks[id: id]?.steps[id: item.id] = nil }
                        } label: { NestAvatar(name: item.owner) }
                    }
                }
            }
            if addingStep {
                HStack(spacing: 12) {
                    Image(systemName: "plus").foregroundStyle(Color.muted).frame(width: 22)
                    TextField("Add a step", text: $step)
                        .font(.nest(16, .regular)).focused($stepFocused).onSubmit { addStep() }
                        .onAppear { stepFocused = true }
                        .onChange(of: stepFocused) { if !stepFocused && step.trimmed.isEmpty { addingStep = false } }
                    if !step.trimmed.isEmpty {
                        Button("Add step", systemImage: "arrow.up.circle.fill") { addStep() }
                            .labelStyle(.iconOnly).font(.system(size: 24)).foregroundStyle(Color.violet)
                    }
                }.frame(minHeight: 50)
            } else {
                TaskAddRow(title: "Add a step", icon: "checklist") { addingStep = true }
            }
        }
    }

    private func doneButton(_ task: NestTask) -> some View {
        let done = task.completed != nil
        return Button {
            if done { store.reopen(id) } else { store.complete(task) }
        } label: {
            Text(done ? "Reopen" : "Mark as done")
                .font(.nest(14, .medium)).lineLimit(1).minimumScaleFactor(0.85)
                .foregroundStyle(describing ? Color.faint : Color.violet)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(done ? "Reopen task" : "Mark as done")
        .tint(Color.violet)
        // Repeating tasks copy the description, which saves when focus leaves the field.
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

    private func addStep() {
        guard !step.trimmed.isEmpty else { return }
        store.board.tasks[id: id]?.steps.append(WorkStep(title: step.trimmed, owner: store.me))
        step = ""
    }
}

private struct TaskAddRow: View {
    let title: LocalizedStringKey
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Color.muted).frame(width: 22)
                Text(title).font(.nest(16, .regular)).foregroundStyle(Color.ink)
                Spacer()
                Image(systemName: "plus").foregroundStyle(Color.violet)
            }.frame(minHeight: 50).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(title)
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
    @State private var adding = false

    init(task: NestTask, onTyping: @escaping (Bool) -> Void) {
        self.task = task
        self.onTyping = onTyping
        _text = State(initialValue: task.notes)
        _before = State(initialValue: task.notes)
    }

    var body: some View {
        Group {
            if adding || focused || !task.notes.isEmpty {
                TextField("Add a description", text: $text, axis: .vertical)
                    .focused($focused).font(.nest(16, .regular)).foregroundStyle(Color.ink)
                    .padding(.vertical, 12).frame(minHeight: 50, alignment: .leading)
                    .accessibilityLabel("Description").accessibilityIdentifier("task.description")
                    .onAppear { if adding { focused = true } }
            } else {
                TaskAddRow(title: "Add a description", icon: "text.alignleft") { adding = true }
            }
        }
        .onChange(of: focused) {
            onTyping(focused)
            if !focused { save(); adding = false }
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

struct CommentRow: View {
    let comment: TaskComment
    let mine: Bool
    let delete: () -> Void

    var body: some View {
        MessageText(author: comment.author, created: comment.created, text: comment.text, question: false)
            .contextMenu {
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = comment.text }
                if mine { Button("Delete comment", systemImage: "trash", role: .destructive, action: delete) }
            }
    }
}

struct MessageText: View {
    @Environment(NestStore.self) private var store
    let author: String
    let created: Date
    let text: String
    let question: Bool

    private var message: AttributedString {
        var prefix = AttributedString(question ? "@Huushold " : "")
        prefix.foregroundColor = Color.violet
        prefix.append(AttributedString(text))
        return prefix
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NestAvatar(name: author, size: 26).padding(.top, 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(author == store.me ? String(localized: "You") : author).font(.nest(14, .medium)).foregroundStyle(Color.ink)
                    Text(created, format: .relative(presentation: .named))
                        .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
                Text(message).font(.nest(15, .regular)).foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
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
                Picker("Owner", selection: $task.owner) {
                    Text(store.me).tag(store.me)
                    Text(store.partner).tag(store.partner)
                }
                if !store.board.duties.isEmpty {
                    // One deleted meanwhile shows as none.
                    Picker("Responsibility", selection: Binding(get: { store.board.duty(of: task)?.id }, set: { task.duty = $0 })) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.board.duties) { Text($0.title).tag(Optional($0.id)) }
                    }.accessibilityIdentifier("task.duty")
                }
                Picker("Note", selection: $task.listID) {
                    Text("None").tag(UUID?.none)
                    ForEach(store.board.lists.filter { $0.archived == nil || $0.id == task.listID }) {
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
        // Given to somebody by hand, nobody is helping with it any more.
        if task.owner != original.owner { current.helping = nil }
        apply(\.duty)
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
