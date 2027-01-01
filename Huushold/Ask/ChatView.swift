import SwiftUI

/// A conversation with Huushold: the Ask page in the tab bar, a sheet over what it's about, or inline on the page of a task or note.
struct ChatView: View {
    enum Style { case sheet, tab, inline }
    @Environment(NestStore.self) private var store
    /// Set on a page shown on top of a chat.
    @Environment(\.openPage) private var openPage
    @Environment(ChatGPTAccount.self) private var account
    @Environment(OpenAIKey.self) private var apiKey
    /// What the open chat is about. Changes when another chat is picked.
    @State private var context: ChatContext
    @State private var browsing = false
    /// Where questions go when no computer at home answers them: "local", "plan" or "key". Remembered on this device.
    @AppStorage("ask.source") private var source = "local"
    @State private var sending: Task<Void, Never>?
    @State private var partial = ""
    @State private var error: String?
    @State private var consent = false
    @State private var waiting: (draft: ChatDraft, question: String, text: String, images: [Data], source: String)?
    @AppStorage("ask.agentAgreed") private var openAIAgreed = false
    @State private var showAccount = false
    @State private var showKey = false
    @State private var height: PresentationDetent
    /// What was just deleted here, for Undo.
    @State private var deleted: [ChatLine] = []
    /// The chat waiting for a yes before all of it goes.
    @State private var clearing: ChatThread?
    /// The chat getting a new name.
    @State private var renaming: ChatThread?
    @State private var newName = ""
    @FocusState private var focused: Bool
    /// Opened over a list, the sheet starts lower so the list stays in view.
    private let resizable: Bool
    private let style: Style
    /// On a task's or note's own page, which does the scrolling.
    private var inline: Bool { style == .inline }
    private var isDiscussion: Bool { inline && context.task != nil }
    private let onTyping: (Bool) -> Void
    /// Inline, older messages stay folded.
    @State private var showsAll = false
    @State private var seededPrompt = false

    init(context: ChatContext, style: Style = .sheet, onTyping: @escaping (Bool) -> Void = { _ in }) {
        self.style = style
        self.onTyping = onTyping
        _context = State(initialValue: context)
        resizable = context.list != nil
        _height = State(initialValue: context.list == nil ? .large : .fraction(0.76))
    }

    private var scope: AskScope { AskScope(board: store.board, context: context) }
    private var current: ChatThread { ChatThread(list: context.list, task: context.task, topic: context.topic) }
    private var draft: ChatDraft {
        if inline, let task = context.task { return store.chatDrafts.discussion(for: task) }
        return store.chatDrafts[current]
    }
    private var messages: [ChatLine] { store.board.messages(in: current) }
    private var title: String {
        let name = store.board.title(of: current)
        guard current.isFirst && !messages.contains(where: { $0.chatName != nil }) else { return name }
        return style == .tab ? Tab.ask.name : String(localized: "Ask Huushold")
    }
    private var usingPlan: Bool { source == "plan" && account.canUsePlan }
    private var usingKey: Bool { source == "key" && apiKey.isReady }
    private var usingClaude: Bool { source == "claude" && LocalClaude.enabled }
    /// Claude on the home's computer, for as long as this iPhone hasn't chosen otherwise.
    private var usingHome: Bool { !usingClaude && HomeClaude.shared.answers }
    private var remote: Bool { usingHome || usingPlan || usingKey || usingClaude }
    private var service: String { usingHome || usingClaude ? "Claude" : "OpenAI" }
    /// Each company is allowed by itself.
    private var agreed: Bool {
        get { usingHome ? HomeClaude.shared.agreed : openAIAgreed }
        nonmutating set { if usingHome { HomeClaude.shared.agreed = newValue } else { openAIAgreed = newValue } }
    }
    private var prompts: [String] {
        if scope.task != nil { return [String(localized: "Draft an email"), String(localized: "Break it into steps")] }
        if scope.list?.kind == .packing { return [String(localized: "What’s left to pack?"), String(localized: "Make a new packing list")] }
        if scope.list?.linkedID != nil { return [String(localized: "Check the schedule"), String(localized: "What’s left to do?")] }
        if scope.list != nil { return [String(localized: "What’s left?"), String(localized: "Add an item")] }
        return [String(localized: "What’s left today?"), String(localized: "Make a packing list"), String(localized: "Split the cleaning")]
    }

    var body: some View {
        Group {
            switch style {
            case .sheet: sheet
            case .tab:
                // Nothing is drawn behind another tab, so VoiceOver can't wander into it.
                if store.tab == .ask { tabPage } else { Color.clear.allowsHitTesting(false) }
            case .inline:
                if let id = context.task {
                    if let task = store.board.tasks[id: id], !task.personal { discussion(task) }
                } else {
                    onPage
                }
            }
        }
        .opensLinksOnTop()
        .onChange(of: ObjectIdentifier(store.chatDrafts)) {
            sending?.cancel()
            waiting = nil
            consent = false
            deleted = []
            clearing = nil
            renaming = nil
            newName = ""
            error = nil
            partial = ""
        }
        .confirmationDialog(
            isDiscussion ? "Delete all AI questions and answers?" : "Delete all messages in this chat?",
            isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }), titleVisibility: .visible,
            presenting: clearing
        ) { chat in
            Button(deleteLabel(chat), role: .destructive) { delete(store.board.messages(in: chat)) }
        } message: { _ in
            Text("Messages are deleted for both of you. Tasks, notes and events made from the chat stay.")
            if isDiscussion { Text("Other messages in the discussion will stay.") }
        }
        .alert("Rename chat", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { chat in
            TextField("Name", text: $newName).accessibilityIdentifier("chat.name")
            Button("Cancel", role: .cancel) {}
            Button("Rename") { store.board.rename(chat, to: newName) }
        } message: { _ in
            Text("Leave it empty to go back to the automatic name.")
        }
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
        .alert("Let \(service) manage your household?", isPresented: $consent) {
            Button("Continue") {
                // A late attachment, dictation result or household change needs a fresh tap.
                if let waiting, waiting.draft === draft, waiting.text == draft.text, waiting.images == draft.images,
                    waiting.source == source, remote {
                    agreed = true
                    act(waiting.question, from: waiting.draft)
                }
                waiting = nil
            }
            Button("Cancel", role: .cancel) { waiting = nil }
        } message: {
            Text(
                "Each question sends this chat’s tasks, notes, routines and memory to \(service). To look something up, it also searches the web, with only the search words. Huushold then adds, changes, completes and deletes things for you right away, and shows every change under its reply with Undo."
            )
        }
    }

    /// The view around it stays loaded behind the other tabs, so an answer on its way keeps coming.
    private var tabPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            if browsing {
                ChatsList(open: open, rename: startRenaming, delete: { clearing = $0 }, back: { browsing = false })
                undoBar
            } else {
                conversation
            }
        }
        .padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 8)
        .foregroundStyle(Color.ink)
        .background(Color.snow)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            if browsing { ChatsList(open: open, rename: startRenaming, delete: { clearing = $0 }) } else { conversation }
            if browsing { undoBar }
        }
        .padding(.horizontal, 24).padding(.top, 25).padding(.bottom, 8)
        .background(Color.snow.ignoresSafeArea())
        .presentationDetents(resizable ? [.fraction(0.76), .large] : [.large], selection: $height)
        .onAppear {
            if !seededPrompt {
                seededPrompt = true
                if draft.isEmpty, current.isAvailable(in: store.board) { draft.text = context.prompt }
            }
            if !messages.isEmpty { height = .large }
        }
        .onChange(of: focused) { if focused { height = .large } }
        .onDisappear { sending?.cancel() }
    }

    /// An answer on its way keeps coming when the page is left: it lands in the chat either way.
    private var onPage: some View {
        let recent = recent(4)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles").font(.system(size: 13)).foregroundStyle(Color.violet).accessibilityHidden(true)
                Text("Ask Huushold").font(.nest(14, .medium)).foregroundStyle(Color.violet).accessibilityAddTraits(.isHeader)
                Spacer()
                chatOptions
            }
            // Under the Ask sheet, that's the chat to use: it would be here twice.
            if store.chat == nil || openPage != nil {
                earlier(messages.count - recent.count)
                ForEach(recent) { row($0) }
                working
                undoBar
                if let error { Text(error).font(.nest(13)).foregroundStyle(.red) }
                composer
            }
        }
        // The page's own content ends here: what follows is a tool for it.
        .padding(.top, 12)
        .overlay(alignment: .top) { Color.hairline.frame(height: 1) }
        // Inside a list, each button must answer only for itself.
        .buttonStyle(.borderless)
        .onChange(of: focused) { onTyping(focused) }
        .accessibilityElement(children: .contain).accessibilityIdentifier("chat.inline")
    }

    private func deleteLabel(_ thread: ChatThread) -> String {
        isDiscussion ? String(localized: "Delete AI messages") : thread.deleteLabel
    }

    private var chatOptions: some View {
        Menu {
            if current.canRename, !messages.isEmpty { Button("Rename chat", systemImage: "pencil") { startRenaming(current) } }
            answersFrom
            if !messages.isEmpty {
                Button(deleteLabel(current), systemImage: "trash", role: .destructive) { clearing = current }
            }
        } label: {
            dots.frame(width: 44, height: 32, alignment: .trailing)
        }
        .disabled(sending != nil).accessibilityLabel("Chat options").accessibilityIdentifier("ask.options")
    }

    /// Which AI answers, and its account.
    private var answersFrom: some View {
        Menu {
            // What's really used: a choice that's no longer set up falls back to this iPhone.
            Picker("Answers from", selection: Binding(get: { usingHome ? "home" : remote ? source : "local" }, set: { choose($0) })) {
                if HomeClaude.shared.bridge != nil { Text("Claude at home").tag("home") }
                Text("This iPhone").tag("local")
                if account.canUsePlan { Text("ChatGPT plan").tag("plan") }
                if apiKey.isReady { Text("My OpenAI key (\(apiKey.model))").tag("key") }
                if LocalClaude.enabled { Text("Claude on this Mac").tag("claude") }
            }
            Divider()
            Button(account.isConnected ? "ChatGPT account" : "Sign in with ChatGPT") { showAccount = true }
            Button(apiKey.hasKey ? "OpenAI API key" : "Add an OpenAI API key") { showKey = true }
            if usingHome {
                EmptyView()
            } else if usingKey {
                Link("Usage", destination: OpenAIKey.usageURL)
            } else if usingPlan {
                Link("Manage usage", destination: ChatGPTAccount.usageURL)
            }
        } label: {
            Label("Answers from", systemImage: "sparkles")
        }.accessibilityIdentifier("ask.source")
    }

    private func choose(_ answerer: String) {
        HomeClaude.shared.used = answerer == "home" || HomeClaude.shared.bridge == nil
        if answerer != "home" { source = answerer } else if source == "claude" { source = "local" }
    }

    private func recent(_ count: Int) -> [ChatLine] { showsAll ? messages : Array(messages.suffix(count)) }

    @ViewBuilder private func earlier(_ count: Int) -> some View {
        if count > 0 {
            Button("Show \(count) earlier") { showsAll = true }
                .font(.nest(14, .medium)).foregroundStyle(Color.violet).frame(minHeight: 36)
                .accessibilityIdentifier("chat.earlier")
        }
    }

    @ViewBuilder private var working: some View {
        if sending != nil {
            bot
            if partial.isEmpty { ProgressView() } else { Text(partial) }
        }
    }

    private func open(_ thread: ChatThread) {
        guard sending == nil, !consent, thread.isAvailable(in: store.board) else { return }
        context = ChatContext(list: thread.list, task: thread.task, topic: thread.topic)
        error = nil
        partial = ""
        deleted = []
        showsAll = false
        browsing = false
    }

    private func startRenaming(_ chat: ChatThread) {
        newName = store.board.title(of: chat)
        renaming = chat
    }

    private func delete(_ lines: [ChatLine]) {
        withAnimation { store.board.remove(lines) }
        deleted = lines
    }

    /// Copy and delete, for one message.
    @ViewBuilder private func options(_ line: ChatLine) -> some View {
        let pair = store.board.exchange(of: line)
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = line.text.copyableReply }
        // Not while an answer is on its way: it would arrive without its question.
        if sending == nil {
            if pair.count > 1 {
                Button("Delete question and answer", systemImage: "trash", role: .destructive) { delete(pair) }
            }
            Button(
                pair.count == 1 ? "Delete message" : line.assistant ? "Delete only the answer" : "Delete only the question",
                systemImage: "trash", role: .destructive
            ) { delete([line]) }
        }
    }

    @ViewBuilder private var undoBar: some View {
        if !deleted.isEmpty {
            HStack {
                Text(deleted.count == 1 ? "Message deleted" : "\(deleted.count) messages deleted").foregroundStyle(Color.muted)
                Spacer()
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    withAnimation { store.board.putBack(deleted) }
                    deleted = []
                }.foregroundStyle(Color.violet).accessibilityIdentifier("ask.undoDelete")
            }
            .font(.nest(14, .semibold)).frame(minHeight: 36)
        }
    }

    private func browse() {
        focused = false
        height = .large
        browsing = true
    }

    private func newChatButton(size: CGFloat, height: CGFloat) -> some View {
        Button {
            open(.new())
            focused = true
        } label: {
            Image(systemName: "plus.bubble").font(.system(size: size)).foregroundStyle(Color.muted)
                .frame(width: 44, height: height, alignment: .trailing).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(sending != nil)
        .accessibilityLabel("New chat").accessibilityIdentifier("ask.new")
    }

    /// The other tabs' large title, with the chat's controls beside it.
    private var tabHeader: some View {
        PageHeader(title) {
            HStack(spacing: 0) {
                chatOptions
                if !messages.isEmpty || !draft.isEmpty { newChatButton(size: 19, height: 40) }
                Button(action: browse) {
                    Text("Chats").font(.nest(15, .medium)).foregroundStyle(Color.violet)
                        .fixedSize().padding(.leading, 14)
                        .frame(minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(sending != nil)
                .accessibilityLabel("Chats").accessibilityIdentifier("ask.chats")
            }
        }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 12) {
            if style == .tab { tabHeader } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Button(action: browse) {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.left").font(.system(size: 12, weight: .medium))
                                Text("Chats").font(.nest(15, .medium))
                            }
                            .foregroundStyle(Color.muted).frame(minHeight: 32).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(sending != nil).accessibilityIdentifier("ask.chats")
                        Spacer()
                        chatOptions
                        if !messages.isEmpty || !draft.isEmpty { newChatButton(size: 17, height: 32) }
                    }
                    SheetTop(title: "\(title)")
                }
            }
            thread
            undoBar
            if let error {
                Text(error).font(.nest(13)).foregroundStyle(.red)
            }
            composer
        }
    }

    private var thread: some View {
        ScrollViewReader { reader in
            ScrollView {
                // Not lazy: with rows of very different heights, estimating them could lay out forever
                // while the keyboard opened. Older messages wait behind a button instead.
                let recent = recent(30)
                VStack(alignment: .leading, spacing: 16) {
                    earlier(messages.count - recent.count)
                    let entry = draft
                    if messages.isEmpty && entry.isEmpty && current.isAvailable(in: store.board) {
                        ForEach(prompts, id: \.self) { title in
                            Button {
                                guard entry === draft, entry.isEmpty else { return }
                                if title == String(localized: "Add an item") {
                                    entry.text = String(localized: "ask.add", defaultValue: "Add ")
                                    focused = true
                                } else {
                                    submit(title, from: entry)
                                }
                            } label: {
                                Text(title).font(.nest(16, .regular)).foregroundStyle(Color.ink)
                                    .padding(.horizontal, 16).frame(minHeight: 44)
                                    .background(Color.field, in: Capsule())
                            }
                        }
                    }
                    ForEach(recent) { row($0) }
                    working
                    Color.clear.frame(height: 1).id("end")
                }.frame(maxWidth: .infinity, alignment: .leading).padding(1)
            }
            .scrollDismissesKeyboard(.interactively)
            // With a hardware keyboard there is nothing to pull down, so a tap beside the field ends typing too.
            .contentShape(Rectangle())
            .onTapGesture { focused = false }
            .onChange(of: messages.last?.id, initial: true) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: partial) { reader.scrollTo("end", anchor: .bottom) }
        }
    }

    @ViewBuilder private func row(_ line: ChatLine) -> some View {
        if line.assistant {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    bot
                    if isDiscussion {
                        Text(line.created, format: .relative(presentation: .named))
                            .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                    }
                    Spacer()
                    Menu { options(line) } label: {
                        dots.frame(width: 44, height: 28, alignment: .trailing)
                    }
                    .accessibilityLabel("Answer options").accessibilityIdentifier("reply.options")
                }
                ReplyText(text: line.text, line: line)
                    .padding(.leading, isDiscussion ? 38 : 0)
                // With a computer at home it isn't always the same one who answers.
                if HomeClaude.shared.bridge != nil, !line.via.isEmpty {
                    Text(line.via).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                        .padding(.leading, isDiscussion ? 38 : 0).accessibilityIdentifier("reply.via")
                }
                if let card = line.suggestion {
                    ReviewCard(messageID: line.id, card: card)
                }
                if let log = line.actions {
                    ActionsCard(messageID: line.id, log: log)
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
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16))
                .contextMenu { options(line) }
                if !mine { Spacer(minLength: 28) }
            }
        }
    }

    private var dots: some View {
        Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.muted)
            .contentShape(Rectangle())
    }

    private var bot: some View {
        HStack(spacing: isDiscussion ? 12 : 6) {
            Image(systemName: "sparkles").font(.system(size: isDiscussion ? 18 : 14))
                .frame(width: isDiscussion ? 26 : nil).accessibilityHidden(true)
            Text(isDiscussion ? "Huushold · AI" : "Huushold")
        }.font(.nest(14, .medium)).foregroundStyle(Color.violet)
    }

    private var placeholder: String {
        if inline, messages.isEmpty { return context.task == nil ? String(localized: "Ask about this note…") : String(localized: "Ask about this task…") }
        return messages.isEmpty ? String(localized: "Ask Huushold") : String(localized: "Ask a follow-up…")
    }

    private var composer: some View {
        @Bindable var entry = draft
        return VStack(alignment: .leading, spacing: 7) {
            if !entry.images.isEmpty { PhotoTray(images: $entry.images) }
            HStack(spacing: 10) {
                TextAttachmentButton(text: $entry.text, images: remote ? $entry.images : nil)
                TextField(placeholder, text: $entry.text, axis: .vertical)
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
                    DictationButton(text: $entry.text)
                    if !entry.isEmpty {
                        Button {
                            submit(entry.text, from: entry)
                        } label: {
                            Text("Ask").font(.nest(15, .semibold)).foregroundStyle(Color.violet)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .disabled(!remote && !entry.images.isEmpty)
                        .accessibilityLabel("Send")
                    }
                }
            }.padding(.horizontal, 8).padding(.vertical, 6).background(Color.field, in: RoundedRectangle(cornerRadius: 28))
        }
        .disabled(!current.isAvailable(in: store.board))
        // Stop listening and give the keyboard and attachment controls a fresh identity.
        .id(ObjectIdentifier(entry))
    }

    private func submit(_ text: String, from entry: ChatDraft) {
        guard entry === draft, current.isAvailable(in: store.board), sending == nil, !consent,
            !text.trimmed.isEmpty || !entry.images.isEmpty,
            remote || entry.images.isEmpty else { return }
        focused = false
        deleted = []
        if !remote {
            send(text, from: entry)
        } else if agreed {
            act(text, from: entry)
        } else {
            waiting = (entry, text, entry.text, entry.images, source)
            consent = true
        }
    }

    /// OpenAI works on the board directly. Every change is listed under the reply, with Undo.
    private func act(_ text: String, from entry: ChatDraft) {
        guard entry === draft, current.isAvailable(in: store.board), let route = OpenAIRoute.current(key: apiKey, account: account, source: source) else { return }
        height = .large
        let thread = entry.thread
        let photos = entry.images
        entry.clear()
        error = nil
        sending = Task {
            defer {
                sending = nil
                partial = ""
            }
            guard !Task.isCancelled, entry === draft else {
                entry.retry(text, photos: photos, discussion: isDiscussion)
                return
            }
            let outcome = await AskRunner.run(
                text, images: photos, list: thread.list, task: thread.task, topic: thread.topic,
                store: store, route: route
            ) { lines in
                if entry === draft { partial = lines.suffix(6).map { "• " + $0 }.joined(separator: "\n") }
            }
            if case .failed(let message) = outcome {
                entry.retry(text, photos: photos, discussion: isDiscussion)
                if entry === draft { self.error = message }
            }
        }
    }

    private func send(_ text: String, from entry: ChatDraft) {
        height = .large
        let local = scope
        let question = ChatLine(author: store.me, text: text.trimmed, listID: context.list,
            taskID: context.task, topic: context.topic)
        store.board.messages.append(question)
        entry.clear()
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
                        author: "Huushold", text: answer.text, assistant: true, via: answer.via,
                        suggestion: answer.suggestion, listID: question.listID, taskID: question.taskID, topic: question.topic,
                        replyTo: question.id))
            } catch {
                let shown = partial.components(separatedBy: "<nest>").first?.trimmed ?? ""
                if Task.isCancelled, !shown.isEmpty, store.board.messages[id: question.id] != nil {
                    // Stopped mid-answer: keep what arrived (it was already paid for).
                    store.board.messages.append(
                        ChatLine(
                            author: String(localized: "Huushold"), text: shown + String(localized: "\n\n(Stopped.)"),
                            assistant: true, via: String(localized: "On this iPhone"), listID: question.listID, taskID: question.taskID,
                            topic: question.topic, replyTo: question.id))
                    return
                }
                // No answer. Return the question to the original composer for a retry.
                store.board.messages[id: question.id] = nil
                entry.retry(question.text, discussion: isDiscussion)
                if !Task.isCancelled && entry === draft { self.error = error.localizedDescription }
            }
        }
    }
}

private extension ChatView {
    func discussion(_ task: NestTask) -> some View {
        let items = store.board.discussion(for: task)
        let visible = items.suffix(showsAll ? items.count : 8)
        return VStack(alignment: .leading, spacing: 15) {
            NestHeading("Discussion") { chatOptions }
            earlier(items.count - visible.count)
            ForEach(visible) { item in
                switch item {
                case .comment(let comment):
                    CommentRow(comment: comment, mine: comment.author == store.me) {
                        store.board.tasks[id: task.id]?.comments?[id: comment.id] = nil
                    }
                case .chat(let line):
                    if line.assistant {
                        row(line)
                    } else {
                        MessageText(author: line.author, created: line.created, text: line.text, question: true)
                            .contextMenu { options(line) }
                    }
                }
            }
            working
            undoBar
            if let error { Text(error).font(.nest(13)).foregroundStyle(.red) }
            discussionComposer(task)
                .id("discussion.field")
        }
        .buttonStyle(.borderless)
        .onChange(of: focused) { onTyping(focused) }
        .onChange(of: items.last?.id) { _, new in
            if new != nil && (focused || sending != nil) { onTyping(true) }
        }
        .onChange(of: sending != nil) { if sending == nil { onTyping(true) } }
        .accessibilityElement(children: .contain).accessibilityIdentifier("task.discussion")
    }

    func discussionComposer(_ task: NestTask) -> some View {
        @Bindable var entry = draft
        let message = TaskDiscussionDraft(entry.text, invited: entry.invited)
        let asking = message.asksHuushold
        let prompt: LocalizedStringKey = asking ? "Ask about this task…" : "Write a message…"
        return VStack(alignment: .leading, spacing: 8) {
            if !entry.images.isEmpty { PhotoTray(images: $entry.images) }
            VStack(alignment: .leading, spacing: 2) {
                TextField(prompt, text: $entry.text, prompt: Text(prompt).foregroundStyle(Color.muted), axis: .vertical)
                    .focused($focused).lineLimit(1...5).font(.nest(16, .regular))
                    .padding(.top, 12).padding(.trailing, 10)
                    .disabled(sending != nil).accessibilityIdentifier("task.comment")
                HStack(spacing: 5) {
                    invitation(message, entry: entry)
                    Spacer(minLength: 0)
                    if let sending {
                        Button("Stop", systemImage: "stop.fill") { sending.cancel() }
                            .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    } else {
                        if asking {
                            TextAttachmentButton(text: $entry.text, images: remote ? discussionImages(entry) : nil)
                        }
                        DictationButton(text: $entry.text)
                        if !message.body.isEmpty || !entry.images.isEmpty {
                            Button {
                                post(message, on: task.id, from: entry)
                            } label: {
                                Text(asking ? "Ask" : "Send").font(.nest(15, .semibold))
                                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }
                            .padding(.trailing, 7)
                            .disabled(!entry.images.isEmpty && (!remote || !asking))
                            .accessibilityLabel(asking ? "Ask" : "Send message")
                            .accessibilityIdentifier("task.discussion.send")
                        }
                    }
                }
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.bottom, 3)
            .background(Color.field, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .id(ObjectIdentifier(entry))
        .onChange(of: asking) { if focused { onTyping(true) } }
    }

    /// A photo picker can finish after the invitation has been withdrawn.
    func discussionImages(_ entry: ChatDraft) -> Binding<[Data]> {
        Binding(get: { entry.images }, set: { photos in
            guard sending == nil, TaskDiscussionDraft(entry.text, invited: entry.invited).asksHuushold else { return }
            entry.images = photos
        })
    }

    func invitation(_ message: TaskDiscussionDraft, entry: ChatDraft) -> some View {
        Button {
            if message.asksHuushold {
                entry.invited = false
                entry.text = message.body
                entry.images = []
            } else {
                entry.invited = true
            }
            focused = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                if message.asksHuushold {
                    Text(verbatim: "@Huushold")
                    Image(systemName: "xmark").font(.system(size: 11, weight: .medium))
                } else {
                    Text("Ask Huushold")
                }
            }
            .font(.nest(14, .medium)).foregroundStyle(Color.violet)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(sending != nil)
        .accessibilityLabel(message.asksHuushold ? "Remove Huushold mention" : "Ask Huushold")
        .accessibilityIdentifier("task.discussion.invite")
    }

    func post(_ message: TaskDiscussionDraft, on id: UUID, from entry: ChatDraft) {
        guard entry === draft, sending == nil, let task = store.board.tasks[id: id], !task.personal else { return }
        if message.asksHuushold {
            submit(message.body, from: entry)
        } else {
            guard !message.body.isEmpty, entry.images.isEmpty else { return }
            let comment = TaskComment(author: store.me, text: message.body)
            store.board.tasks[id: id]?.comments = (task.comments ?? []) + [comment]
            entry.clear()
            error = nil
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
        case .tasks: String(localized: "Add to Tasks")
        case .add: String(localized: "Add to note")
        case .list: String(localized: "Create note")
        case .link: String(localized: "Link to day")
        case .memory: String(localized: "Remember")
        case .steps: card.lines.count == 1 ? String(localized: "Add step") : String(localized: "Add \(card.lines.count) steps")
        case .due: String(localized: "Set a due date")
        case .routine: String(localized: "Add routine")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if card.appliedIDs.isEmpty {
                Label(card.title, systemImage: card.kind == .link || card.kind == .due ? "calendar" : "checklist")
                    .foregroundStyle(Color.violet).font(.nest(15, .bold))
                if card.kind == .due, let due = card.due {
                    Text(due, format: .dateTime.weekday().day().month().year().hour().minute()).font(.nest(15))
                } else {
                    ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.nest(15))
                    }
                }
                HStack {
                    LittleButton("\(label)", dark: true) { change() }
                        .accessibilityIdentifier("ask.review.apply")
                    if card.kind != .due {
                        LittleButton("Edit") {
                            lines = card.lines.joined(separator: "\n")
                            name = card.title
                            showEdit = true
                        }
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
                        if card.kind == .list { TextField("Note name", text: $name) }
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
    @Environment(\.openLink) private var openLink
    let messageID: UUID
    let log: AgentLog
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    log.undone == true ? "Undone" : log.lines.count == 1 ? "1 change" : "\(log.lines.count) changes",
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
                        openLink?(.record(link))
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(line).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.faint)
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
