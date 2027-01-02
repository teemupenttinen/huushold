import SwiftUI
import UIKit

/// Messages written together.
struct LettersView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.openPage) private var openPage

    var body: some View {
        let letters = store.board.letters.filter { !$0.isBlank }
        let open = letters.filter { $0.sent == nil }
        let sent = letters.filter { $0.sent != nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Messages together").font(.page).tracking(-0.9)
                    Text("Think out loud here. Either of you can edit and send.")
                        .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
                VStack(spacing: 0) {
                    ForEach(open) { row($0) }
                    AddRow("New message") {
                        let id = store.makeLetter()
                        if let openPage { openPage(.letter(id)) } else { store.path.append(.letter(id)) }
                    }.accessibilityIdentifier("message.add")
                }
                if !sent.isEmpty {
                    VStack(spacing: 0) {
                        NestHeading("Sent messages") { EmptyView() }
                        ForEach(sent) { row($0) }
                    }
                }
            }.page()
        }
    }

    private func row(_ letter: Letter) -> some View {
        let to = letter.to.trimmed, about = letter.about.trimmed
        let detail = [letter.standing(me: store.me, partner: store.partner), to.isEmpty ? "" : about].filter { !$0.isEmpty }.joined(separator: " · ")
        return NavigationLink(value: Route.letter(letter.id)) {
            HStack(spacing: 12) {
                RowText(title: to.isEmpty ? letter.name : to, detail: detail, owner: letter.sentBy ?? letter.editedBy ?? letter.by)
                if letter.look == store.me, letter.sent == nil {
                    Circle().fill(Color.violet).frame(width: 9, height: 9).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain).accessibilityIdentifier("message.open")
    }
}

/// On Home: the other one would like an opinion before sending.
struct LetterAsks: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        ForEach(store.board.letters.filter { $0.look == store.me && $0.sent == nil }) { letter in
            NavigationLink(value: Route.letter(letter.id)) {
                HStack(spacing: 14) {
                    Image(systemName: "bubble.left").font(.system(size: 18)).foregroundStyle(Color.violet).frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(store.partner) asks: does this look right?").font(.nest(16, .regular))
                        Text(letter.name).font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).panel().accessibilityIdentifier("message.look")
        }
    }
}

/// One message.
struct LetterView: View {
    @Environment(NestStore.self) private var store
    let id: UUID

    var body: some View {
        if let letter = store.letter(id) {
            LetterPage(letter: letter)
        } else {
            ContentUnavailableView("Message removed", systemImage: "bubble.left")
        }
    }
}

/// Both gather what to say and edit the same text. Huushold never sends it: that’s done in Messages, Mail or another app.
private struct LetterPage: View {
    private enum Field: Hashable { case to, about, idea, text }

    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    let letter: Letter
    @State private var to: TypedText
    @State private var about: TypedText
    @State private var words: TypedText
    @State private var idea = ""
    /// What this go at the text has saved already.
    @State private var continuing: String?
    @FocusState private var field: Field?
    @State private var writing = false
    @State private var problem: String?
    /// Waits for the answer on whether the AI may read it.
    @State private var asked: LetterWork?
    @State private var consent = false
    @State private var sharing = false
    @State private var shared = false
    @State private var asking = false
    @State private var removing = false

    init(letter: Letter) {
        self.letter = letter
        _to = State(initialValue: TypedText(letter.to))
        _about = State(initialValue: TypedText(letter.about))
        _words = State(initialValue: TypedText(letter.text))
    }

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var service: String { route?.via == LocalClaude.via ? "Claude" : "OpenAI" }
    private var names: [String] { [store.board.household.first, store.board.household.second] }

    var body: some View {
        page
            .onChange(of: letter.to) { to.follow(letter.to) }
            .onChange(of: letter.about) { about.follow(letter.about) }
            .onChange(of: letter.text) { words.follow(letter.text) }
            .onChange(of: field) { old, now in
                if old == .idea { addIdea() }
                commit()
                if now == .text { continuing = nil }
            }
            .onChange(of: phase) { if phase != .active { commit() } }
            .onAppear { if store.newLetter?.id == letter.id, letter.to.isEmpty { field = .to } }
            .onDisappear {
                addIdea()
                commit()
                store.leaveLetter(letter.id)
            }
            .alert("Let \(service) write with you?", isPresented: $consent) {
                Button("Continue") {
                    agreed = true
                    write(asked, with: route)
                }
                Button("Without AI", role: .cancel) { write(asked, with: nil) }
            } message: {
                Text(
                    "Huushold sends the ideas, the message and both your names to \(service). This also lets Huushold use \(service) elsewhere in the app, where it can send your tasks, notes, routines and memory and file what you ask for."
                )
            }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if letter.sent == nil { fields } else { title }
                if let sent = letter.sent {
                    sentPanel(sent)
                    Text(letter.text).font(.nest(17, .regular)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    if letter.look == store.me { lookPanel }
                    ideas
                    if !words.now.isEmpty || !letter.text.isEmpty || letter.ideas.isEmpty || field == .text { message }
                    if hasText { actions }
                }
            }.page()
        }
        .scrollDismissesKeyboard(.interactively)
        .contentShape(Rectangle())
        .onTapGesture { field = nil }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Delete", systemImage: "trash") { removing = true }
                    .tint(Color.ink).accessibilityIdentifier("message.delete")
            }
        }
        .confirmationDialog("Delete this message?", isPresented: $removing, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.deleteLetter(letter.id)
                dismiss()
            }
        }
        .sheet(isPresented: $sharing, onDismiss: { if shared { asking = true } }) {
            LetterShare(letter: letter) { went in
                shared = went
                sharing = false
            }
            .presentationDetents([.medium, .large]).ignoresSafeArea()
        }
        .alert("Did you send it?", isPresented: $asking) {
            Button("Yes") { store.changeLetter(letter.id) { $0.markSent(by: store.me) } }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text("Huushold can’t see whether the message was sent.")
        }
    }

    // MARK: Parts

    private var hasText: Bool { !letter.text.trimmed.isEmpty || !words.now.trimmed.isEmpty }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Who is it to?", text: $to.now).font(.page)
                .focused($field, equals: .to).submitLabel(.next).onSubmit { field = .about }
                .accessibilityIdentifier("message.to")
            TextField("What is it about?", text: $about.now).font(.nest(16, .regular))
                .focused($field, equals: .about).submitLabel(.next).onSubmit { field = .idea }
                .accessibilityIdentifier("message.about")
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(letter.to.trimmed.isEmpty ? letter.name : letter.to).font(.page).tracking(-0.9)
            if !letter.to.trimmed.isEmpty, !letter.about.trimmed.isEmpty {
                Text(letter.about).font(.nest(16, .regular)).foregroundStyle(Color.muted)
            }
        }
    }

    private func sentPanel(_ sent: Date) -> some View {
        let name = letter.sentBy ?? letter.by
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                NestAvatar(name: name).accessibilityHidden(true)
                Text("\(name) sent this · \(TaskRow.day(sent))").font(.nest(15))
            }
            Toggle("Waiting for a reply", isOn: Binding(get: { letter.waiting }, set: { on in store.changeLetter(letter.id) { $0.waiting = on } }))
                .font(.nest(16, .regular)).tint(Color.violet).frame(minHeight: 44).accessibilityIdentifier("message.waiting")
        }.panel()
    }

    private var lookPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                NestAvatar(name: store.partner).accessibilityHidden(true)
                Text("\(store.partner) asks: does this look right?").font(.nest(16, .regular))
            }
            LittleButton("Looks good", dark: true) {
                finishTyping()
                store.changeLetter(letter.id) { $0.approve(by: store.me) }
            }.accessibilityIdentifier("message.ok")
        }.panel()
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: 0) {
            NestHeading("What should it say?") { EmptyView() }
            ForEach(letter.ideas) { ideaRow($0) }
            HStack(spacing: 12) {
                Image(systemName: "plus").font(.system(size: 17)).foregroundStyle(Color.muted).frame(width: 22)
                TextField("Add an idea", text: $idea).font(.nest(16, .regular))
                    .focused($field, equals: .idea).submitLabel(.next)
                    .onSubmit {
                        // The next idea right after this one.
                        guard !idea.trimmed.isEmpty else { return }
                        addIdea()
                        field = .idea
                    }
                    .accessibilityIdentifier("message.idea")
            }.frame(minHeight: 44)
            if !letter.ideas.isEmpty, !hasText {
                PrimaryButton("Write it from these", icon: "sparkles") { start(.write) }
                    .disabled(writing).accessibilityIdentifier("message.write").padding(.top, 10)
                status.padding(.top, 10)
            }
        }
    }

    private func ideaRow(_ idea: Letter.Idea) -> some View {
        HStack(spacing: 12) {
            NestAvatar(name: idea.who, size: 22)
            Text(idea.text).font(.nest(16, .regular)).frame(maxWidth: .infinity, alignment: .leading)
            Button("Remove", systemImage: "xmark") {
                store.changeLetter(letter.id) { $0.ideas[id: idea.id] = nil }
            }
            .labelStyle(.iconOnly).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.faint)
            .frame(width: 44, height: 42, alignment: .trailing).contentShape(Rectangle())
            .buttonStyle(.plain).accessibilityIdentifier("message.idea.remove")
        }.frame(minHeight: 42)
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 12) {
            NestHeading("The message") {
                if !letter.old.isEmpty {
                    Button("Previous version") {
                        finishTyping()
                        store.changeLetter(letter.id) { $0.takeBack() }
                    }.disabled(writing).accessibilityIdentifier("message.previous")
                }
            }
            TextField("Write here", text: $words.now, axis: .vertical)
                .font(.nest(16, .regular)).focused($field, equals: .text).disabled(writing)
                .listFieldStyle().accessibilityIdentifier("message.text")
            if let name = letter.editedBy, let at = letter.editedAt { credit(name, at) }
            if hasText {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { rewriteChip; toneChips }
                    VStack(alignment: .leading, spacing: 8) {
                        rewriteChip
                        HStack(spacing: 8) { toneChips }
                    }
                }.disabled(writing)
                status
            }
        }
    }

    private func credit(_ name: String, _ at: Date) -> some View {
        let when = at.formatted(.relative(presentation: .named))
        let edited = String(localized: "Edited by \(name) · \(when)")
        let good = letter.ok.map { String(localized: "\($0) says it’s good") }
        return HStack(spacing: 7) {
            NestAvatar(name: name, size: 18).accessibilityHidden(true)
            Text([edited, good].compactMap { $0 }.joined(separator: " · ")).font(.nest(13, .regular)).foregroundStyle(Color.muted)
        }
    }

    @ViewBuilder private var rewriteChip: some View {
        if !letter.ideas.isEmpty { chip("Rewrite from ideas", icon: "sparkles", id: "message.rewrite", .write) }
    }

    /// Without an AI, only what would change something.
    @ViewBuilder private var toneChips: some View {
        if changes(.warmer) { chip("Warmer", icon: "heart", id: "message.warmer", .warmer) }
        if changes(.shorter) { chip("Shorter", icon: "minus", id: "message.shorter", .shorter) }
    }

    private func changes(_ work: LetterWork) -> Bool {
        route != nil || work.local(letter, names: names) != letter.text
    }

    private func chip(_ title: LocalizedStringKey, icon: String, id: String, _ work: LetterWork) -> some View {
        Button { start(work) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 14))
                Text(title).font(.nest(15, .regular)).lineLimit(1)
            }
            .foregroundStyle(Color.ink).padding(.horizontal, 15).frame(minHeight: 40)
            .background(Color.field, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    /// While the AI writes, or when it couldn’t.
    @ViewBuilder private var status: some View {
        if writing {
            HStack(spacing: 10) {
                ProgressView()
                Text("Writing…").font(.nest(15, .regular)).foregroundStyle(Color.muted)
            }
        } else if let problem {
            Text(problem).font(.nest(14, .regular)).foregroundStyle(.red)
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            PrimaryButton("Send", icon: "square.and.arrow.up") {
                finishTyping()
                shared = false
                sharing = true
            }.accessibilityIdentifier("message.send")
            if letter.look == store.partner {
                Text("\(store.partner) has been asked to look.").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 36)
            } else if letter.look == nil, letter.ok != store.partner {
                Button {
                    finishTyping()
                    store.changeLetter(letter.id) { $0.ask(store.partner) }
                } label: {
                    Text("Ask \(store.partner) to look").font(.nest(16, .medium))
                }
                .buttonStyle(CapsuleActionStyle(primary: false)).accessibilityIdentifier("message.ask")
            }
        }.disabled(writing)
    }

    // MARK: Steps

    /// Buttons work on what’s on screen, also while a field still has the keyboard.
    private func finishTyping() {
        addIdea()
        commit()
        field = nil
    }

    private func addIdea() {
        let text = idea.trimmed
        idea = ""
        guard !text.isEmpty else { return }
        let new = Letter.Idea(who: store.me, text: text)
        store.changeLetter(letter.id) { $0.ideas.append(new) }
    }

    /// Saved when typing ends, so it’s one change in the history.
    private func commit() {
        let me = store.me
        if let new = to.save() { store.changeLetter(letter.id) { $0.to = new } }
        if let new = about.save() { store.changeLetter(letter.id) { $0.about = new } }
        if let new = words.save() {
            let last = continuing
            store.changeLetter(letter.id) { $0.edit(new, by: me, continuing: last) }
            continuing = new
        }
    }

    private func start(_ work: LetterWork) {
        finishTyping()
        if route != nil, !agreed {
            asked = work
            consent = true
        } else {
            write(work, with: route)
        }
    }

    private func write(_ work: LetterWork?, with route: OpenAIRoute?) {
        guard let work, !writing, let current = store.letter(letter.id) else { return }
        problem = nil
        let (id, me, names) = (letter.id, store.me, self.names)
        guard let route else {
            let text = work.local(current, names: names)
            store.changeLetter(id) { $0.edit(text, by: me) }
            return
        }
        writing = true
        Task {
            do {
                let text = try await LetterWriter.text(for: work, letter: current, names: names, route: route)
                // What either one wrote meanwhile becomes an earlier version.
                store.changeLetter(id) { $0.edit(text, by: me) }
            } catch {
                problem = error.localizedDescription
            }
            writing = false
        }
    }
}

/// The system share sheet with the text ready. It tells whether an app was chosen, not whether the message was sent there.
private struct LetterShare: UIViewControllerRepresentable {
    let letter: Letter
    let done: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let item = LetterItem(text: letter.text, subject: letter.about)
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        let done = self.done
        sheet.completionWithItemsHandler = { app, completed, _, _ in done(completed || app != nil) }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// The text, with what it’s about as the subject of an email.
private final class LetterItem: NSObject, UIActivityItemSource {
    private let text: String
    private let subject: String

    init(text: String, subject: String) {
        self.text = text
        self.subject = subject
        super.init()
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { text }
    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { text }
    func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String { subject }
}

/// On a task’s page, when it belongs to a responsibility: what has to be asked or told about it.
struct TaskLetterButton: View {
    @Environment(NestStore.self) private var store
    @Environment(\.openPage) private var openPage
    let task: NestTask

    var body: some View {
        if task.completed == nil, store.board.duty(of: task) != nil {
            LittleButton("Write a message together") {
                let id = store.letter(about: task)
                if let openPage { openPage(.letter(id)) } else { store.path.append(.letter(id)) }
            }.accessibilityIdentifier("message.fromTask")
        }
    }
}
