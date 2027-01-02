import SwiftUI

/// The Home tab: what the day holds, what there is to do, and the pinned notes.
struct TodayView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(NestStore.self) private var store
    @State private var showDone = false
    @State private var showAllTasks = false
    @State private var showAllRoutines = false
    @State private var openedRoutine: Routine?
    /// The new task line being typed in. Each has its own id, so + can start another while the last one is closing.
    @State private var line: UUID?
    private var adding: Bool { line != nil }
    private var pinned: [NestList] { Array(store.board.openLists.filter(\.pinned).prefix(3)) }

    var body: some View {
        // Read so the page is drawn again when the app is opened the next day.
        let _ = phase
        let tasks = HomeThing.tasks(store.board, for: store.me, adding: adding)
        let routines = HomeThing.routines(store.board, for: store.me)
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: .sectionGap) {
                    PageHeader(
                        Date.now.formatted(.dateTime.weekday(.wide)).sentenceCased, subtitle: Date.now.formatted(.dateTime.day().month(.wide)))
                    BriefingHome()
                    LaundryHome()
                    LetterAsks()
                    WeekHome()
                    HelpTaken()
                    SharedWaiting()
                    TodayCalendarSection()
                    VStack(spacing: 0) {
                        taskSection(tasks)
                        if !routines.items.isEmpty {
                            Color.hairline.frame(height: 1).padding(.vertical, 6)
                            routineSection(routines)
                        }
                        let done = HomeThing.done(store.board)
                        FoldedDone(title: "\(done.count) done today", empty: done.isEmpty, expanded: $showDone) {
                            ForEach(done, id: \.self) { finishedRow($0) }
                        }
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
                                    LibraryRow(title: list.title, subtitle: list.listSubtitle, icon: list.kindIcon)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    AheadSection()
                }.page()
            }
            .scrollDismissesKeyboard(.interactively)
            .taskPage()
            .refreshable { await store.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in show(reader) }
            .onChange(of: tasks.items.count) { show(reader) }
        }
        .sheet(item: $openedRoutine) { RoutineGuideView(routine: $0) }
    }

    private func taskSection(_ tasks: HomeSection<NestTask>) -> some View {
        VStack(spacing: 0) {
            LinkHeading(title: "Tasks", route: .tasks, identifier: "tasks.open",
                addLabel: "Add a task", addIdentifier: "capture", showAddLabel: true) {
                line = UUID()
            }
            if tasks.items.isEmpty && !adding {
                Text("No open tasks")
                    .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            }
            ForEach(tasks.rows(expanded: showAllTasks)) { TaskRow(task: $0, onHome: true) }
            if tasks.hiddenCount > 0 { more(tasks.hiddenCount, expanded: $showAllTasks, id: "tasks.more") }
            if let line {
                NewTaskField(adding: Binding(get: { self.line == line }, set: { if !$0, self.line == line { self.line = nil } }))
                    .id(line)
                // Keep the keyboard's edge clear of the new task.
                Color.clear.frame(height: 26).id("newtask.end")
            }
        }
    }

    private func routineSection(_ routines: HomeSection<Routine>) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { store.tab = .household } label: { SectionLinkLabel(title: "Routines") }
                    .buttonStyle(.plain).accessibilityIdentifier("routines.open")
                Spacer()
                Text("\(routines.totalMinutes) min total").font(.nest(14, .medium))
            }
            .foregroundStyle(Color.muted)
            ForEach(routines.rows(expanded: showAllRoutines)) { routineRow($0, done: false) }
            if routines.hiddenCount > 0 { more(routines.hiddenCount, expanded: $showAllRoutines, id: "routines.more") }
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

    @ViewBuilder private func finishedRow(_ thing: HomeThing) -> some View {
        switch thing {
        case .task(let id):
            if let task = store.board.tasks[id: id] { TaskRow(task: task) }
        case .routine(let id):
            if let routine = store.board.routines[id: id] { routineRow(routine, done: true) }
        }
    }

    private func routineRow(_ routine: Routine, done: Bool) -> some View {
        HStack(spacing: 14) {
            TickButton(done, label: "\(done ? "Done" : "Complete") \(routine.title)") { store.finishRoutine(routine) }
                .disabled(done)
            Button { openedRoutine = routine } label: {
                HStack(spacing: 14) {
                    Text(routine.title).font(.nest(17, .regular)).foregroundStyle(done ? Color.muted : .ink)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text("\(routine.minutes) min").font(.nest(14, .regular)).monospacedDigit()
                        .foregroundStyle(Color.muted).fixedSize()
                    // After completion the owner is the next person, not the one who did it.
                    if !done { NestAvatar(name: routine.owner) }
                }
                .frame(minHeight: 46).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("routine.open")
        }
    }

    private func more(_ count: Int, expanded: Binding<Bool>, id: String) -> some View {
        Button {
            withAnimation(.snappy) { expanded.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium))
                    .rotationEffect(.degrees(expanded.wrappedValue ? 90 : 0)).frame(width: 22)
                Text(expanded.wrappedValue ? "Show fewer" : "Show all · \(count) more").font(.nest(15, .regular))
                Spacer()
            }
            .foregroundStyle(Color.muted).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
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
    var onHome = false

    var body: some View {
        let done = task.completed != nil
        // Older ones would only make a long list of hearts to give.
        let recent = task.completed.map { $0 > .now.addingTimeInterval(-7 * 24 * 3600) } ?? false
        // Home and the Today group both supply the day.
        let detail = task.due.flatMap { due in
            done || Calendar.current.isDateInToday(due) ? nil : Self.day(due)
        } ?? ""
        HStack(spacing: 14) {
            TickButton(done, label: done ? "Reopen \(task.title)" : "Complete \(task.title)") {
                if done { store.reopen(task.id) } else { store.complete(task) }
            }
            NavigationLink(value: Route.task(task.id)) {
                RowText(title: task.title, detail: detail, owner: task.doer, done: done, trailing: onHome ? nil : Self.todayDetail(task))
            }.buttonStyle(.plain)
            if recent { ThanksHeart(task: task) }
        }
        .swipeToDelete(task.id) { store.deleteTask(task.id) }
    }

    static func todayDetail(_ task: NestTask) -> String? {
        guard task.completed == nil, let due = task.due, Calendar.current.isDateInToday(due) else { return nil }
        if !task.steps.isEmpty {
            return String(localized: "\(task.steps.filter(\.done).count) of \(task.steps.count) done")
        }
        guard due != Calendar.current.startOfDay(for: due) else { return nil }
        return due.formatted(.dateTime.hour().minute())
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
    @Environment(NestStore.self) private var store
    @Binding var owner: String?
    @State private var choice: String?
    @State private var addingFor: String?

    private var assignee: String { owner ?? choice ?? store.me }

    var body: some View {
        if let addingFor {
            NewTaskField(owner: addingFor, adding: Binding(get: { self.addingFor != nil }, set: { if !$0 { self.addingFor = nil } }))
        } else {
            HStack(spacing: 10) {
                AddRow("Add a task") { addingFor = assignee }.accessibilityIdentifier("capture")
                Menu {
                    ForEach([store.me, store.partner], id: \.self) { name in
                        Button(name) {
                            // Keep the new task visible when assigning under a person's filter.
                            if owner == nil { choice = name } else { owner = name }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Assigned to \(assignee)")
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .medium))
                    }
                    .font(.nest(14)).foregroundStyle(Color.muted).frame(minHeight: 44)
                }
                .accessibilityIdentifier("tasks.newOwner")
            }
            .onChange(of: owner) { choice = nil }
        }
    }
}

/// The row being typed in. It clears `adding` when it's done and the keyboard has gone: taken away any sooner,
/// the page jumps down by the height of the keyboard.
struct NewTaskField: View {
    @Environment(NestStore.self) private var store
    @Environment(\.openPage) private var openPage
    var owner: String? = nil
    /// The responsibility it's for.
    var duty: UUID? = nil
    @Binding var adding: Bool
    @State private var draft = ""
    @State private var closing = false

    var body: some View {
        HStack(spacing: 14) {
            Tick(false).accessibilityHidden(true)
            LineField(prompt: String(localized: "New task"), text: $draft, identifier: "newtask.field", onReturn: { save() != nil }, onEnd: finish)
            if let owner { NestAvatar(name: owner) }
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
        if let openPage { openPage(.task(task.id)) } else { store.path.append(.task(task.id)) }
    }

    @discardableResult private func save() -> NestTask? {
        let text = draft.trimmed
        guard !text.isEmpty else { return nil }
        let task = NestTask(title: text, owner: owner ?? store.me, duty: duty)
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
    @AppStorage("ask.agentAgreed") private var openAIAgreed = false
    /// What was said, when it came from the middle button.
    var said: SharedItem? = nil
    /// Suggest from it on this iPhone instead.
    var suggest: () -> Void = {}
    @State private var note = ""
    @State private var images: [Data] = []
    @State private var drafts: [NestTask] = []
    @State private var working: Task<Void, Never>?
    @State private var progress: [String] = []
    @State private var result: UUID?
    @State private var problem: String?
    @State private var consent = false
    @State private var savedMemories = 0
    @State private var discarding = false

    private var route: OpenAIRoute? { OpenAIRoute.reachable(key: apiKey, account: account, source: source) }
    private var service: String { route?.service ?? "OpenAI" }
    private var usingHome: Bool { route?.atHome == true }
    /// Each company is allowed by itself.
    private var agreed: Bool {
        get { usingHome ? HomeClaude.shared.agreed : openAIAgreed }
        nonmutating set { if usingHome { HomeClaude.shared.agreed = newValue } else { openAIAgreed = newValue } }
    }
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
        .task { await HomeClaude.shared.check() }
        .onDisappear { working?.cancel() }
        .scrollDismissesKeyboard(.interactively).padding(.top, 16).background(Color.snow)
        .confirmationDialog("Discard what you said?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive) {
                if let said { store.finishShared(said) }
                dismiss()
            }
        }
        .alert("Let \(service) manage your household?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                sort()
            }
            Button("Cancel", role: .cancel) { if said != nil { suggest() } }
        } message: {
            Text(
                "Huushold sends what you capture, any photos, and your tasks, notes, routines and memory to \(service). It then files everything right away and shows each change with Undo."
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
        }.panel().disabled(working != nil)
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
            if let problem { Text(problem).foregroundStyle(.red).font(.nest(14)) }
            Text("Huushold saves changes immediately. You can undo them after sorting.")
                .foregroundStyle(Color.muted).font(.nest(15))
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
        if said == nil, working == nil, note.isEmpty, images.isEmpty { emptying }
    }

    /// For when there's too much to type.
    private var emptying: some View {
        Button { store.open(.dump) } label: {
            HStack(spacing: 14) {
                Image(systemName: "waveform").font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Empty your head").font(.nest(16, .regular))
                    Text("Speak hands-free and see what came of it.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
            }.frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("dump.open")
    }

    @ViewBuilder private var localReview: some View {
        if !drafts.isEmpty {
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
                    Menu {
                        Button(store.me) { task.owner = store.me }
                        Button(store.partner) { task.owner = store.partner }
                    } label: {
                        NestAvatar(name: task.owner)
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
        if drafts.isEmpty {
            let tasks = LocalAssistant.splitTasks(note)
            let review: LocalizedStringKey = switch tasks.count {
            case 0: "Review tasks"
            case 1: "Review 1 task"
            default: "Review \(tasks.count) tasks"
            }
            let add = Button {
                drafts = tasks.map { NestTask(title: $0, owner: store.me) }
            } label: {
                Text(review).font(.nest(14, .semibold))
            }
            .buttonStyle(CapsuleActionStyle(primary: true))
            .disabled(tasks.isEmpty).accessibilityIdentifier("capture.review")
            let save = Button(action: remember) {
                Text("Save to household memory").font(.nest(14, .medium))
            }
            .buttonStyle(CapsuleActionStyle(primary: false))
            .disabled(note.trimmed.isEmpty || savedMemories != 0).accessibilityIdentifier("capture.memory")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { add; save }
                VStack(spacing: 10) { add; save }
            }
        } else {
            let ready = drafts.filter { !$0.title.trimmed.isEmpty }
            PrimaryButton("Add to Tasks", icon: "checkmark") {
                store.board.tasks.append(contentsOf: ready)
                dismiss()
            }.disabled(ready.isEmpty)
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
        Text("This is also in your general household chat in Ask Huushold.")
            .font(.nest(13)).foregroundStyle(Color.muted)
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
                text, images: photos, intake: said == nil ? .capture : .spoken, store: store, route: route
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

    /// Without OpenAI: each line becomes a memory, filed under no topic.
    private func remember() {
        let lines = note.split(separator: "\n").map { String($0).trimmed }.filter { !$0.isEmpty }
        var known = Set(store.board.memories.map { $0.text.lowercased() })
        let fresh = lines.filter { known.insert($0.lowercased()).inserted }
        store.board.memories += fresh.map {
            Memory(text: $0, source: String(localized: "Quick capture · \(store.me)"), added: .now)
        }
        savedMemories = fresh.isEmpty ? -1 : fresh.count
    }
}
