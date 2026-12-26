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
    @State private var personal = false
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
    private let onTyping: (Bool) -> Void
    /// Inline, older messages stay folded and the finer controls wait until the field is used.
    @State private var showsAll = false
    @State private var engaged = false

    init(context: ChatContext, style: Style = .sheet, onTyping: @escaping (Bool) -> Void = { _ in }) {
        self.style = style
        self.onTyping = onTyping
        _context = State(initialValue: context)
        resizable = context.list != nil
        _height = State(initialValue: context.list == nil ? .large : .fraction(0.76))
    }

    private var privateSource: Bool {
        if let id = context.list { return store.board.lists[id: id]?.personal == true }
        if let id = context.task { return store.board.tasks[id: id]?.personal == true }
        return false
    }
    private var isPrivate: Bool { personal || privateSource }
    private var scope: AskScope {
        AskScope(board: store.board, personal: isPrivate, context: context)
    }
    private var current: ChatThread { ChatThread(personal: isPrivate, list: context.list, task: context.task, topic: context.topic) }
    private var messages: [ChatLine] { store.board.messages(in: current) }
    private var title: String {
        let name = store.board.title(of: current)
        guard current.isFirst && !messages.contains(where: { $0.chatName != nil }) else { return name }
        return style == .tab ? Tab.ask.name : String(localized: "Ask Huushold")
    }
    private var usingPlan: Bool { source == "plan" && account.canUsePlan }
    private var usingKey: Bool { source == "key" && apiKey.isReady }
    private var usingClaude: Bool { source == "claude" && LocalClaude.enabled }
    private var remote: Bool { usingPlan || usingKey || usingClaude }
    private var prompts: [String] {
        if isPrivate && scope.list == nil && scope.task == nil {
            return [String(localized: "Plan a surprise gift"), String(localized: "Create a packing list")]
        }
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
            case .inline: onPage
            }
        }
        .opensLinksOnTop()
        .confirmationDialog(
            "Delete all messages in this chat?",
            isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }), titleVisibility: .visible,
            presenting: clearing
        ) { chat in
            Button(chat.deleteLabel, role: .destructive) { delete(store.board.messages(in: chat)) }
        } message: { chat in
            Text("\(chat.personal ? "" : "They disappear for you and \(store.partner). ")Tasks, notes and events made from the chat stay.")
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
        .alert("Let \(usingClaude ? "Claude" : "OpenAI") manage your household?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                if let text = waiting { act(text) }
                waiting = nil
            }
            Button("Cancel", role: .cancel) { waiting = nil }
        } message: {
            Text(
                "Each question sends this chat’s tasks, notes, routines and memory to \(usingClaude ? "Claude" : "OpenAI"). To look something up, it also searches the web, with only the search words. Huushold then adds, changes, completes and deletes things for you right away, and shows every change under its reply with Undo."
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
            if draft.isEmpty { draft = context.prompt }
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
                Text("Ask Huushold").font(.nest(14, .medium)).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Picker("Who sees this chat", selection: $personal) {
                        Label("Shared with \(store.partner)", systemImage: "person.2").tag(false)
                        Label("Only you", systemImage: "lock").tag(true)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isPrivate ? "lock" : "person.2").font(.system(size: 11))
                        Text(isPrivate ? "Only you" : "Shared")
                        if !privateSource { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)) }
                    }
                    .font(.nest(13, .regular)).foregroundStyle(Color.muted).frame(minHeight: 40).contentShape(Rectangle())
                }
                .disabled(privateSource || sending != nil)
                .accessibilityLabel(isPrivate ? "Only you can see this chat" : "Visible to you and \(store.partner)")
                .accessibilityIdentifier("chat.audience")
                chatOptions
            }
            // Under the Ask sheet, that's the chat to use: it would be here twice.
            if store.chat == nil || openPage != nil {
            earlier(than: recent)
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
        .onAppear {
            // Continue the private chat when that's the only one there is.
            if messages.isEmpty, !store.board.messages(in: ChatThread(personal: true, list: context.list, task: context.task)).isEmpty {
                personal = true
            }
        }
        .onChange(of: personal) {
            deleted = []
            error = nil
            showsAll = false
        }
        .onChange(of: focused) {
            if focused { engaged = true }
            onTyping(focused)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("chat.inline")
    }

    private var chatOptions: some View {
        Menu {
            if current.canRename, !messages.isEmpty { Button("Rename chat", systemImage: "pencil") { startRenaming(current) } }
            answersFrom
            if !messages.isEmpty {
                Button(current.deleteLabel, systemImage: "trash", role: .destructive) { clearing = current }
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
            Picker("Answers from", selection: Binding(get: { remote ? source : "local" }, set: { source = $0 })) {
                Text("This iPhone").tag("local")
                if account.canUsePlan { Text("ChatGPT plan").tag("plan") }
                if apiKey.isReady { Text("My OpenAI key (\(apiKey.model))").tag("key") }
                if LocalClaude.enabled { Text("Claude on this Mac").tag("claude") }
            }
            Divider()
            Button(account.isConnected ? "ChatGPT account" : "Sign in with ChatGPT") { showAccount = true }
            Button(apiKey.hasKey ? "OpenAI API key" : "Add an OpenAI API key") { showKey = true }
            if usingKey {
                Link("Usage", destination: OpenAIKey.usageURL)
            } else if usingPlan {
                Link("Manage usage", destination: ChatGPTAccount.usageURL)
            }
        } label: {
            Label("Answers from", systemImage: "sparkles")
        }.accessibilityIdentifier("ask.source")
    }

    private func recent(_ count: Int) -> [ChatLine] { showsAll ? messages : Array(messages.suffix(count)) }

    @ViewBuilder private func earlier(than recent: [ChatLine]) -> some View {
        if recent.count < messages.count {
            Button("Show \(messages.count - recent.count) earlier") { showsAll = true }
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
        context = ChatContext(list: thread.list, task: thread.task, topic: thread.topic)
        personal = thread.personal
        draft = ""
        images = []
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
            open(.new(personal: isPrivate))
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
                if !messages.isEmpty { newChatButton(size: 19, height: 40) }
                Button(action: browse) {
                    Image(systemName: "list.bullet").font(.system(size: 19)).foregroundStyle(Color.muted)
                        .frame(width: 44, height: 40, alignment: .trailing).contentShape(Rectangle())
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
                    if !messages.isEmpty { newChatButton(size: 17, height: 32) }
                }
                SheetTop(title: "\(title)")
            }
            }
            VStack(alignment: .leading, spacing: 0) {
                modeControl
                Text(isPrivate ? "Only you can see this chat" : "Visible to you and \(store.partner)")
                    .font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
            thread
            undoBar
            if let error {
                Text(error).font(.nest(13)).foregroundStyle(.red)
            }
            composer
        }
    }

    private var modeControl: some View {
        Segments(
            options: [(false, "\(Scope.household)"), (true, "Private")], selected: isPrivate,
            enabled: { value in sending == nil && (value || !privateSource) }
        ) { value in
            guard value != isPrivate else { return }
            personal = value
            deleted = []
            showsAll = false
            draft = ""
            error = nil
            partial = ""
        }
    }

    private var thread: some View {
        ScrollViewReader { reader in
            ScrollView {
                // Not lazy: with rows of very different heights, estimating them could lay out forever
                // while the keyboard opened. Older messages wait behind a button instead.
                let recent = recent(30)
                VStack(alignment: .leading, spacing: 16) {
                    earlier(than: recent)
                    if messages.isEmpty {
                        ForEach(prompts, id: \.self) { title in
                            Button {
                                if title == String(localized: "Add an item") {
                                    draft = String(localized: "ask.add", defaultValue: "Add ")
                                    focused = true
                                } else {
                                    submit(title)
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
                    Spacer()
                    Menu { options(line) } label: {
                        dots.frame(width: 44, height: 28, alignment: .trailing)
                    }
                    .accessibilityLabel("Answer options").accessibilityIdentifier("reply.options")
                }
                ReplyText(text: line.text, line: line)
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
        Label("Huushold", systemImage: "sparkles").font(.nest(14, .medium)).foregroundStyle(Color.violet)
    }

    private var placeholder: String {
        if inline, messages.isEmpty { return context.task == nil ? String(localized: "Ask about this note…") : String(localized: "Ask about this task…") }
        return isPrivate ? String(localized: "Ask privately…") : String(localized: "Ask a follow-up…")
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if remote, !inline || engaged { PhotoTray(images: $images) }
            HStack(spacing: 10) {
                TextAttachmentButton(text: $draft, images: remote ? $images : nil)
                TextField(placeholder, text: $draft, axis: .vertical)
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
        deleted = []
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
                text, images: photos, personal: isPrivate, list: context.list, task: context.task, topic: context.topic,
                store: store, route: route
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
        let question = ChatLine(author: store.me, text: text.trimmed, personal: local.personal, listID: context.list,
            taskID: context.task, topic: context.topic)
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
                        suggestion: answer.suggestion, listID: question.listID, taskID: question.taskID, topic: question.topic,
                        replyTo: question.id))
            } catch {
                let shown = partial.components(separatedBy: "<nest>").first?.trimmed ?? ""
                if Task.isCancelled, !shown.isEmpty, store.board.messages[id: question.id] != nil {
                    // Stopped mid-answer: keep what arrived (it was already paid for).
                    store.board.messages.append(
                        ChatLine(
                            author: String(localized: "Huushold"), text: shown + String(localized: "\n\n(Stopped.)"), personal: local.personal,
                            assistant: true, via: String(localized: "On this iPhone"), listID: question.listID, taskID: question.taskID,
                            topic: question.topic, replyTo: question.id))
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
        case .tasks: String(localized: "Add to Tasks")
        case .add: String(localized: "Add to note")
        case .list: String(localized: "Create note")
        case .link: String(localized: "Link to day")
        case .memory: String(localized: "Remember")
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
                    LittleButton("\(label)", dark: true) { change() }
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
