import SwiftUI

struct MemoryView: View {
    @Environment(NestStore.self) private var store
    @State private var choosing = false
    @State private var editing: Memory?
    @State private var removing: Memory?
    @State private var personal = false
    @State private var search = ""
    /// Whose memories to show; nil shows all, true only the private ones.
    @State private var scope: Bool?
    @State private var topic: String?
    @State private var highlighted: UUID?
    @AppStorage("dismissedPackingHints") private var dismissedHints = ""

    var body: some View {
        @Bindable var store = store
        ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: .sectionGap) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Memory").font(.page).tracking(-0.9)
                    Text("Facts, sizes, codes and how-tos your household wants to keep. Huushold suggests, you choose.")
                        .font(.nest(15)).foregroundStyle(Color.muted)
                }
                VStack(alignment: .leading, spacing: 14) {
                    NestHeading("Saved") {
                        Button {
                            editing = Memory(text: "", source: store.me, topic: topic)
                        } label: {
                            Image(systemName: "plus").font(.system(size: 16))
                                .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                        }.accessibilityLabel("Add a memory")
                    }
                    if store.board.memories.isEmpty {
                        Text(
                            "Save details that make planning easier, like sizes, codes, where things are or what to pack. Dump them in Quick capture, or ask Huushold to remember something."
                        )
                        .font(.nest(15)).foregroundStyle(Color.muted)
                    } else {
                        browser
                    }
                }
                if store.board.useSuggestions,
                    let hint = ListPlanning.repeatedItem(
                        in: store.board.lists, memories: store.board.memories,
                        excluded: Set(dismissedHints.split(separator: ",").map(String.init)))
                {
                    suggestion(hint)
                }
                VStack(alignment: .leading, spacing: 8) {
                    NestHeading("Suggestions") { EmptyView() }
                    Toggle("Use shared notes for suggestions", isOn: $store.board.useSuggestions)
                        .font(.nest(17, .regular)).tint(.violet)
                    Text("Private notes stay out of shared suggestions.").font(.nest(14)).foregroundStyle(Color.muted)
                    Button {
                        withAnimation { choosing.toggle() }
                    } label: {
                        HStack {
                            Text("Choose which notes to use")
                            Spacer()
                            Image(systemName: choosing ? "chevron.down" : "chevron.right")
                        }.font(.nest(15, .regular)).foregroundStyle(Color.muted).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    if choosing {
                        ForEach(store.board.lists.filter { !$0.personal }) { list in
                            Toggle(
                                list.title,
                                isOn: Binding(
                                    get: { store.board.lists[id: list.id]?.useForSuggestions ?? false },
                                    set: { store.board.lists[id: list.id]?.useForSuggestions = $0 }
                                )
                            ).tint(.violet).font(.nest(15))
                        }
                    }
                }
            }.page()
        }
        .task(id: store.focusMemory) {
            // Opened from a change in the chat: show that memory and flash it.
            guard let id = store.focusMemory else { return }
            store.focusMemory = nil
            search = ""
            topic = nil
            scope = nil
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation { reader.scrollTo(id, anchor: .center) }
            highlighted = id
            try? await Task.sleep(for: .seconds(2))
            withAnimation { highlighted = nil }
        }
        }
        .background(Color.snow).foregroundStyle(Color.ink)
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .sheet(item: $editing) { memory in
            let exists = store.board.memories[id: memory.id] != nil
            MemoryEditor(memory: memory, existing: exists) { updated in
                store.board.memories[id: updated.id] = updated
            }
        }
        .confirmationDialog(
            "Forget this memory?",
            isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing
        ) { memory in
            Button("Forget", role: .destructive) {
                store.board.memories.removeAll { $0.id == memory.id }
            }
        } message: { memory in
            Text(memory.text)
        }
    }

    private var topics: [String] {
        Array(Set(store.board.memories.compactMap(\.topic))).sorted()
    }

    private var shown: [Memory] {
        let words = search.lowercased().split(separator: " ")
        return store.board.memories.filter { memory in
            (scope == nil || scope == memory.personal)
                && (topic == nil || memory.topic == topic)
                && words.allSatisfy {
                    memory.text.lowercased().contains($0) || (memory.topic ?? "").lowercased().contains($0)
                        || memory.source.lowercased().contains($0)
                }
        }
        .sorted { ($0.added ?? .distantPast) > ($1.added ?? .distantPast) }
    }

    /// Search, filter by who can see it, and browse by topic.
    @ViewBuilder private var browser: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField("Search memory", text: $search).accessibilityIdentifier("memory.search")
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted)
                }.accessibilityLabel("Clear search")
            }
        }.font(.nest(16)).listFieldStyle()
        Segments(options: [(nil, "All"), (false, "\(Scope.household)"), (true, "Only me")], selected: scope) { scope = $0 }
        if !topics.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("All topics", selected: topic == nil) { topic = nil }
                    ForEach(topics, id: \.self) { name in
                        chip("\(name)", selected: topic == name) { topic = topic == name ? nil : name }
                    }
                }
            }
        }
        let results = shown
        if results.isEmpty {
            Text("Nothing matches.").font(.nest(15)).foregroundStyle(Color.muted)
        } else if topic == nil && search.isEmpty && topics.count > 1 {
            // Grouped by topic; memories without one come last.
            ForEach(topics + [""], id: \.self) { name in
                let group = results.filter { ($0.topic ?? "") == name }
                if !group.isEmpty {
                    Text(name.isEmpty ? String(localized: "Other") : name).font(.nest(14, .bold)).foregroundStyle(Color.muted)
                        .padding(.top, 6)
                    ForEach(group) { memory in
                        saved(memory)
                    }
                }
            }
        } else {
            ForEach(results) { memory in
                saved(memory)
            }
        }
    }

    private func chip(_ title: LocalizedStringKey, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.nest(14, .semibold)).foregroundStyle(selected ? Color.paper : Color.ink)
                .padding(.horizontal, 14).frame(minHeight: 34)
                .background(selected ? Color.ink : .mist, in: Capsule())
        }.buttonStyle(.plain)
    }

    private func saved(_ memory: Memory) -> some View {
        savedContent(memory)
            .padding(8).padding(.horizontal, -8)
            .background(highlighted == memory.id ? Color.sun.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .id(memory.id)
    }

    private func savedContent(_ memory: Memory) -> some View {
        let origin = memory.personal ? String(localized: "Only you") : memory.source.isEmpty ? Scope.household : memory.source
        let added = memory.added?.formatted(date: .abbreviated, time: .omitted)
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(memory.text).font(.nest(17, .regular))
                Text([origin, added].compactMap { $0 }.joined(separator: " · "))
                    .font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            Menu {
                Button("Edit", systemImage: "pencil") { editing = memory }
                Button("Forget", systemImage: "trash", role: .destructive) { removing = memory }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Color.muted)
                    .frame(width: 44, height: 32, alignment: .trailing).contentShape(Rectangle())
            }.accessibilityLabel("Options for \(memory.text)")
        }
    }

    private func suggestion(_ hint: Memory) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("Remember for next time?", systemImage: "sparkles")
                .font(.nest(15, .semibold)).foregroundStyle(Color.violet)
            Text(hint.text).font(.nest(17, .medium))
            Text("It’s on both \(hint.source).").font(.nest(14)).foregroundStyle(Color.muted)
            Picker("Who can see it?", selection: $personal) {
                Text(Scope.household).tag(false)
                Text("Only you").tag(true)
            }.pickerStyle(.segmented)
            HStack {
                Button("Remember") {
                    let memory = Memory(text: hint.text, source: "\(hint.source) · \(store.me)", personal: personal)
                    store.board.memories.append(memory)
                    dismissHint(hint)
                }.buttonStyle(.borderedProminent).tint(.ink).foregroundStyle(Color.paper)
                Button("Dismiss") { dismissHint(hint) }.buttonStyle(.bordered).tint(.ink)
            }.buttonBorderShape(.capsule).font(.nest(14, .semibold))
        }.listFieldStyle()
    }

    private func dismissHint(_ hint: Memory) {
        let saved = dismissedHints.split(separator: ",").suffix(99).map(String.init)
        dismissedHints = (saved + [hint.id.uuidString]).joined(separator: ",")
    }
}

struct MemoryEditor: View {
    @Environment(NestStore.self) private var store
    @State var memory: Memory
    let existing: Bool
    var save: (Memory) -> Void

    var body: some View {
        LibrarySheetFrame(
            heading: existing ? "Edit memory" : "New memory", action: "Save memory",
            disabled: memory.text.listTrimmed.isEmpty
        ) {
            memory.text = memory.text.listTrimmed
            let topic = (memory.topic ?? "").trimmed
            memory.topic = topic.isEmpty ? nil : topic
            if memory.added == nil { memory.added = .now }
            save(memory)
        } content: {
            TextField("What should Huushold remember?", text: $memory.text, axis: .vertical)
                .lineLimit(3...8).listFieldStyle()
            HStack {
                TextField("Topic, like Kids or Car", text: Binding(get: { memory.topic ?? "" }, set: { memory.topic = $0 }))
                let topics = Array(Set(store.board.memories.compactMap(\.topic))).sorted()
                if !topics.isEmpty {
                    Menu("Choose topic", systemImage: "chevron.down") {
                        ForEach(topics, id: \.self) { name in Button(name) { memory.topic = name } }
                    }.labelStyle(.iconOnly)
                }
            }.listFieldStyle()
            if !existing { Toggle("Only me", isOn: $memory.personal).tint(.violet) }
            Label(
                memory.personal
                    ? "Only you can see this memory." : "Anyone in the household can see and edit this memory.",
                systemImage: memory.personal ? "lock" : "person.2"
            ).font(.nest(14)).foregroundStyle(Color.muted)
        }.presentationDetents([.medium, .large])
    }
}
