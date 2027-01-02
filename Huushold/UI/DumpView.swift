import AVFoundation
import Combine
import SwiftUI

/// Speaking everything out, and what came of it piece by piece. Nothing is saved to the household before the person says so,
/// and what was said stays on this iPhone until then.
struct DumpView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var openAIAgreed = false

    private enum Step { case saying, sorting, sorted }
    @State private var step = Step.saying
    @State private var words = Dictated()
    @State private var said = SharedItem(spoken: true, dump: true)
    @State private var items: [DumpItem] = []
    @State private var sorting: Task<Void, Never>?
    @State private var problem: String?
    /// Events became tasks, as no calendar takes them.
    @State private var withoutCalendar = false
    @State private var consent = false
    @State private var discarding = false
    @State private var started = false
    /// Saved or discarded, so there's nothing left to keep.
    @State private var finished = false
    @FocusState private var typing: Bool

    private var route: OpenAIRoute? { OpenAIRoute.reachable(key: apiKey, account: account, source: source) }
    private var service: String { route?.service ?? "OpenAI" }
    private var usingHome: Bool { route?.atHome == true }
    /// Each company is allowed by itself.
    private var agreed: Bool {
        get { usingHome ? HomeClaude.shared.agreed : openAIAgreed }
        nonmutating set { if usingHome { HomeClaude.shared.agreed = newValue } else { openAIAgreed = newValue } }
    }
    private var text: String { words.text.trimmed }

    var body: some View {
        VStack(spacing: 0) {
            top
            switch step {
            case .saying: saying
            case .sorting: working
            case .sorted: sorted
            }
        }
        .background(LinearGradient(colors: [.night, .snow], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.72)).ignoresSafeArea())
        .onAppear(perform: start)
        .task(id: words.active) {
            // Every few seconds, in case the app is closed in the middle.
            while words.active, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                keep()
            }
        }
        .onChange(of: words.listening, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onChange(of: phase) { if phase == .background { pause() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: DispatchQueue.main)) { _ in
            if words.listening { pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange).receive(on: DispatchQueue.main)) { _ in
            if words.session.stalled { pause() }
        }
        .onDisappear {
            sorting?.cancel()
            keep()
            words.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .confirmationDialog("Discard what you said?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: finish)
        }
        .alert("Let \(service) sort this?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                sort()
            }
            Button("Cancel", role: .cancel) { sort(here: true) }
        } message: {
            Text(
                "Huushold sends what you say here, and your tasks, notes, routines and memory, to \(service) for sorting. Nothing is saved before you choose Save."
            )
        }
    }

    // MARK: Parts

    private var top: some View {
        HStack(spacing: 8) {
            Group {
                switch step {
                case .saying where words.active:
                    Label("You can put the phone down.", systemImage: "lock")
                case .sorted: Text("Nothing is saved yet")
                default: EmptyView()
                }
            }.font(.nest(15, .regular)).foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.ink).frame(width: 36, height: 36).background(Color.field, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Close").accessibilityIdentifier("dump.close")
        }.padding(.horizontal, 24).padding(.vertical, 10)
    }

    @ViewBuilder private var saying: some View {
        @Bindable var words = words
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if words.active {
                    DumpWaves()
                    Text(text.isEmpty ? String(localized: "Listening…") : text)
                        .font(.display(24)).foregroundStyle(text.isEmpty ? Color.muted : .ink)
                        .accessibilityIdentifier("dump.text")
                    Text("Say it in any order. Nothing has to be sorted now.").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                } else {
                    TextField("Write in any order…", text: $words.text, axis: .vertical)
                        .font(.display(24)).focused($typing).accessibilityIdentifier("dump.text")
                    if let trouble = words.session.problem {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(trouble).font(.nest(15, .regular)).foregroundStyle(Color.muted)
                            if words.session.needsPermission {
                                Button("Open Settings") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                                }.font(.nest(15, .medium)).foregroundStyle(Color.violet)
                            }
                        }
                    }
                }
            }.padding(.horizontal, 24).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        // The latest words stay in view.
        .defaultScrollAnchor(words.active ? .bottom : .top)
        .scrollDismissesKeyboard(.interactively)
        VStack(spacing: 4) {
            PrimaryButton("That’s everything", icon: "checkmark") { stop() }
                .disabled(text.isEmpty).accessibilityIdentifier("dump.stop")
            if words.active {
                quiet("Type instead", icon: "keyboard") {
                    Task {
                        await words.finish()
                        typing = true
                    }
                }.accessibilityIdentifier("dump.type")
            } else {
                quiet(text.isEmpty ? "Speak" : "Go on speaking", icon: "mic") {
                    typing = false
                    words.begin(long: true)
                }.accessibilityIdentifier("dump.speak")
            }
        }.padding(.horizontal, 24).padding(.vertical, 8)
    }

    private var working: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Sorting it out…").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
                Text(text).font(.display(24)).foregroundStyle(Color.muted)
            }.padding(.horizontal, 24).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var sorted: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Off your mind").font(.display(30)).tracking(-0.9).accessibilityAddTraits(.isHeader)
                if let problem { Text(problem).font(.nest(15, .regular)).foregroundStyle(Color.muted) }
                VStack(spacing: 0) {
                    ForEach($items) { $item in
                        if item.kind != .unclear { DumpRow(item: $item) { drop(item.id) } }
                    }
                }
                ForEach($items) { $item in
                    if item.kind == .unclear { DumpQuestion(item: $item) { drop(item.id) } }
                }
                if items.contains(where: { $0.kind == .unclear }) {
                    Text("If you leave it, it’s kept as a task to sort out later.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
                if withoutCalendar {
                    Text("To add events to a calendar, choose one in Household settings. Until then they’re added as tasks.")
                        .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
            }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: items) { store.sorted[said.id] = items }
        VStack(spacing: 4) {
            if items.isEmpty {
                PrimaryButton("Done", icon: "checkmark", action: finish).accessibilityIdentifier("dump.save")
            } else {
                PrimaryButton("Save \(items.count)", icon: "checkmark", action: save)
                    .disabled(items.contains { $0.title.trimmed.isEmpty }).accessibilityIdentifier("dump.save")
                quiet("Discard", icon: nil) { discarding = true }.accessibilityIdentifier("dump.discard")
            }
        }.padding(.horizontal, 24).padding(.vertical, 8)
    }

    private func quiet(_ title: LocalizedStringKey, icon: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 14)) }
                Text(title)
            }
            .font(.nest(15, .medium)).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    // MARK: Steps

    private func start() {
        guard !started else { return }
        started = true
        if let item = store.emptied {
            store.emptied = nil
            said = item
            words.text = item.text
            if let kept = store.sorted[item.id] { (items, step) = (kept, .sorted) }
        } else if let locked = store.dictated {
            store.dictated = nil
            words = locked
        } else {
            words.begin(long: true)
        }
    }

    /// Everything heard so far stays, and it can go on later.
    private func pause() {
        keep()
        guard words.active else { return }
        Task {
            await words.finish()
            keep()
        }
    }

    private func keep() {
        guard !finished, !text.isEmpty, text != said.text else { return }
        said.text = text
        store.keep(said)
    }

    private func stop() {
        typing = false
        Task {
            if words.active { await words.finish() }
            keep()
            guard !text.isEmpty else { return }
            if route != nil, !agreed { consent = true } else { sort() }
        }
    }

    /// With the connected AI, or `here` on this iPhone.
    private func sort(here: Bool = false) {
        step = .sorting
        problem = nil
        let (text, route) = (self.text, here || !agreed ? nil : self.route)
        sorting = Task {
            var found: [DumpItem]?
            if let route {
                found = try? await DumpSorter.sort(text, store: store, route: route)
                guard !Task.isCancelled else { return }
                if found == nil { problem = String(localized: "The AI couldn’t be reached, so this was sorted on this iPhone.") }
            }
            show(found ?? DumpFinder.items(in: text, store: store))
        }
    }

    private func show(_ found: [DumpItem]) {
        let ready = !CalendarFeed.shared.writableNames.isEmpty
        withoutCalendar = !ready && found.contains { $0.kind == .event }
        items = found.map { item in
            var item = item
            if item.kind == .event, !ready { item.kind = .task }
            return item
        }
        store.sorted[said.id] = items
        step = .sorted
    }

    private func drop(_ id: UUID) { withAnimation(.snappy) { items.removeAll { $0.id == id } } }

    private func save() {
        let result = store.save(items, from: said)
        guard result.left.isEmpty else {
            // Only what couldn't be saved is still here.
            items = result.left
            problem = result.problem
            return
        }
        finish()
    }

    private func finish() {
        finished = true
        store.finishShared(said)
        dismiss()
    }
}

/// Moves while the phone listens.
private struct DumpWaves: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var up = false
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<21, id: \.self) { index in
                Capsule().fill(Color.lamp).frame(width: 5, height: 18 + 46 * abs(sin(Double(index) * 1.7)))
                    .scaleEffect(y: still || up ? 1 : 0.35)
                    .animation(still ? nil : .easeInOut(duration: 1.1).repeatForever().delay(Double(index) * 0.13), value: up)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 72).accessibilityHidden(true)
        .onAppear { up = true }
    }
}

/// One piece: what it is, whose it is, and a way to leave it out. The title can be written over.
private struct DumpRow: View {
    @Environment(NestStore.self) private var store
    @Binding var item: DumpItem
    let remove: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: item.icon).font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    TextField("What", text: $item.title, axis: .vertical).font(.nest(17, .regular)).accessibilityIdentifier("dump.title")
                    Text(item.detail(lists: store.board.lists)).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
                if item.kind == .task || item.kind == .routine {
                    Button { item.owner = item.owner == store.me ? store.partner : store.me } label: {
                        NestAvatar(name: item.owner, size: 28).frame(width: 40, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Change who: \(item.owner)").accessibilityIdentifier("dump.owner")
                }
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 13)).foregroundStyle(Color.faint)
                        .frame(width: 30, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Remove \(item.title)").accessibilityIdentifier("dump.remove")
            }.padding(.vertical, 10).frame(minHeight: 62)
            Divider().overlay(Color.hairline)
        }
    }
}

/// Something that couldn't be told what to do with.
private struct DumpQuestion: View {
    @Binding var item: DumpItem
    let forget: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("What about this?").font(.nest(13, .regular)).foregroundStyle(Color.muted)
                TextField("What", text: $item.title, axis: .vertical).font(.nest(17, .regular))
            }
            HStack(spacing: 8) {
                LittleButton("Make it a task", dark: true) { withAnimation(.snappy) { item.kind = .task } }.accessibilityIdentifier("dump.task")
                LittleButton("Forget it", action: forget).accessibilityIdentifier("dump.forget")
            }
        }.panel()
    }
}

extension DumpItem {
    var icon: String {
        switch kind {
        case .task: "checkmark.circle"
        case .event: "calendar"
        case .note: "note.text"
        case .letter: "bubble.left"
        case .routine: "sparkles"
        case .date: (KeyDate.Kind.named(in: title) ?? .other).icon
        case .memory: "brain.head.profile"
        case .unclear: "questionmark.circle"
        }
    }

    /// "Routine · Every 4 weeks · Bathroom"
    func detail(lists: [NestList]) -> String {
        let parts: [String?] = switch kind {
        case .task: [String(localized: "Task"), day]
        case .event: [String(localized: "Calendar"), day, location]
        case .note(let id): [lists[id: id]?.title ?? String(localized: "Note unavailable")]
        case .letter: [String(localized: "Message draft"), to]
        case .routine: [String(localized: "Routine"), rhythm, room]
        case .date: [String(localized: "Date"), day]
        case .memory: [String(localized: "Memory")]
        case .unclear: [String(localized: "What about this?")]
        }
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var day: String? {
        start.map {
            let day = $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            return timed ? day + " " + $0.formatted(date: .omitted, time: .shortened) : day
        }
    }

    var rhythm: String {
        guard !days.isEmpty else { return TaskRhythm.days(interval).name }
        // Sunday first there, Monday first here.
        let names = Calendar.current.shortStandaloneWeekdaySymbols
        return days.map { names[($0 + 1) % 7] }.joined(separator: ", ")
    }
}
