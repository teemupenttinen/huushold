import SwiftUI

struct ChatView: View {
    @Environment(NestStore.self) private var store
    @Environment(ChatGPTAccount.self) private var account
    @Environment(OpenAIKey.self) private var apiKey
    let context: ChatContext
    @State private var personal = false
    @State private var attached = true
    @State private var draft = ""
    /// Where questions go: "local", "plan" or "key". Remembered on this device.
    @AppStorage("ask.source") private var source = "local"
    @State private var sending: Task<Void, Never>?
    @State private var partial = ""
    @State private var error: String?
    @State private var consent = false
    @State private var waiting: String?
    @State private var images: [Data] = []
    @AppStorage("ask.agentAgreed") private var agreed = false
    @State private var showAccount = false
    @State private var showKey = false
    @State private var height: PresentationDetent
    @FocusState private var focused: Bool

    init(context: ChatContext) {
        self.context = context
        _height = State(initialValue: context.list == nil ? .large : .fraction(0.76))
    }

    private var privateSource: Bool {
        if let id = context.list { return store.board.lists[id: id]?.personal == true }
        if let id = context.task { return store.board.tasks[id: id]?.personal == true }
        return false
    }
    private var isPrivate: Bool { personal || (attached && privateSource) }
    private var scope: AskScope {
        AskScope(board: store.board, personal: isPrivate, context: attached ? context : ChatContext())
    }
    private var messages: [ChatLine] { store.board.messages.filter { $0.personal == isPrivate } }
    private var usingPlan: Bool { source == "plan" && account.canUsePlan }
    private var usingKey: Bool { source == "key" && apiKey.isReady }
    private var usingClaude: Bool { source == "claude" && LocalClaude.enabled }
    private var remote: Bool { usingPlan || usingKey || usingClaude }
    private var prompts: [String] {
        if isPrivate { return ["Plan a surprise gift", "Create a packing list"] }
        if scope.task != nil { return ["Draft an email", "Break it into steps"] }
        if scope.list?.kind == .packing { return ["What’s left to pack?", "Make a new packing list"] }
        if scope.list?.linkedID != nil { return ["Check the schedule", "What’s left to do?"] }
        if scope.list != nil { return ["What’s left?", "Add an item"] }
        return ["What’s left today?", "Make a packing list", "Split the cleaning"]
    }

    var body: some View {
        VStack(spacing: 12) {
            SheetTop(title: "Ask Huushold")
            modeControl
            Text(isPrivate ? "Only you can see this chat" : "Visible to you and \(store.partner)")
                .font(.nest(13, .regular)).foregroundStyle(Color.muted)
            if let name = scope.list?.title ?? scope.task?.title {
                HStack(spacing: 6) {
                    Spacer()
                    Label(name, systemImage: scope.list?.kindIcon ?? "checkmark.circle")
                        .font(.nest(13, .regular)).lineLimit(1)
                    Button {
                        if privateSource { personal = true }
                        attached = false
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("Remove context")
                }
                .foregroundStyle(Color.muted)
            }
            thread
            if let error {
                Text(error).font(.nest(13)).foregroundStyle(.red)
            }
            composer
        }
        .padding(.horizontal, 24).padding(.top, 25).padding(.bottom, 8)
        .background(Color.snow.ignoresSafeArea())
        .presentationDetents(context.list == nil ? [.large] : [.fraction(0.76), .large], selection: $height)
        .onAppear {
            if draft.isEmpty { draft = context.prompt }
            if !messages.isEmpty { height = .large }
        }
        .onChange(of: focused) { if focused { height = .large } }
        .onDisappear { sending?.cancel() }
        .sheet(isPresented: $showAccount) {
            NavigationStack {
                ChatGPTConnectionView().toolbar { Button("Done") { showAccount = false } }
            }
        }
        .sheet(isPresented: $showKey) {
            NavigationStack {
                OpenAIKeyView().toolbar { Button("Done") { showKey = false } }
            }
        }
        .alert("Let \(usingClaude ? "Claude" : "OpenAI") manage your household?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                if let text = waiting { act(text) }
                waiting = nil
            }
            Button("Cancel", role: .cancel) { waiting = nil }
        } message: {
            Text(
                "Each question sends this chat’s tasks, lists, routines, areas and memory to \(usingClaude ? "Claude" : "OpenAI"). Huushold then adds, changes, completes and deletes things for you right away, and shows every change under its reply with Undo."
            )
        }
    }

    private var modeControl: some View {
        HStack(spacing: 4) {
            ForEach([false, true], id: \.self) { value in
                let selected = isPrivate == value
                Button {
                    if value != isPrivate {
                        personal = value
                        draft = ""
                        error = nil
                        partial = ""
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: value ? "lock" : "person.2").font(.system(size: 13))
                        Text(value ? "Private" : "Household").font(.nest(15, selected ? .medium : .regular))
                    }
                    .foregroundStyle(selected ? Color.ink : .muted)
                    .frame(maxWidth: .infinity, minHeight: 40).background(selected ? Color.raised : .clear, in: Capsule())
                }
                .disabled(sending != nil || (!value && privateSource && attached))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(4).background(Color.field, in: Capsule()).buttonStyle(.plain)
    }

    private var thread: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if messages.isEmpty {
                        ForEach(prompts, id: \.self) { title in
                            Button {
                                if title == "Add an item" {
                                    draft = "Add "
                                    focused = true
                                } else {
                                    submit(title)
                                }
                            } label: {
                                Label(title, systemImage: "arrow.up.right")
                                    .font(.nest(15, .regular)).foregroundStyle(Color.ink)
                                    .padding(.horizontal, 16).frame(minHeight: 42)
                                    .overlay(Capsule().stroke(Color.hairline))
                            }
                        }
                    }
                    ForEach(messages) { line in
                        if line.assistant {
                            VStack(alignment: .leading, spacing: 10) {
                                bot
                                Text(.init(line.text)).font(.nest(16, .regular)).textSelection(.enabled)
                                if let card = line.suggestion {
                                    ReviewCard(messageID: line.id, card: card)
                                }
                                if let log = line.actions {
                                    ActionsCard(messageID: line.id, log: log)
                                }
                                if line.via != "On this iPhone" || remote {
                                    Text(line.via).font(.nest(12)).foregroundStyle(Color.muted)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            let mine = line.author == store.me
                            HStack(alignment: .bottom, spacing: 9) {
                                if mine { Spacer(minLength: 28) } else { NestAvatar(name: line.author) }
                                VStack(alignment: .leading, spacing: 5) {
                                    if !mine { Text(line.author).font(.nest(13, .medium)).foregroundStyle(Color.violet) }
                                    Text(line.text).font(.nest(15, .regular)).foregroundStyle(Color.ink)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .background(mine ? Color.field : .mist, in: RoundedRectangle(cornerRadius: 16))
                                if mine && !isPrivate { NestAvatar(name: line.author) }
                                if !mine { Spacer(minLength: 28) }
                            }
                        }
                    }
                    if sending != nil {
                        bot
                        if partial.isEmpty { ProgressView() } else { Text(partial) }
                    }
                    Color.clear.frame(height: 1).id("end")
                }.frame(maxWidth: .infinity, alignment: .leading).padding(1)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.last?.id, initial: true) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: partial) { reader.scrollTo("end", anchor: .bottom) }
        }
    }

    private var bot: some View {
        Label("Huushold", systemImage: "sparkles").font(.nest(14, .medium)).foregroundStyle(Color.violet)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack {
                Menu {
                    Button("On this iPhone") { source = "local" }
                    if account.canUsePlan {
                        Button("Use ChatGPT plan") { source = "plan" }
                    }
                    if apiKey.isReady {
                        Button("Use my OpenAI key (\(apiKey.model))") { source = "key" }
                    }
                    if LocalClaude.enabled {
                        Button("Use Claude on this Mac") { source = "claude" }
                    }
                    Divider()
                    Button(account.isConnected ? "ChatGPT account" : "Sign in with ChatGPT") { showAccount = true }
                    Button(apiKey.hasKey ? "OpenAI API key" : "Add an OpenAI API key") { showKey = true }
                } label: {
                    Label(
                        usingClaude
                            ? "Using Claude on this Mac"
                            : usingKey ? "Using \(apiKey.model)" : usingPlan ? "Using ChatGPT plan" : "On this iPhone",
                        systemImage: "chevron.down")
                }.disabled(sending != nil)
                .accessibilityIdentifier("ask.source")
                Spacer()
                if usingKey {
                    Link("Usage", destination: OpenAIKey.usageURL)
                } else if usingPlan {
                    Link("Manage usage", destination: ChatGPTAccount.usageURL)
                }
            }.font(.nest(12, .semibold)).foregroundStyle(Color.muted)
            if remote { PhotoTray(images: $images) }
            HStack(spacing: 10) {
                TextAttachmentButton(text: $draft, images: remote ? $images : nil)
                TextField(isPrivate ? "Ask privately…" : "Ask a follow-up…", text: $draft, axis: .vertical)
                    .focused($focused).lineLimit(1...4).font(.nest(15, .regular))
                    .accessibilityIdentifier("ask.message")
                if sending != nil {
                    Button {
                        sending?.cancel()
                    } label: {
                        Image(systemName: "stop.fill").frame(width: 42, height: 42)
                    }.accessibilityLabel("Stop")
                } else {
                    // Keep the microphone in the view hierarchy while text arrives.
                    // Removing it would end the dictation after the first words.
                    DictationButton(text: $draft)
                    if !draft.trimmed.isEmpty || (remote && !images.isEmpty) {
                        Button {
                            submit(draft)
                        } label: {
                            Image(systemName: "arrow.up").bold().foregroundStyle(Color.paper).frame(width: 42, height: 42)
                                .background(Color.ink, in: Circle())
                        }.accessibilityLabel("Send")
                    }
                }
            }.padding(.horizontal, 8).padding(.vertical, 6).background(Color.field, in: RoundedRectangle(cornerRadius: 28))
        }
    }

    private func submit(_ text: String) {
        guard !text.trimmed.isEmpty || (remote && !images.isEmpty), sending == nil else { return }
        focused = false
        if !remote {
            send(text)
        } else if agreed {
            act(text)
        } else {
            waiting = text
            consent = true
        }
    }

    /// OpenAI works on the board directly. Every change is listed under the reply, with Undo.
    private func act(_ text: String) {
        guard let route = OpenAIRoute.current(key: apiKey, account: account, source: source) else { return }
        height = .large
        let photos = images
        images = []
        draft = ""
        error = nil
        sending = Task {
            defer {
                sending = nil
                partial = ""
            }
            let outcome = await AskRunner.run(
                text, images: photos, personal: isPrivate, list: attached ? context.list : nil,
                task: attached ? context.task : nil, store: store, route: route
            ) { lines in partial = lines.suffix(6).map { "• " + $0 }.joined(separator: "\n") }
            if case .failed(let message) = outcome {
                // Nothing happened: give the question and photos back for a retry.
                if draft.trimmed.isEmpty { draft = text }
                if images.isEmpty { images = photos }
                self.error = message
            }
        }
    }

    private func send(_ text: String) {
        height = .large
        let local = scope
        let question = ChatLine(author: store.me, text: text.trimmed, personal: local.personal)
        store.board.messages.append(question)
        draft = ""
        error = nil
        sending = Task {
            defer {
                sending = nil
                partial = ""
            }
            do {
                let answer = await LocalAssistant.respond(question.text, scope: local)
                try Task.checkCancellation()
                guard store.board.messages[id: question.id] != nil else { return }
                store.board.messages.append(
                    ChatLine(
                        author: "Huushold", text: answer.text, personal: local.personal, assistant: true, via: answer.via,
                        suggestion: answer.suggestion))
            } catch {
                let shown = partial.components(separatedBy: "<nest>").first?.trimmed ?? ""
                if Task.isCancelled, !shown.isEmpty, store.board.messages[id: question.id] != nil {
                    // Stopped mid-answer: keep what arrived (it was already paid for).
                    store.board.messages.append(
                        ChatLine(
                            author: "Huushold", text: shown + "\n\n(Stopped.)", personal: local.personal,
                            assistant: true, via: "On this iPhone"))
                    return
                }
                // No answer: take the question back out of the chat (the shared one
                // syncs to the partner) and return it to the composer for a retry.
                store.board.messages[id: question.id] = nil
                if draft.trimmed.isEmpty { draft = question.text }
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

private struct ReviewCard: View {
    @Environment(NestStore.self) private var store
    var messageID: UUID
    let card: Suggestion
    @State private var showEdit = false
    @State private var lines = ""
    @State private var name = ""
    @State private var error: String?
    private var label: String {
        switch card.kind {
        case .tasks: "Add to Today"
        case .add: "Add to list"
        case .list: "Create list"
        case .link: "Link to day"
        case .memory: "Remember"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if card.appliedIDs.isEmpty {
                Label(card.title, systemImage: card.kind == .link ? "calendar" : "checklist")
                    .foregroundStyle(Color.violet).font(.nest(15, .bold))
                ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.nest(15))
                }
                HStack {
                    LittleButton(label, dark: true) { change() }
                    LittleButton("Edit") {
                        lines = card.lines.joined(separator: "\n")
                        name = card.title
                        showEdit = true
                    }
                    Spacer()
                    Button {
                        store.board.messages[id: messageID]?.suggestion = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Dismiss suggestion")
                }
            } else {
                HStack {
                    Label(card.kind == .link ? "Linked to schedule" : "Saved", systemImage: "checkmark.circle.fill")
                        .font(.nest(15, .bold))
                    Spacer()
                    Button("Undo") { change(undo: true) }.font(.nest(14, .semibold)).foregroundStyle(Color.violet)
                }
                Text(card.title).font(.nest(14)).foregroundStyle(Color.muted)
            }
            if let error { Text(error).font(.nest(13)).foregroundStyle(.red) }
        }.panel()
            .sheet(isPresented: $showEdit) {
                NavigationStack {
                    Form {
                        if card.kind == .list { TextField("List name", text: $name) }
                        if card.kind == .link {
                            TextField("Title", text: $lines)
                        } else {
                            TextEditor(text: $lines).frame(minHeight: 180)
                        }
                    }.navigationTitle("Review suggestion").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showEdit = false } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button(label) {
                                    showEdit = false
                                    change(edit: true)
                                }.disabled(lines.trimmed.isEmpty || name.trimmed.isEmpty)
                            }
                        }
                }
            }
    }
    func change(undo: Bool = false, edit: Bool = false) {
        do {
            var draft = card
            if edit {
                draft.lines = lines.components(separatedBy: .newlines)
                draft.title = name
            }
            try store.board.review(message: messageID, draft: draft, me: store.me, undo: undo)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

/// What the AI changed in one reply. Undo puts back everything not edited again since.
struct ActionsCard: View {
    @Environment(NestStore.self) private var store
    let messageID: UUID
    let log: AgentLog
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    log.undone == true ? "Undone" : "\(log.lines.count) change\(log.lines.count == 1 ? "" : "s")",
                    systemImage: log.undone == true ? "arrow.uturn.backward.circle" : "checkmark.circle.fill"
                )
                .font(.nest(14, .bold)).foregroundStyle(Color.violet)
                Spacer()
                if log.undone != true {
                    Button("Undo") { store.undoActions(of: messageID) }
                        .font(.nest(14, .semibold)).foregroundStyle(Color.violet)
                        .accessibilityIdentifier("ask.undo")
                }
            }
            let shown = expanded ? log.lines : Array(log.lines.prefix(6))
            ForEach(Array(shown.enumerated()), id: \.offset) { index, line in
                if let link = log.link(at: index), log.undone != true, store.exists(link) {
                    Button {
                        store.open(link)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(line).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.violet)
                        }
                        .font(.nest(14)).foregroundStyle(Color.ink).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens it")
                    .accessibilityIdentifier("ask.change.\(index)")
                } else {
                    Text(line).font(.nest(14)).strikethrough(log.undone == true)
                        .foregroundStyle(log.undone == true ? Color.muted : Color.ink)
                }
            }
            if log.lines.count > 6 && !expanded {
                Button("Show all \(log.lines.count)") { expanded = true }.font(.nest(13, .semibold))
                    .foregroundStyle(Color.violet)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.mist, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ask.actions")
    }
}
