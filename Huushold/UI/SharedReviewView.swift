import SwiftUI

/// What was said goes to the connected AI, which does what it asks. Without one, and for what was shared, there are suggestions to approve.
struct ReviewSheet: View {
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    let item: SharedItem
    @State private var onDevice = false

    var body: some View {
        if item.spoken == true, !onDevice, OpenAIRoute.current(key: apiKey, account: account, source: source) != nil {
            CaptureView(said: item) { onDevice = true }
        } else {
            SharedReviewView(item: item) { onDevice = false }
        }
    }
}

/// What was shared from another app or said while holding the middle button, and what Huushold suggests doing about it. Only what's ticked is added.
struct SharedReviewView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    let item: SharedItem
    /// Hands what was said to the connected AI.
    var send: () -> Void = {}
    @State private var photos: [Data] = []
    @State private var drafts: [SharedDraft] = []
    @State private var via = ""
    @State private var reading = true
    @State private var personal = false
    @State private var problem: String?
    @State private var consent = false
    @State private var showsAll = false
    @State private var discarding = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var service: String { route?.via == LocalClaude.via ? "Claude" : "OpenAI" }
    private var spoken: Bool { item.spoken == true }
    private var chosen: Int { drafts.filter { $0.chosen && !$0.title.trimmed.isEmpty }.count }
    private var calendarReady: Bool { !CalendarFeed.shared.writableNames.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SheetTop(title: spoken ? "You said" : "Shared with Huushold")
                original
                if item.fitsNote { keep }
                if reading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(spoken ? "Sorting it out…" : "Looking for tasks and dates…").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    }
                } else {
                    suggestions
                }
                if let problem { Text(problem).font(.nest(14, .regular)).foregroundStyle(.red) }
                actions
            }.page()
        }
        .scrollDismissesKeyboard(.interactively).padding(.top, 16).background(Color.snow)
        .task { await start() }
        .alert("Let \(service) read this?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                Task { await read() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Huushold sends what you shared and both your names to \(service). This also lets Huushold use \(service) elsewhere in the app, where it can send your tasks, notes, routines and memory and file what you ask for."
            )
        }
        .confirmationDialog(spoken ? "Discard what you said?" : "Discard what you shared?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { finish() }
        }
    }

    // MARK: Parts

    private var original: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !spoken { Text(item.headline).font(.nest(16, .medium)).lineLimit(2) }
            if let link = item.link, let url = URL(string: link) {
                Link(destination: url) { Label(url.host() ?? link, systemImage: "link").lineLimit(1) }
                    .font(.nest(14, .regular)).foregroundStyle(Color.violet)
            }
            if !item.text.isEmpty, spoken || item.text != item.headline {
                Text(item.text).font(.nest(spoken ? 16 : 14, .regular)).foregroundStyle(spoken ? Color.ink : .muted).lineLimit(showsAll ? nil : 4)
                if item.text.count > 160 || item.text.filter(\.isNewline).count > 3 {
                    Button(showsAll ? "Show less" : "Show all") { showsAll.toggle() }
                        .font(.nest(14, .medium)).foregroundStyle(Color.violet)
                }
            }
            if item.cut == true {
                Text("This was too long to take in whole. Only the first part is here.").font(.nest(14, .regular)).foregroundStyle(Color.ink)
            }
            if !photos.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(photos.enumerated()), id: \.offset) { index, data in
                        if let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12))
                                .accessibilityLabel("Photo \(index + 1)")
                        }
                    }
                }
            }
        }.panel()
    }

    /// For a list or other text to keep as it is. Shown at once, as it doesn't need the suggestions.
    private var keep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Save as a note", systemImage: "note.text") { store.open(store.saveNote(item, personal: personal)) }
                .font(.nest(15, .medium)).foregroundStyle(Color.violet).frame(minHeight: 32)
                .accessibilityIdentifier("shared.note")
            Text("Keeps every line as it is.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            Toggle("Only me", isOn: $personal).tint(.violet)
        }
    }

    @ViewBuilder private var suggestions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(drafts.isEmpty ? "Nothing to do" : "Suggestions").font(.heading).accessibilityAddTraits(.isHeader)
            Text(
                drafts.isEmpty
                    ? "Huushold found no tasks or dates in this. You can add a task yourself."
                    : "Nothing is added until you say so. \(via)."
            )
            .font(.nest(13, .regular)).foregroundStyle(Color.muted)
        }
        ForEach($drafts) { $draft in
            SuggestedRow(draft: $draft, personal: personal, calendarReady: calendarReady)
            Divider().overlay(Color.hairline)
        }
        HStack {
            Button("Add a task", systemImage: "plus") { drafts.append(SharedDraft(title: "", owner: store.me)) }
                .accessibilityIdentifier("shared.addTask")
            Spacer()
            if route != nil, !agreed || via == Self.local {
                Button("Ask \(service)", systemImage: "sparkles") {
                    if spoken { send() } else if agreed { Task { await read() } } else { consent = true }
                }.accessibilityIdentifier("shared.ai")
            }
        }.font(.nest(15, .medium)).foregroundStyle(Color.violet)
        if !item.fitsNote { Toggle("Only me", isOn: $personal).tint(.violet) }
        if drafts.contains(where: { $0.date != nil && $0.timed }), !calendarReady {
            Text("To add events to a calendar, choose one in Household settings. Until then they’re added as tasks.")
                .font(.nest(13, .regular)).foregroundStyle(Color.muted)
        }
    }

    @ViewBuilder private var actions: some View {
        PrimaryButton(chosen == 1 ? "Add 1" : "Add \(chosen)", icon: "checkmark") { add() }
            .disabled(reading || chosen == 0).accessibilityIdentifier("shared.add")
        Button("Discard", role: .destructive) { discarding = true }
            .font(.nest(15, .medium)).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityIdentifier("shared.discard")
    }

    // MARK: Steps

    private static let local = String(localized: "Found on this iPhone")

    private func start() async {
        photos = store.inbox?.photos(of: item) ?? []
        if item.personal == true { personal = true }
        if let kept = store.suggested[item.id] {
            (drafts, via, reading) = (kept.drafts, kept.via, false)
        } else {
            await read()
        }
    }

    private func read() async {
        reading = true
        problem = nil
        defer { reading = false }
        if spoken {
            set(SharedFinder.spoken(item.text, me: store.me, lists: SpokenActions.lists(store)), via: Self.local)
            return
        }
        if agreed, let route {
            do {
                set(try await SharedReader.drafts(item, photos: photos, store: store, route: route), via: String(localized: "Suggested \(route.via.lowercasedFirst)"))
                return
            } catch {
                if Task.isCancelled { return }
                problem = error.localizedDescription
            }
        }
        let text = [item.text, await SharedFinder.read(photos)].filter { !$0.isEmpty }.joined(separator: "\n")
        guard !Task.isCancelled else { return }
        set(
            SharedFinder.drafts(title: item.title.isEmpty && text.isEmpty ? item.headline : item.title, text: text, me: store.me),
            via: Self.local)
    }

    private func set(_ found: [SharedDraft], via: String) {
        drafts = found.map { draft in
            var draft = draft
            if draft.kind == .event, !calendarReady { draft.kind = .task }
            return draft
        }
        self.via = via
        store.suggested[item.id] = (drafts, via)
    }

    private func add() {
        let result = store.approve(drafts, from: item, personal: personal)
        guard result.left.isEmpty else {
            // The rest is added; only what the calendar refused stays.
            drafts = result.left
            store.suggested[item.id] = (drafts, via)
            problem = result.problem
            return
        }
        finish()
    }

    private func finish() {
        store.finishShared(item)
        dismiss()
    }
}

private struct SuggestedRow: View {
    @Environment(NestStore.self) private var store
    @Binding var draft: SharedDraft
    let personal: Bool
    let calendarReady: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { draft.chosen.toggle() } label: { Tick(draft.chosen).frame(width: 26, height: 30) }
                .buttonStyle(.plain)
                .accessibilityLabel(draft.chosen ? "Leave out \(draft.title)" : "Include \(draft.title)")
            VStack(alignment: .leading, spacing: 6) {
                TextField("What", text: $draft.title, axis: .vertical).font(.nest(16, .medium)).frame(minHeight: 30)
                    .accessibilityIdentifier("shared.title")
                if dated, let date = draft.date {
                    DatePicker(
                        "When", selection: Binding(get: { date }, set: { move(to: $0) }),
                        displayedComponents: draft.timed ? [.date, .hourAndMinute] : .date
                    )
                    .labelsHidden().datePickerStyle(.compact)
                }
                HStack(spacing: 14) {
                    Menu {
                        Picker("Add as", selection: $draft.kind) {
                            Label("Task", systemImage: "circle").tag(SharedDraft.Kind.task)
                            if calendarReady, draft.date != nil {
                                Label("Calendar event", systemImage: "calendar").tag(SharedDraft.Kind.event)
                            }
                            Label("Memory", systemImage: "brain.head.profile").tag(SharedDraft.Kind.memory)
                            if !personal {
                                ForEach(SpokenActions.lists(store)) { list in
                                    Label(list.title, systemImage: list.kindIcon).tag(SharedDraft.Kind.item(list.id))
                                }
                            }
                        }
                        if !dated {
                            // Only tasks and events have a date.
                        } else if draft.date == nil {
                            Button("Add a date", systemImage: "calendar.badge.plus") { draft.date = Calendar.current.startOfDay(for: .now) }
                        } else {
                            Button(draft.timed ? "Without a time" : "Set a time", systemImage: "clock") {
                                if !draft.timed { draft.date = draft.due }
                                draft.timed.toggle()
                                draft.end = nil
                            }
                            Button("Remove the date", systemImage: "calendar.badge.minus") {
                                (draft.date, draft.end, draft.timed, draft.kind) = (nil, nil, false, .task)
                            }
                        }
                    } label: { choice(kindName) }
                    .accessibilityIdentifier("shared.kind")
                    Spacer()
                    if draft.kind == .task, !personal {
                        Menu {
                            Button(store.me) { draft.owner = store.me }
                            Button(store.partner) { draft.owner = store.partner }
                        } label: { NestAvatar(name: draft.owner) }
                    }
                }
                if !draft.location.isEmpty || !draft.notes.isEmpty {
                    Text([draft.location, draft.notes].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nest(13, .regular)).foregroundStyle(Color.faint).lineLimit(3)
                }
            }
        }.opacity(draft.chosen ? 1 : 0.45)
    }

    private var dated: Bool {
        switch draft.kind {
        case .task, .event: true
        case .memory: false
        case .item: personal
        }
    }

    private var kindName: String {
        switch draft.kind {
        case .task: String(localized: "Task")
        case .event: String(localized: "Calendar event")
        case .memory: String(localized: "Memory")
        // A shared note isn't for "Only me".
        case .item(let id): personal ? String(localized: "Task") : store.board.lists[id: id]?.title ?? String(localized: "Task")
        }
    }

    private func choice(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
        }.font(.nest(14, .regular)).foregroundStyle(Color.muted).frame(minHeight: 32)
    }

    /// The end moves along, so the event keeps its length.
    private func move(to date: Date) {
        if let old = draft.date, let end = draft.end { draft.end = end.addingTimeInterval(date.timeIntervalSince(old)) }
        draft.date = date
    }
}

/// On Home, while something shared waits.
struct SharedWaiting: View {
    @Environment(NestStore.self) private var store
    var body: some View {
        if let next = store.shared.first {
            Button { store.reviewing = next } label: {
                HStack(spacing: 14) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.shared.count == 1 ? "1 thing to review" : "\(store.shared.count) things to review")
                            .font(.nest(16, .regular)).foregroundStyle(Color.ink)
                        Text(next.headline).font(.nest(13, .regular)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.faint)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("shared.waiting")
        }
    }
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
