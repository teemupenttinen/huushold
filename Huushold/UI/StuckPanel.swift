import SwiftUI

/// "I'm stuck": say what's in the way, and get help with just that. Without the AI it asks for a first small thing.
struct StuckPanel: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    let task: NestTask
    let step: WorkStep?
    var typing: FocusState<Bool>.Binding
    let close: () -> Void
    @State private var reason: StuckHelp.Reason?
    @State private var answer: StuckHelp.Answer?
    @State private var draft = ""
    @State private var query: String?
    @State private var asking: Task<Void, Never>?
    @State private var problem: String?
    /// Waiting for the person to agree to use OpenAI.
    @State private var consent: StuckHelp.Reason?
    @State private var copied = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var helped: Bool { route != nil || StuckHelp.isSample }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let reason {
                if reason == .big { FirstThingField(task: task, prompt: "What’s the very first thing to do?", example: "For example, open the laptop", typing: typing, close: close) }
                if asking != nil {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(query.map { String(localized: "Searching the web: \($0)") } ?? reason.working).font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    }
                }
                if let answer { show(answer) }
                if let problem { Text(problem).font(.nest(14, .regular)).foregroundStyle(Color.muted) }
                LittleButton(helped ? "Something else is in the way" : "Never mind") { helped ? reset() : close() }
            } else {
                Text("What’s in the way?").font(.nest(16, .medium))
                VStack(spacing: 0) {
                    ForEach(StuckHelp.Reason.allCases, id: \.self) { item in
                        ActionLink(item.title, icon: item.icon) { choose(item) }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                LittleButton("Never mind", action: close)
            }
        }
        // Without the AI there's only one way to help, so there's nothing to choose.
        .onAppear { if !helped { choose(.big) } }
        .onDisappear { asking?.cancel() }
        .alert("Let OpenAI help with this?", isPresented: Binding(get: { consent != nil }, set: { if !$0 { consent = nil } }), presenting: consent) { item in
            Button("Continue") {
                agreed = true
                choose(item)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Huushold sends this task and your household’s memory to OpenAI. Agreeing also lets Ask Huushold use your tasks, notes and routines.")
        }
    }

    // MARK: Answers

    @ViewBuilder private func show(_ answer: StuckHelp.Answer) -> some View {
        switch answer {
        case .steps(let steps):
            VStack(alignment: .leading, spacing: 10) {
                Label("Or do it like this", systemImage: "sparkles").font(.nest(14, .medium)).foregroundStyle(Color.violet)
                ForEach(Array(steps.enumerated()), id: \.offset) { number, text in
                    Text("\(number + 1). \(text)").font(.nest(16, .regular)).fixedSize(horizontal: false, vertical: true)
                }
                LittleButton("Use these steps", dark: true) {
                    store.board.tasks[id: task.id]?.split(step?.id, into: steps, for: store.me)
                    close()
                }
            }
        case .draft:
            TextField("Message", text: $draft, axis: .vertical).font(.nest(16, .regular)).focused(typing)
                .padding(16).background(Color.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityIdentifier("stuck.draft")
            HStack(spacing: 8) {
                ShareLink(item: draft) {
                    Text("Send it").font(.nest(14, .medium)).padding(.horizontal, 16).frame(minHeight: 38)
                        .foregroundStyle(Color.paper).background(Color.ink, in: Capsule())
                }.buttonStyle(.plain)
                LittleButton(copied ? "Copied" : "Copy") {
                    UIPasteboard.general.string = draft
                    copied = true
                }
            }
        case .found(let text, let links):
            if !text.isEmpty { Text(text).font(.nest(16, .regular)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            ForEach(links) { link in
                let saved = store.board.tasks[id: task.id]?.links?.contains { $0.id == link.id } == true
                WebCard(link: link) {
                    Button { store.board.save(link, task: task.id) } label: { CardIcon(saved ? "bookmark.fill" : "bookmark") }
                        .buttonStyle(.plain).disabled(saved).accessibilityLabel(saved ? "Saved to the task" : "Save \(link.title) to the task")
                }
            }
        case .options(let options):
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                VStack(alignment: .leading, spacing: 8) {
                    Text(option.title).font(.nest(17, .medium))
                    Text(option.why).font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    LittleButton("Go with this", dark: true) {
                        store.board.tasks[id: task.id]?.decide(option.title)
                        close()
                    }.accessibilityLabel("Go with \(option.title)")
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).background(Color.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: Asking

    private func choose(_ item: StuckHelp.Reason) {
        if StuckHelp.isSample {
            reason = item
            take(StuckHelp.sample(item))
            return
        }
        guard let route, agreed else {
            // The field for a first small thing works without the AI.
            if item == .big || route == nil {
                reason = .big
                typing.wrappedValue = true
            } else {
                consent = item
            }
            return
        }
        reason = item
        asking = Task {
            do {
                let found = try await StuckHelp.ask(
                    item, task: task, step: step, memories: store.board.memories, route: route, searching: { query = $0 })
                guard !Task.isCancelled else { return }
                take(found)
            } catch {
                guard !Task.isCancelled else { return }
                problem = String(localized: "That didn’t work. \(error.localizedDescription)")
            }
            asking = nil
        }
    }

    private func take(_ found: StuckHelp.Answer) {
        if case .draft(let text) = found { draft = text }
        answer = found
    }

    private func reset() {
        asking?.cancel()
        typing.wrappedValue = false
        (reason, answer, draft, query, asking, problem, copied) = (nil, nil, "", nil, nil, nil, false)
    }
}

/// One small thing to do first, or next, typed by the person.
struct FirstThingField: View {
    @Environment(NestStore.self) private var store
    let task: NestTask
    let prompt: LocalizedStringKey
    let example: LocalizedStringKey
    var typing: FocusState<Bool>.Binding
    let close: () -> Void
    @State private var draft = ""

    var body: some View {
        Text(prompt).font(.nest(16, .medium))
        HStack(spacing: 10) {
            TextField(example, text: $draft)
                .font(.nest(16, .regular)).focused(typing).submitLabel(.done).onSubmit(use)
                .accessibilityIdentifier("one.first")
            if !draft.trimmed.isEmpty {
                Button("Use this", systemImage: "arrow.up.circle.fill", action: use)
                    .labelStyle(.iconOnly).font(.system(size: 26)).foregroundStyle(Color.violet)
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 48)
        .background(Color.field, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func use() {
        guard !draft.trimmed.isEmpty else { return }
        store.board.tasks[id: task.id]?.begin(with: draft, for: store.me)
        typing.wrappedValue = false
        close()
    }
}
