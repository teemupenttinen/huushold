import SwiftUI

struct TodayView: View {
    @Environment(NestStore.self) private var store
    private var pinned: [NestList] { Array(store.board.lists.filter(\.pinned).prefix(3)) }
    private var open: [NestTask] { store.board.tasks.filter { $0.completed == nil } }
    private var complete: [NestTask] { store.board.tasks.filter { $0.completed != nil }.reversed() }
    private var routines: [Routine] { store.board.routines.filter(\.due) }
    /// The same count the briefing shows, from dates, routines and offers alone.
    private var briefingHint: String {
        let due = BriefingMaker.local(store).should.count
        return due == 0 ? "Nothing urgent. See what could be done" : "\(due) thing\(due == 1 ? "" : "s") for today, and what could be done next"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageHeader("Today", subtitle: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                TodayCalendarSection()
                VStack(spacing: 0) {
                    NestHeading("To do") {
                        Button {
                            store.showBriefing = true
                        } label: {
                            Label("Plan my day", systemImage: "sparkles")
                        }
                        .accessibilityIdentifier("briefing").accessibilityLabel("Plan my day. \(briefingHint)")
                    }
                    ForEach(open) { task in taskRow(task) }
                    ForEach(routines) { routine in
                        HStack(spacing: 14) {
                            TickButton(false, label: "Complete \(routine.title)") { store.finishRoutine(routine) }
                            Button {
                                store.tab = .home
                            } label: {
                                RowText(
                                    title: routine.title, detail: "\(routine.room) · \(routine.minutes) min",
                                    owner: routine.owner)
                            }.buttonStyle(.plain)
                        }
                        Hairline(inset: 36)
                    }
                    ForEach(complete.prefix(3)) { task in taskRow(task) }
                    NewTaskRow(
                        title: open.isEmpty && routines.isEmpty && complete.isEmpty ? "Add your first task" : "Add a task",
                        quickCapture: true)
                    if complete.count > 3 {
                        NavigationLink {
                            List(complete) { task in taskRow(task).listRowBackground(Color.snow) }
                                .listStyle(.plain).scrollContentBackground(.hidden).background(Color.snow)
                                .navigationTitle("Completed")
                        } label: {
                            Label("Completed  \(complete.count)", systemImage: "chevron.right")
                                .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }
                if !pinned.isEmpty {
                    VStack(spacing: 0) {
                        NestHeading("Pinned lists") { Button("All lists") { store.tab = .lists } }
                        ForEach(pinned) { list in
                            NavigationLink(value: Route.list(list.id)) {
                                LibraryRow(
                                    title: list.title, subtitle: list.listSubtitle,
                                    icon: list.personal ? "lock" : list.kindIcon)
                            }.buttonStyle(.plain)
                            if list.id != pinned.last?.id { Hairline(inset: 36) }
                        }
                    }
                }
            }.page()
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.refresh() }
    }

    func taskRow(_ task: NestTask) -> some View { TaskRow(task: task) }
}

/// A task as a Paper row: tick, title, area and date, owner. Opens the task.
struct TaskRow: View {
    @Environment(NestStore.self) private var store
    let task: NestTask

    var body: some View {
        let done = task.completed != nil
        let info = done ? "Done" : task.due?.formatted(.dateTime.weekday(.abbreviated).day().month()) ?? ""
        let detail = [task.personal ? "Only you" : task.area, info].filter { !$0.isEmpty }.joined(separator: " · ")
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                TickButton(done, label: done ? "Reopen \(task.title)" : "Complete \(task.title)") {
                    if done { store.reopen(task.id) } else { store.complete(task) }
                }
                NavigationLink(value: Route.task(task.id)) {
                    RowText(title: task.title, detail: detail, owner: task.owner, done: done)
                }.buttonStyle(.plain)
            }
            Hairline(inset: 36)
        }
    }
}

/// Adds tasks in place, like Reminders: type a title and press return for the
/// next one. Return on an empty row or tapping away ends it. The task opens
/// in its detail screen for dates, steps and notes.
struct NewTaskRow: View {
    @Environment(NestStore.self) private var store
    var title = "Add a task"
    /// Whose the new tasks are; the person adding by default.
    var owner: String? = nil
    /// Also offer Quick capture, for many things at once, dictation or photos.
    var quickCapture = false
    @State private var adding = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        if adding {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Tick(false).accessibilityHidden(true)
                    TextField("New task", text: $draft)
                        .font(.nest(16, .regular)).foregroundStyle(Color.ink)
                        .focused($focused).submitLabel(.next)
                        .onSubmit(next)
                        .accessibilityIdentifier("newtask.field")
                    if !draft.trimmed.isEmpty {
                        Button("Details", systemImage: "info.circle") { openDetails() }
                            .labelStyle(.iconOnly).font(.system(size: 20)).foregroundStyle(Color.violet)
                    }
                }
                .frame(minHeight: 52)
                Hairline(inset: 36)
            }
            .onAppear { focused = true }
            .onChange(of: focused) { _, now in
                guard !now else { return }
                // Return briefly drops focus before `next` takes it back.
                Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    if !focused { finish() }
                }
            }
            .onDisappear { save() }
        } else {
            HStack(spacing: 0) {
                AddRow(title) {
                    draft = ""
                    adding = true
                }
                .accessibilityIdentifier("capture")
                if quickCapture {
                    Button("Quick capture", systemImage: "text.badge.plus") { store.showCapture = true }
                        .labelStyle(.iconOnly).font(.system(size: 18)).foregroundStyle(Color.muted)
                        .frame(width: 44, height: 44)
                        .accessibilityIdentifier("capture.open")
                }
            }
        }
    }

    /// Return: keep the title and start the next one, or stop on an empty row.
    private func next() {
        if save() == nil {
            finish()
        } else {
            Task { focused = true }
        }
    }

    private func finish() {
        save()
        adding = false
    }

    private func openDetails() {
        guard let task = save() else { return }
        adding = false
        store.path.append(.task(task.id))
    }

    @discardableResult private func save() -> NestTask? {
        let text = draft.trimmed
        guard !text.isEmpty else { return nil }
        let task = NestTask(title: text, owner: owner ?? store.me)
        store.board.tasks.append(task)
        draft = ""
        return task
    }
}

/// Quick capture: empty your head. With OpenAI, Huushold sorts everything into
/// tasks, lists, routines and memory and shows what it did, with Undo. Without
/// it, lines become tasks to review, or memories.
struct CaptureView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    @State private var note = ""
    @State private var images: [Data] = []
    @State private var drafts: [NestTask] = []
    @State private var personal = false
    @State private var working: Task<Void, Never>?
    @State private var progress: [String] = []
    @State private var result: UUID?
    @State private var problem: String?
    @State private var consent = false
    @State private var savedMemories = 0

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var empty: Bool { note.trimmed.isEmpty && (route == nil || images.isEmpty) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SheetTop(title: "Quick capture")
                if let result, let line = store.board.messages[id: result] {
                    outcome(line)
                } else {
                    composer
                }
            }.page()
        }
        .onChange(of: note) {
            drafts = []
            savedMemories = 0
        }
        .onDisappear { working?.cancel() }
        .scrollDismissesKeyboard(.interactively).padding(.top, 16).background(Color.snow)
        .alert("Let OpenAI manage your household?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                sort()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Huushold sends what you capture, any photos, and your tasks, lists, routines, areas and memory to OpenAI. It then files everything right away and shows each change with Undo."
            )
        }
    }

    @ViewBuilder private var composer: some View {
        VStack(spacing: 14) {
            TextField(
                route == nil ? "One thought or task per line…" : "Dump anything: to-dos, things to buy, facts to remember…",
                text: $note, axis: .vertical
            )
            .lineLimit(3...10).font(.nest(17))
            .accessibilityIdentifier("capture.note")
            .disabled(working != nil)
            if route != nil { PhotoTray(images: $images) }
            HStack {
                TextAttachmentButton(text: $note, images: route == nil ? nil : $images)
                Spacer()
                DictationButton(text: $note)
            }
        }.panel()
        Toggle("Only me", isOn: $personal).tint(.violet).disabled(working != nil)
        if working != nil {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(images.isEmpty ? "Sorting it out…" : "Reading the photos…").font(.nest(15, .semibold))
                }
                ForEach(Array(progress.suffix(8).enumerated()), id: \.offset) { _, line in
                    Text("• " + line).font(.nest(14))
                }
            }.panel()
            Button("Stop", role: .cancel) { working?.cancel() }.font(.nest(15, .semibold))
        } else if route != nil {
            Text(
                "Huushold turns this into tasks, list items, routines and memories, and shows you everything it did. Scan a letter or invitation with +."
            ).foregroundStyle(Color.muted).font(.nest(15))
            if let problem { Text(problem).foregroundStyle(.red).font(.nest(14)) }
            PrimaryButton("Sort it out", icon: "sparkles") { agreed ? sort() : (consent = true) }
                .disabled(empty)
                .accessibilityIdentifier("capture.sort")
        } else {
            localReview
        }
    }

    @ViewBuilder private var localReview: some View {
        if drafts.isEmpty {
            Text("Type, dictate or scan a note. Review the tasks before adding them, or keep the lines as memories.")
                .foregroundStyle(Color.muted).font(.nest(15))
        } else {
            Label("\(drafts.count) to review", systemImage: "sparkles").font(.nest(18, .medium))
            ForEach($drafts) { $task in
                HStack(spacing: 12) {
                    Button {
                        drafts.removeAll { $0.id == task.id }
                    } label: {
                        Image(systemName: "minus.circle").foregroundStyle(Color.muted)
                    }.accessibilityLabel("Remove \(task.title)")
                    VStack(alignment: .leading) {
                        TextField("Task", text: $task.title, axis: .vertical).font(.nest(16, .semibold))
                        Menu(task.area) {
                            ForEach(store.board.areas) { area in Button(area.title) { task.area = area.title } }
                        }.font(.nest(14))
                    }
                    Spacer()
                    if !personal {
                        Menu {
                            Button(store.me) { task.owner = store.me }
                            Button(store.partner) { task.owner = store.partner }
                        } label: {
                            NestAvatar(name: task.owner)
                        }
                    }
                }
                Divider()
            }
        }
        if savedMemories != 0 {
            Label(
                savedMemories < 0 ? "Already in memory" : "Saved \(savedMemories) to memory",
                systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.violet).font(.nest(15, .semibold))
        }
        PrimaryButton(
            drafts.isEmpty ? "Review tasks" : "Add to Today", icon: drafts.isEmpty ? "sparkles" : "checkmark"
        ) {
            if drafts.isEmpty {
                drafts = LocalAssistant.splitTasks(note).map { title in
                    let area = store.board.areas.first { title.localizedCaseInsensitiveContains($0.title) }
                    return NestTask(title: title, owner: area?.owner ?? store.me, area: area?.title ?? "Household")
                }
            } else {
                store.board.tasks.append(
                    contentsOf: drafts.filter { !$0.title.trimmed.isEmpty }.map {
                        var copy = $0
                        copy.personal = personal
                        if personal { copy.owner = store.me }
                        return copy
                    })
                dismiss()
            }
        }.disabled(note.trimmed.isEmpty)
        if drafts.isEmpty {
            Button("Save to memory", systemImage: "brain.head.profile") { remember() }
                .font(.nest(15, .semibold)).foregroundStyle(Color.violet)
                .disabled(note.trimmed.isEmpty || savedMemories != 0)
                .accessibilityIdentifier("capture.memory")
        }
    }

    @ViewBuilder private func outcome(_ line: ChatLine) -> some View {
        Label("Sorted", systemImage: "sparkles").font(.display(24))
        Text(line.text).font(.nest(16))
        if let log = line.actions { ActionsCard(messageID: line.id, log: log) }
        Text(line.via).font(.nest(12)).foregroundStyle(Color.muted)
        Text("This is also in your \(line.personal ? "private" : "household") chat in Ask Huushold.")
            .font(.nest(13)).foregroundStyle(Color.muted)
        PrimaryButton("Done", icon: "checkmark") { dismiss() }
        Button("Capture more") {
            result = nil
            note = ""
            images = []
            progress = []
        }.font(.nest(15, .semibold)).foregroundStyle(Color.violet)
    }

    private func sort() {
        guard let route, working == nil, !empty else { return }
        problem = nil
        progress = []
        let text = note
        let photos = images
        working = Task {
            defer { working = nil }
            let outcome = await AskRunner.run(
                text, images: photos, capture: true, personal: personal, store: store, route: route
            ) { progress = $0 }
            switch outcome {
            case .answered(let id): result = id
            case .failed(let message): problem = message
            }
        }
    }

    /// Without OpenAI: each line becomes a memory, filed under no topic.
    private func remember() {
        let lines = note.split(separator: "\n").map { String($0).trimmed }.filter { !$0.isEmpty }
        let known = Set(store.board.memories.map { $0.text.lowercased() })
        let fresh = lines.filter { !known.contains($0.lowercased()) }
        store.board.memories += fresh.map {
            Memory(text: $0, source: "Quick capture · \(store.me)", personal: personal, added: .now)
        }
        savedMemories = fresh.isEmpty ? -1 : fresh.count
    }
}
