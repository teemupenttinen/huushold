import SwiftUI

/// "What should we do?": what needs doing now and what could be done soon,
/// each opening its item, some with a request ready for Ask Huushold.
struct BriefingView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    @State private var loading: Task<Void, Never>?
    @State private var note: String?
    @State private var consent = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: .sectionGap) {
                SheetTop(title: "What should we do?")
                if let briefing = store.briefing {
                    content(briefing)
                } else {
                    ProgressView("Looking at your household…").frame(maxWidth: .infinity).padding(.vertical, 40)
                }
            }.page().padding(.top, 18)
        }
        .background(Color.snow)
        .task {
            // Reuse a recent briefing; make a new one when it is older than 30 minutes.
            if let made = store.briefing?.made, made.timeIntervalSinceNow > -1800 { return }
            make()
        }
        .onDisappear { loading?.cancel() }
        .alert("Let OpenAI read your household?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                make()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Huushold sends your tasks, notes, routines and memory to OpenAI to write the briefing. Your private items are included, and the briefing is only shown to you."
            )
        }
    }

    @ViewBuilder private func content(_ briefing: Briefing) -> some View {
        Text(briefing.intro).font(.nest(17, .regular)).foregroundStyle(Color.muted)
        if loading != nil {
            HStack(spacing: 8) {
                ProgressView()
                Text("Updating…").font(.nest(14)).foregroundStyle(Color.muted)
            }
        }
        if !briefing.should.isEmpty { section("Today", id: "Today", briefing.should) }
        if !briefing.could.isEmpty { section("Soon", id: "Soon", briefing.could) }
        if let note { Text(note).font(.nest(13)).foregroundStyle(Color.muted) }
        HStack {
            Text("\(briefing.via) · \(briefing.made.formatted(date: .omitted, time: .shortened))")
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise") { make() }.disabled(loading != nil)
                .accessibilityIdentifier("briefing.refresh")
        }.font(.nest(13, .semibold)).foregroundStyle(Color.muted)
        if route != nil && !agreed {
            Button {
                consent = true
            } label: {
                Label("Get a fuller briefing from OpenAI", systemImage: "sparkles").font(.nest(15, .semibold))
            }.foregroundStyle(Color.violet)
        }
    }

    private func section(_ title: LocalizedStringKey, id: String, _ items: [Briefing.Item]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NestHeading(title) { EmptyView() }
            ForEach(items) { item in row(item) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityIdentifier("briefing.\(id)")
    }

    /// The same row as on Home, so it reads the same way: what it is on the left, one fact under the title, who on the right.
    private func row(_ item: Briefing.Item) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                mark(item)
                let text = RowText(title: item.title, detail: item.why, owner: item.owner, done: done(item))
                if let event = item.event {
                    Button { store.open(event) } label: { text }.buttonStyle(.plain)
                } else if let link = item.link, store.exists(link) {
                    Button { store.open(link) } label: { text }.buttonStyle(.plain)
                } else {
                    text.accessibilityElement(children: .combine)
                }
            }
            if let ask = item.ask, !done(item) {
                Button {
                    store.showBriefing = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        store.ask(prompt: ask)
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles").font(.system(size: 13)).foregroundStyle(Color.violet)
                        Text(item.button ?? ask).font(.nest(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 36).background(Color.field, in: Capsule())
                    .padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.leading, 36).padding(.bottom, 8)
                .accessibilityHint("Asks Huushold: \(ask)")
            }
        }
    }

    /// A ring to tick for tasks and routines, otherwise what kind of thing it is.
    @ViewBuilder private func mark(_ item: Briefing.Item) -> some View {
        let finished = done(item)
        if let link = item.link, link.kind == .task, let task = store.board.tasks[id: link.id] {
            TickButton(finished, label: "\(finished ? "Reopen" : "Complete") \(task.title)") {
                if finished { store.reopen(task.id) } else { store.complete(task, quietly: true) }
            }
        } else if let link = item.link, link.kind == .routine, let routine = store.board.routines[id: link.id] {
            TickButton(finished, label: "Complete \(routine.title)") { store.finishRoutine(routine) }.disabled(finished)
        } else {
            Image(systemName: icon(item)).font(.system(size: 17)).foregroundStyle(Color.muted).frame(width: 22)
                .accessibilityHidden(true)
        }
    }

    private func done(_ item: Briefing.Item) -> Bool {
        guard let link = item.link else { return false }
        switch link.kind {
        case .task: return store.board.tasks[id: link.id]?.completed != nil
        case .routine: return store.board.routines[id: link.id]?.lastDone.map { Calendar.current.isDateInToday($0) } ?? false
        default: return false
        }
    }

    private func icon(_ item: Briefing.Item) -> String {
        if item.event != nil { return "calendar" }
        guard let link = item.link else { return "lightbulb" }
        switch link.kind {
        case .list: return store.board.lists[id: link.id]?.kindIcon ?? "note.text"
        case .date: return store.board.dates[id: link.id]?.kind.icon ?? "calendar"
        case .memory: return "brain.head.profile"
        default: return "lightbulb"
        }
    }

    private func make() {
        loading?.cancel()
        note = nil
        guard let route, agreed else {
            store.briefing = BriefingMaker.local(store)
            return
        }
        if store.briefing == nil { store.briefing = BriefingMaker.local(store) }
        loading = Task {
            defer { loading = nil }
            do {
                let made = try await BriefingMaker.ai(store, route: route)
                try Task.checkCancellation()
                store.briefing = made
            } catch is CancellationError {
            } catch {
                store.briefing = BriefingMaker.local(store)
                note = String(localized: "Showing what this iPhone found. \(error.localizedDescription)")
            }
        }
    }
}
