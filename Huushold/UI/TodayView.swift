import SwiftUI

/// The Home tab: what the day holds, what there is to do, and the pinned notes.
struct TodayView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(NestStore.self) private var store
    @State private var showDone = false
    /// Everything there is to do, not just the first few.
    @State private var showAll = false
    /// The new task line being typed in. Each has its own id, so + can start another while the last one is closing.
    @State private var line: UUID?
    private var adding: Bool { line != nil }
    private var pinned: [NestList] { Array(store.board.openLists.filter(\.pinned).prefix(3)) }
    private var open: [NestTask] { store.board.tasks.filter { $0.completed == nil } }
    private var routines: [Routine] { store.board.routines.filter(\.due) }
    /// The same count the briefing shows, from dates and routines alone.
    private var briefingHint: String {
        let due = BriefingMaker.local(store).should.count
        switch due {
        case 0: return String(localized: "Nothing urgent. See what could be done")
        case 1: return String(localized: "1 thing for today, and what could be done next")
        default: return String(localized: "\(due) things for today, and what could be done next")
        }
    }

    var body: some View {
        // Read so the page is drawn again when the app is opened the next day.
        let _ = phase
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: .sectionGap) {
                    PageHeader(
                        Date.now.formatted(.dateTime.weekday(.wide)).sentenceCased, subtitle: Date.now.formatted(.dateTime.day().month(.wide)),
                        sparkle: PageSparkle(label: "Plan my day. \(briefingHint)", identifier: "briefing") { store.showBriefing = true })
                    SharedWaiting()
                    TodayCalendarSection()
                    VStack(spacing: 0) {
                        LinkHeading(title: "Tasks", route: .tasks, identifier: "tasks.open", addLabel: "Add a task", addIdentifier: "capture") {
                            line = UUID()
                        }
                        OneThingButton(title: "Just one thing", things: OneThing.order(store.board, for: store.me))
                        if open.isEmpty && routines.isEmpty && !adding {
                            Text(store.board.tasks.isEmpty ? "Nothing to do yet. Tap + to add a task." : "Nothing left to do")
                                .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        }
                        let home = OneThing.home(store.board, for: store.me, adding: adding)
                        ForEach(home.shown, id: \.self) { row($0) }
                        if showAll { ForEach(home.rest, id: \.self) { row($0) } }
                        if !home.rest.isEmpty { more(home.rest.count) }
                        if let line {
                            NewTaskField(adding: Binding(get: { self.line == line }, set: { if !$0, self.line == line { self.line = nil } }))
                                .id(line)
                            // Kept in view with the line, so the keyboard's edge doesn't touch it.
                            Color.clear.frame(height: 26).id("newtask.end")
                        }
                        let done = OneThing.done(store.board)
                        FoldedDone(title: "\(done.count) done today", empty: done.isEmpty, expanded: $showDone) {
                            ForEach(done, id: \.self) { row($0) }
                        }
                        // In this stack, not its own section: with nothing to show it must take no space.
                        AheadSection()
                    }
                    if !pinned.isEmpty {
                        VStack(spacing: 0) {
                            NestHeading("Pinned notes") {
                                // Pinned, so it's here afterwards.
                                Button { store.startNote(pinned: true) } label: {
                                    Image(systemName: "plus").font(.system(size: 16)).frame(width: 44, height: 44, alignment: .trailing)
                                        .contentShape(Rectangle())
                                }.accessibilityLabel("New pinned note").accessibilityIdentifier("pinned.add")
                            }
                            ForEach(pinned) { list in
                                NavigationLink(value: Route.list(list.id)) {
                                    LibraryRow(
                                        title: list.title, subtitle: list.listSubtitle,
                                        icon: list.personal ? "lock" : list.kindIcon)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }.page()
            }
            .scrollDismissesKeyboard(.interactively)
            .taskPage()
            .refreshable { await store.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in show(reader) }
            .onChange(of: open.count) { show(reader) }
        }
    }

    private func show(_ reader: ScrollViewProxy) {
        guard adding else { return }
        Task {
            // The page makes room for the keyboard, and scrolls to the line itself, just after it has shown.
            try? await Task.sleep(for: .milliseconds(100))
            withAnimation { reader.scrollTo("newtask.end") }
        }
    }

    @ViewBuilder private func row(_ thing: OneThing) -> some View {
        switch thing {
        case .task(let id):
            if let task = store.board.tasks[id: id] { TaskRow(task: task) }
        case .routine(let id):
            if let routine = store.board.routines[id: id] {
                // Done today it's in the fold below, where it can't be ticked again.
                let done = !routine.due
                HStack(spacing: 14) {
                    TickButton(done, label: "\(done ? "Done" : "Complete") \(routine.title)") { store.finishRoutine(routine) }
                        .disabled(done)
                    Button {
                        store.tab = .household
                    } label: {
                        // Once done, the owner is whose turn is next, not who did it.
                        RowText(
                            title: routine.title, detail: "\(routine.room) · \(routine.minutes) min", owner: done ? nil : routine.owner,
                            done: done)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    /// The rest, folded away so the page stays short.
    private func more(_ count: Int) -> some View {
        Button {
            withAnimation(.snappy) { showAll.toggle() }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium))
                    .rotationEffect(.degrees(showAll ? 90 : 0)).frame(width: 22)
                Text(showAll ? "Show fewer" : "Show all · \(count) more").font(.nest(15, .regular))
                Spacer()
            }
            .foregroundStyle(Color.muted).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("tasks.more")
    }
}

/// What's finished, folded away under one quiet line.
struct FoldedDone<Rows: View>: View {
    let title: LocalizedStringKey
    let empty: Bool
    @Binding var expanded: Bool
    @ViewBuilder let rows: Rows
    var body: some View {
        // One stack, so spacing set from outside goes above the whole group, not above each row.
        VStack(spacing: 0) {
            if !empty {
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium))
                            .rotationEffect(.degrees(expanded ? 90 : 0)).frame(width: 22)
                        Text(title).font(.nest(15, .regular))
                        Spacer()
                    }
                    .foregroundStyle(Color.faint).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if expanded { rows }
            }
        }
    }
}

/// A task as a Paper row: tick, title, date, owner. Opens the task.
struct TaskRow: View {
    @Environment(NestStore.self) private var store
    let task: NestTask

    var body: some View {
        let done = task.completed != nil
        // Older ones would only make a long list of hearts to give.
        let recent = task.completed.map { $0 > .now.addingTimeInterval(-7 * 24 * 3600) } ?? false
        let info = done ? "" : task.due.map(Self.day) ?? ""
        let detail = [task.personal ? String(localized: "Only you") : "", info].filter { !$0.isEmpty }.joined(separator: " · ")
        HStack(spacing: 14) {
            TickButton(done, label: done ? "Reopen \(task.title)" : "Complete \(task.title)") {
                if done { store.reopen(task.id) } else { store.complete(task) }
            }
            NavigationLink(value: Route.task(task.id)) {
                RowText(title: task.title, detail: detail, owner: task.doer, done: done)
            }.buttonStyle(.plain)
            if recent { ThanksHeart(task: task) }
        }
        .swipeToDelete(task.id) { store.deleteTask(task.id) }
    }

    /// The due day as people say it: "Today", "Tomorrow", then the date.
    static func day(_ due: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(due) { return String(localized: "Today") }
        if calendar.isDateInTomorrow(due) { return String(localized: "Tomorrow") }
        if calendar.isDateInYesterday(due) { return String(localized: "Yesterday") }
        return due.formatted(.dateTime.weekday(.abbreviated).day().month())
    }
}

/// Adds tasks in place, like Reminders: type a title and press return for the
/// next one. Return or delete on an empty row, or tapping away, ends it. The task opens
/// in its detail screen for dates, steps and notes.
struct NewTaskRow: View {
    /// Whose the new tasks are; the person adding by default.
    var owner: String? = nil
    @State private var adding = false
    var body: some View {
        if adding {
            NewTaskField(owner: owner, adding: $adding)
        } else {
            AddRow("Add a task") { adding = true }.accessibilityIdentifier("capture")
        }
    }
}

/// The row being typed in. It clears `adding` when it's done and the keyboard has gone: taken away any sooner,
/// the page jumps down by the height of the keyboard.
struct NewTaskField: View {
    @Environment(NestStore.self) private var store
    var owner: String? = nil
    @Binding var adding: Bool
    @State private var draft = ""
    @State private var closing = false

    var body: some View {
        HStack(spacing: 14) {
            Tick(false).accessibilityHidden(true)
            LineField(prompt: String(localized: "New task"), text: $draft, identifier: "newtask.field", onReturn: { save() != nil }, onEnd: finish)
            if !draft.trimmed.isEmpty {
                Button("Details", systemImage: "info.circle") { openDetails() }
                    .labelStyle(.iconOnly).font(.system(size: 20)).foregroundStyle(Color.violet)
            }
        }
        .frame(minHeight: 52)
        .allowsHitTesting(!closing)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            if closing { adding = false }
        }
        .onDisappear { save() }
    }

    private func finish() {
        save()
        closing = true
        Task {
            // With a hardware keyboard, or when another field takes over, no keyboard goes away.
            try? await Task.sleep(for: .milliseconds(600))
            adding = false
        }
    }

    private func openDetails() {
        guard let task = save() else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
///
/// What was said while holding the middle button comes here too, and is sent right away.
struct CaptureView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    /// What was said, when it came from the middle button.
    var said: SharedItem? = nil
    /// Suggest from it on this iPhone instead.
    var suggest: () -> Void = {}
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
    @State private var discarding = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var empty: Bool { note.trimmed.isEmpty && (route == nil || images.isEmpty) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SheetTop(title: said == nil ? "Quick capture" : "You said")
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
        .onAppear {
            guard let said, note.isEmpty else { return }
            note = said.text
            if agreed { sort() } else { consent = true }
        }
        .onDisappear { working?.cancel() }
        .scrollDismissesKeyboard(.interactively).padding(.top, 16).background(Color.snow)
        .confirmationDialog("Discard what you said?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                if let said { store.finishShared(said) }
                dismiss()
            }
        }
        .alert("Let OpenAI manage your household?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                sort()
            }
            Button("Cancel", role: .cancel) { if said != nil { suggest() } }
        } message: {
            Text(
                "Huushold sends what you capture, any photos, and your tasks, notes, routines and memory to OpenAI. It then files everything right away and shows each change with Undo."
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
            if said == nil {
                Text(
                    "Huushold turns this into tasks, notes, routines and memories, and shows you everything it did. Scan a letter or invitation with +."
                ).foregroundStyle(Color.muted).font(.nest(15))
            }
            if let problem { Text(problem).foregroundStyle(.red).font(.nest(14)) }
            PrimaryButton("Sort it out", icon: "sparkles") { agreed ? sort() : (consent = true) }
                .disabled(empty)
                .accessibilityIdentifier("capture.sort")
            if said != nil {
                if problem != nil {
                    Button("Get suggestions on this iPhone", systemImage: "iphone") { suggest() }
                        .font(.nest(15, .semibold)).foregroundStyle(Color.violet)
                        .accessibilityIdentifier("capture.suggest")
                }
                Button("Discard", role: .destructive) { discarding = true }
                    .font(.nest(15, .medium)).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 44)
            }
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
                    TextField("Task", text: $task.title, axis: .vertical).font(.nest(16, .semibold))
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
            drafts.isEmpty ? "Review tasks" : "Add to Tasks", icon: drafts.isEmpty ? "sparkles" : "checkmark"
        ) {
            if drafts.isEmpty {
                drafts = LocalAssistant.splitTasks(note).map { NestTask(title: $0, owner: store.me) }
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
        if said == nil {
            Label("Sorted", systemImage: "sparkles").font(.display(24))
        } else {
            Text(note).font(.nest(16, .regular)).frame(maxWidth: .infinity, alignment: .leading).panel()
        }
        Group {
            ReplyText(text: line.text, line: line)
            if let log = line.actions { ActionsCard(messageID: line.id, log: log) }
        }.opensLinksOnTop()
        Text(line.via).font(.nest(12)).foregroundStyle(Color.muted)
        Text(line.personal ? "This is also in your general private chat in Ask Huushold." : "This is also in your general household chat in Ask Huushold.")
            .font(.nest(13)).foregroundStyle(Color.muted)
        if said != nil {
            // It was sent without asking whose it is, so switching takes it all back and does it again.
            Toggle("Only me", isOn: Binding(get: { personal }, set: { redo(line, personal: $0) })).tint(.violet)
        }
        PrimaryButton("Done", icon: "checkmark") { dismiss() }
        if said == nil {
            Button("Capture more") {
                result = nil
                note = ""
                images = []
                progress = []
            }.font(.nest(15, .semibold)).foregroundStyle(Color.violet)
        }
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
                text, images: photos, intake: said == nil ? .capture : .spoken, personal: personal, store: store, route: route
            ) { progress = $0 }
            switch outcome {
            case .answered(let id):
                result = id
                // Also when it was stopped halfway, so what's done isn't done again from Home.
                if let said { store.finishShared(said) }
            case .failed(let message): problem = message
            }
        }
    }

    private func redo(_ line: ChatLine, personal: Bool) {
        store.takeBack(line.id)
        self.personal = personal
        result = nil
        sort()
    }

    /// Without OpenAI: each line becomes a memory, filed under no topic.
    private func remember() {
        let lines = note.split(separator: "\n").map { String($0).trimmed }.filter { !$0.isEmpty }
        let known = Set(store.board.memories.map { $0.text.lowercased() })
        let fresh = lines.filter { !known.contains($0.lowercased()) }
        store.board.memories += fresh.map {
            Memory(text: $0, source: String(localized: "Quick capture · \(store.me)"), personal: personal, added: .now)
        }
        savedMemories = fresh.isEmpty ? -1 : fresh.count
    }
}
