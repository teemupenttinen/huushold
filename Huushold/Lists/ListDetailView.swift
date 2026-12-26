import SwiftUI

struct ListDetailView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var draft = ""
    @State private var expanded = false
    @State private var skipped = Set<UUID>()
    @State private var editor: ListSheet?
    @State private var openAfterSheet: UUID?
    @State private var confirmingDelete = false
    @State private var showHistory = false
    @State private var previous: NestList?
    @State private var expected: NestList?
    @State private var promoted = false
    @State private var sorting = EditMode.inactive
    @AppStorage("dismissedPackingHints") private var dismissedHints = ""
    @FocusState private var typing: Bool
    /// Where a new item is being typed: at the end of the list or under a section.
    @State private var adding: AddSpot?
    /// The new item's or section's row hasn't asked for the keyboard yet. The row can appear again while the keyboard
    /// closes, and must not bring it back then.
    @State private var opening = false
    @State private var addingSection = false
    @State private var sectionDraft = ""
    @FocusState private var naming: Bool
    @State private var renaming: String?
    @State private var newName = ""
    @State private var deleting: String?
    @FocusState private var focus: NoteFocus?
    @State private var chatting = false
    /// Set when the note is shown on top of a chat.
    @Environment(\.openPage) private var openPage
    /// Free text being started. It joins the note with its first words.
    @State private var newText: NewText?
    /// The checklist entry whose title is being typed in place.
    @State private var editing: UUID?

    private struct NewText {
        var item: ListItem
        /// The entry it comes after, so it keeps its place when something else is added meanwhile.
        var after: UUID?
    }

    private enum AddSpot: Hashable {
        case end
        case section(String)
        var section: String {
            if case .section(let name) = self { return name }
            return ""
        }
    }

    private enum ListSheet: Identifiable {
        case item(ListItem)
        case rename, copy, link
        case schedule(ListItem)
        case paste
        var id: String {
            switch self {
            case .item(let row), .schedule(let row): row.id.uuidString
            case .rename: "rename"
            case .copy: "copy"
            case .link: "link"
            case .paste: "paste"
            }
        }
    }

    private var list: NestList? {
        store.board.lists.first { $0.id == id } ?? (store.newNote?.id == id ? store.newNote : nil)
    }
    private var linked: NestList? {
        guard let list, let peer = list.linkedID else { return nil }
        return store.board.lists.first { $0.id == peer && $0.id != list.id && $0.personal == list.personal }
    }

    var body: some View {
        Group {
            if let list {
                contents(list)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            if sorting.isEditing {
                                Button("Done") { sorting = .inactive }
                            } else {
                                Menu("Note options", systemImage: "ellipsis") { options(list) }
                                    .tint(Color.ink)
                            }
                        }
                    }
                    .safeAreaInset(edge: .bottom) { undoBar(list) }
                    .sheet(item: $editor, onDismiss: openNewList) { sheet in
                        sheetContent(sheet, list: list)
                    }
                    .confirmationDialog(
                        "Delete \(list.title)?", isPresented: $confirmingDelete, titleVisibility: .visible
                    ) {
                        Button("Delete note", role: .destructive) { deleteList(list) }
                    } message: {
                        Text("This removes everything in it. Linked notes will stay.")
                    }
                    .sheet(isPresented: $showHistory) {
                        NavigationStack {
                            HistoryView(matching: ["list-\(list.id)", "entry-\(list.id)-"], title: "\(list.title)")
                                .toolbar { Button("Done") { showHistory = false } }
                        }
                    }
                    .alert("Added to Tasks", isPresented: $promoted) {
                        Button("OK", role: .cancel) {}
                    }
                    .alert(
                        "Rename section",
                        isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
                    ) {
                        TextField("Name", text: $newName)
                        Button("Rename") {
                            if let renaming { renameSection(renaming, to: newName) }
                        }
                        Button("Cancel", role: .cancel) {}
                    }
                    .confirmationDialog(
                        "Delete \(deleting ?? "")?",
                        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                        titleVisibility: .visible
                    ) {
                        if let deleting {
                            let count = list.items.filter { $0.section == deleting }.count
                            if count > 0 {
                                Button("Keep its items") { deleteSection(deleting, items: false) }
                            }
                            let title: LocalizedStringKey =
                                switch count {
                                case 0: "Delete section"
                                case 1: "Delete with 1 item"
                                default: "Delete with \(count) items"
                                }
                            Button(title, role: .destructive) {
                                deleteSection(deleting, items: true)
                            }
                        }
                    } message: {
                        Text("Kept items move to the top of the note.")
                    }
            } else {
                ContentUnavailableView("Note unavailable", systemImage: "note.text")
            }
        }
        .background(Color.snow).foregroundStyle(Color.ink)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            // It would cover the chat's own Send button.
            if !chatting {
            ToolbarItemGroup(placement: .keyboard) {
                if let list, list.kind != .schedule, focus != nil {
                    Button("Checklist", systemImage: "checklist") { startAdding(at: end(of: list)) }
                    if list.items.count < 500 {
                        Button("Table", systemImage: "tablecells") { addTable(list) }
                    }
                }
                Spacer()
                Button("Done") {
                    focus = nil
                    typing = false
                    naming = false
                }
            }
            }
        }
        .onChange(of: focus) { old, _ in
            if let newText, old == .block(newText.item.id) { self.newText = nil }
            if let editing, old == .block(editing) { self.editing = nil }
        }
        .onDisappear { if store.newNote?.id == id { store.newNote = nil } }
    }

    private func contents(_ list: NestList) -> some View {
        let moveChecked = list.checkedToBottom && list.kind != .schedule
        let visible = list.items.filter { (!moveChecked || !$0.checked) && $0.id != newText?.item.id }
        let sections = list.headings(for: visible)
        return List {
            Group {
                if let day = list.archived {
                    HStack {
                        Label("Archived \(day.formatted(.dateTime.day().month(.wide).year()))", systemImage: "archivebox")
                            .foregroundStyle(Color.muted)
                        Spacer()
                        Button("Move back") { store.unarchive(id) }.foregroundStyle(Color.violet).buttonStyle(.plain)
                            .accessibilityIdentifier("note.unarchive")
                    }.font(.nest(14, .medium)).frame(minHeight: 44)
                }
                summary(list)
                if visible.isEmpty {
                    if list.items.isEmpty {
                        if list.kind == .schedule {
                            Text("Add a day and your first plan below.").foregroundStyle(Color.muted).padding(.vertical, 16)
                        }
                    } else if list.checkedCount > 0 {
                        Label(list.kind == .packing ? "All packed!" : "All done!", systemImage: "checkmark.seal.fill")
                            .font(.display(21)).foregroundStyle(Color.violet).padding(.vertical)
                    }
                }
                ForEach(sections, id: \.self) { name in
                    section(name, rows: visible.filter { $0.section == name }, list: list)
                }
                if let newText {
                    textBlock(newText.item, list: list, new: newText)
                } else if list.items.isEmpty, list.kind == .checklist, adding == nil, !addingSection {
                    // An empty note is a page to write on.
                    Button { startText(list) } label: {
                        Text("Start writing").font(.nest(17, .regular)).foregroundStyle(Color.faint)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if addingSection { newSection }
                if adding == .end {
                    inlineEntry(list, at: .end)
                } else {
                    HStack(spacing: 0) {
                        AddRow(list.kind == .schedule ? "Add a plan" : "Add an item") {
                            if list.kind == .schedule {
                                editor = .item(ListItem(title: ""))
                            } else {
                                // Like Reminders: with sections, the new item goes into the last one.
                                startAdding(at: end(of: list))
                            }
                        }
                        .accessibilityIdentifier("list.add")
                        if list.kind != .schedule && !addingSection { addTools(list) }
                    }
                }
                if moveChecked && list.checkedCount > 0 {
                    completed(list)
                }
                suggestions(list)
                // A note not yet saved has no chat of its own.
                if store.board.lists[id: id] != nil {
                    ChatView(context: ChatContext(list: id), style: .inline) { chatting = $0 }.padding(.top, 30).padding(.bottom, 24)
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .animation(.snappy, value: list.checkedCount)
        .environment(\.editMode, $sorting)
        .sensoryFeedback(.success, trigger: list.checkedCount) { old, new in
            old < new && new == list.checks.count
        }
    }

    private func summary(_ list: NestList) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CommitField(
                String(localized: "Title"), text: list.title, id: .title, focus: $focus,
                save: { value in
                    guard !value.listTrimmed.isEmpty else { return }
                    change { $0.title = value.listTrimmed }
                },
                onReturn: { if list.items.isEmpty, list.kind == .checklist { startText(list) } else { focus = nil } }
            )
            .font(.page).tracking(-0.9).accessibilityIdentifier("note.title")
            .onAppear {
                guard store.newNote?.id == id else { return }
                // The field can take the keyboard once the page has slid in.
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    focus = .title
                }
            }
            HStack {
                let (checked, count) = (list.checkedCount, list.checks.count)
                let progress =
                    switch list.kind {
                    case .packing: String(localized: "\(checked) of \(count) packed")
                    case .groceries: String(localized: "\(checked) of \(count) in the basket")
                    default: String(localized: "\(checked) of \(count) done")
                    }
                let status = [
                    list.kind == .schedule || list.checks.isEmpty ? "" : progress,
                    list.personal ? String(localized: "Only you") : "",
                ].filter { !$0.isEmpty }.joined(separator: " · ")
                if !status.isEmpty {
                    Text(status).font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    Spacer()
                }
                if let linked {
                    Button {
                        go(.list(linked.id))
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: linked.kind == .schedule ? "calendar" : linked.kind.nestIcon)
                                .foregroundStyle(Color.muted)
                            Text(linked.kind == .schedule ? String(localized: "Schedule") : linked.title)
                        }
                        .font(.nest(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                    }.buttonStyle(.plain)
                }
            }
        }.padding(.top, 4).padding(.bottom, 8).listRowSeparator(.hidden)
    }

    @ViewBuilder private func section(_ name: String, rows: [ListItem], list: NestList) -> some View {
        if !name.isEmpty {
            HStack(spacing: 0) {
                Text(name).font(.heading).tracking(-0.3).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    startAdding(at: .section(name))
                } label: {
                    Image(systemName: "plus").font(.system(size: 15)).foregroundStyle(Color.faint)
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }.accessibilityLabel("Add to \(name)").buttonStyle(.plain)
                if list.kind != .schedule {
                    Menu {
                        Button("Rename section", systemImage: "pencil") {
                            newName = name
                            renaming = name
                        }
                        Button("Delete section", systemImage: "trash", role: .destructive) { deleting = name }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Color.faint)
                            .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(name) options")
                }
            }.padding(.top, 24).listRowSeparator(.hidden)
        }
        ForEach(rows) { item in
            block(item, list: list)
        }.onMove { offsets, target in
            var moved = rows
            moved.move(fromOffsets: offsets, toOffset: target)
            let ids = Set(rows.map(\.id))
            change { current in
                var iterator = moved.makeIterator()
                current.items = current.items.map { row in
                    ids.contains(row.id) ? iterator.next() ?? row : row
                }
            }
        }
        if !name.isEmpty, adding == .section(name) {
            inlineEntry(list, at: .section(name))
        }
        if list.kind == .schedule, let linked,
            let candidate = linked.items.first(where: { source in
                !source.checked && !skipped.contains(source.id) && !list.items.contains { $0.linkedItemID == source.id }
                    && ListPlanning.matches(day: name, item: source)
            })
        {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles")
                    Text("From \(linked.title)")
                }
                    .font(.nest(15, .semibold)).foregroundStyle(Color.violet)
                HStack {
                    Text(ListPlanning.time(in: candidate.detail)).foregroundStyle(Color.muted)
                    Text(candidate.title)
                }.font(.nest(16, .semibold))
                HStack {
                    Button("Link to this day") {
                        let copy = ListItem(
                            title: candidate.title, section: name,
                            detail: ListPlanning.time(in: candidate.detail), linkedItemID: candidate.id)
                        change { $0.items.append(copy) }
                    }.buttonStyle(.borderedProminent).tint(.ink).foregroundStyle(Color.paper)
                    Button("Skip") { skipped.insert(candidate.id) }.buttonStyle(.bordered).tint(.ink)
                }.buttonBorderShape(.capsule).font(.nest(14, .semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .listFieldStyle().padding(.vertical, 5).listRowSeparator(.hidden)
        }
    }

    private func itemRow(_ item: ListItem, list: NestList) -> some View {
        let scheduled = list.kind == .schedule
        let original = item.linkedItemID.flatMap { key in linked?.items.first { $0.id == key } }
        return HStack(spacing: 14) {
            if scheduled {
                Text(item.detail.isEmpty ? String(localized: "All day") : item.detail).font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    .frame(width: 56, alignment: .leading)
            } else {
                Button {
                    change { current in
                        if let index = current.items.firstIndex(where: { $0.id == item.id }) {
                            current.items[index].checked.toggle()
                        }
                    }
                } label: {
                    Tick(item.checked).frame(width: 22, height: 44)
                }.accessibilityLabel(item.checked ? "Uncheck \(item.title)" : "Check \(item.title)")
            }
            if editing == item.id {
                CommitField(
                    String(localized: "Item"), text: item.title, id: .block(item.id), focus: $focus,
                    save: { value in
                        guard !value.listTrimmed.isEmpty else { return }
                        change { $0.items[id: item.id]?.title = value.listTrimmed }
                    },
                    onReturn: { focus = nil },
                    // An entry left without text is a deleted line, as in Apple Notes.
                    onEnd: { value in
                        if value.listTrimmed.isEmpty, self.list?.items[id: item.id] != nil { remove(item) }
                    }
                )
                .font(.nest(17, .regular)).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                // Not in `onAppear`: a row put back by Undo isn't ready for the keyboard yet.
                .task {
                    // iOS 27 can drop the request for a row that Undo has put back, so ask until it's taken.
                    for _ in 0..<10 where focus != .block(item.id) {
                        focus = .block(item.id)
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    }
                }
                Button("Details", systemImage: "info.circle") {
                    focus = nil
                    editor = .item(self.list?.items[id: item.id] ?? item)
                }.labelStyle(.iconOnly).font(.system(size: 20)).foregroundStyle(Color.violet)
            } else {
            Button {
                if scheduled || original != nil {
                    var current = item
                    if let original { current.title = original.title }
                    editor = .item(current)
                } else {
                    editing = item.id
                }
            } label: {
                // A short detail such as an amount goes to the right edge, where a column of them is easy to scan.
                let amount = !scheduled && item.detail.count <= 12
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(original?.title ?? item.title)
                            .font(.nest(17, .regular))
                            .foregroundStyle(item.checked ? Color.muted : Color.ink)
                        if !scheduled && !amount && !item.detail.isEmpty {
                            Text(item.detail).font(.nest(13)).foregroundStyle(Color.muted)
                        }
                        if !item.source.isEmpty {
                            Text(
                                [String(localized: "Household memory"), "Household memory"].contains(item.source)
                                    || store.board.lists.contains { $0.title == item.source }
                                    ? String(localized: "From \(item.source)") : item.source
                            )
                            .font(.nest(13)).foregroundStyle(Color.muted)
                        }
                    }
                    Spacer(minLength: 0)
                    if amount && !item.detail.isEmpty {
                        Text(item.detail).font(.nest(14, .regular)).foregroundStyle(Color.muted).lineLimit(1).layoutPriority(1)
                    }
                }.frame(maxWidth: .infinity, minHeight: scheduled ? 42 : 48, alignment: .leading).contentShape(Rectangle())
            }
            }
            if original != nil || !item.source.isEmpty {
                Image(systemName: original != nil ? "link" : "sparkles")
                    .foregroundStyle(Color.violet).font(.system(size: 13))
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
            Button("Edit", systemImage: "pencil") { editor = .item(item) }.tint(.violet)
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editor = .item(item) }
            if linked?.kind == .schedule {
                Button("Add to schedule", systemImage: "calendar.badge.plus") { editor = .schedule(item) }
            }
            Button("Turn into a task", systemImage: "checklist") {
                store.board.tasks.append(
                    NestTask(title: item.title, owner: store.me, listID: id, personal: list.personal))
                promoted = true
            }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
        }
    }

    @ViewBuilder private func completed(_ list: NestList) -> some View {
        Button {
            withAnimation { expanded.toggle() }
        } label: {
            let title: LocalizedStringKey =
                switch list.kind {
                case .packing: "\(list.checkedCount) packed"
                case .groceries: "\(list.checkedCount) in the basket"
                default: "\(list.checkedCount) completed"
                }
            HStack(spacing: 14) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium))
                    .rotationEffect(.degrees(expanded ? 90 : 0)).frame(width: 22)
                Text(title).font(.nest(15, .regular))
                Spacer()
            }
            .foregroundStyle(Color.faint).frame(minHeight: 44).contentShape(Rectangle())
        }.listRowSeparator(.hidden)
        if expanded {
            ForEach(list.items.filter(\.checked)) { item in itemRow(item, list: list) }
        }
    }

    @ViewBuilder private func suggestions(_ list: NestList) -> some View {
        if list.isChristmas || list.kind == .template {
            ActionLink(list.isChristmas ? "Plan next Christmas" : "Use template", icon: "sparkles") { editor = .copy }
        }
        if list.kind == .packing && store.board.useSuggestions,
            let suggestion = ListPlanning.repeatedItem(
                in: store.board.lists, memories: store.board.memories, subject: id,
                excluded: Set(dismissedHints.split(separator: ",").map(String.init)))
        {
            Button {
                go(.memory)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles").foregroundStyle(Color.violet)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Remember for next time?").font(.nest(15, .medium))
                        Text(suggestion.text).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                    }
                }.panel().padding(.vertical, 10)
            }.listRowSeparator(.hidden)
        }
    }

    @ViewBuilder private func options(_ list: NestList) -> some View {
        if openPage == nil { Button("Ask Huushold", systemImage: "sparkles") { store.ask(list: id) } }
        if !list.personal {
            Button("Household settings", systemImage: "person.badge.plus") { store.showSettings = true }
        }
        Button("Rename", systemImage: "pencil") { editor = .rename }
        if list.linkedID == nil {
            Picker("Type", systemImage: list.kindIcon, selection: Binding(get: { list.kind }, set: { kind in change { $0.kind = kind } })) {
                ForEach(ListKind.allCases, id: \.self) { Label($0.nestName, systemImage: $0.nestIcon).tag($0) }
            }.pickerStyle(.menu)
            Toggle(
                "Only me", systemImage: "lock",
                isOn: Binding(
                    get: { list.personal },
                    set: { on in
                        change {
                            $0.personal = on
                            $0.useForSuggestions = !on
                        }
                    }))
        }
        if list.archived == nil {
            Button(list.pinned ? "Unpin" : "Pin note", systemImage: "pin") { change { $0.pinned.toggle() } }
        }
        Button("Paste from Apple Notes", systemImage: "doc.on.clipboard") { editor = .paste }
        Button("Reorder", systemImage: "line.3.horizontal") { sorting = .active }
        if list.kind != .schedule {
            Button(
                list.checkedToBottom ? "Keep checked items in place" : "Move checked to bottom",
                systemImage: "arrow.down"
            ) {
                change { $0.checkedToBottom.toggle() }
            }
            Button("Uncheck all", systemImage: "circle") {
                change { value in
                    for i in value.items.indices { value.items[i].checked = false }
                }
            }
            if linked == nil {
                Button("Link a schedule", systemImage: "calendar.badge.plus") { editor = .link }
            }
        }
        Button(list.kind == .template ? "Use template" : "Make a copy", systemImage: "square.on.square") {
            editor = .copy
        }
        if !list.personal {
            Button(
                list.useForSuggestions ? "Exclude from suggestions" : "Use for suggestions",
                systemImage: "sparkle.magnifyingglass"
            ) {
                change { $0.useForSuggestions.toggle() }
            }
        }
        Button("History", systemImage: "clock.arrow.circlepath") { showHistory = true }
        Divider()
        if list.archived != nil {
            Button("Move back to Notes", systemImage: "tray.and.arrow.up") { store.unarchive(id) }
        } else if store.board.lists[id: id] != nil {
            Button("Archive note", systemImage: "archivebox") {
                store.archive(id)
                dismiss()
            }
        }
        Button("Delete note", systemImage: "trash", role: .destructive) { confirmingDelete = true }
    }

    /// Undo for the last change made on this screen.
    @ViewBuilder private func undoBar(_ list: NestList) -> some View {
        if previous != nil && expected == list {
            HStack {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    if let previous { change { $0 = previous } }
                    self.previous = nil
                }
                Spacer()
                Button("Dismiss", systemImage: "xmark") { previous = nil }.labelStyle(.iconOnly)
            }
            .font(.nest(14, .semibold)).foregroundStyle(Color.violet)
            .padding(.horizontal, 24).padding(.vertical, 10).background(Color.snow)
        }
    }

    /// A new item typed in place, like Reminders. Return adds it and starts the
    /// next; return on an empty row or tapping away ends. Pasted lines become items.
    private func inlineEntry(_ list: NestList, at spot: AddSpot) -> some View {
        HStack(spacing: 14) {
            if list.kind == .schedule {
                Text("All day").font(.nest(14, .regular)).foregroundStyle(Color.muted).frame(width: 56, alignment: .leading)
            } else {
                Tick(false).accessibilityHidden(true)
            }
            TextField(list.kind == .schedule ? "New plan" : "New item", text: $draft, axis: .vertical)
                .lineLimit(1...4).font(.nest(17, .regular)).focused($typing)
                .accessibilityIdentifier("quick.item")
                .onChange(of: draft) { _, value in
                    if value.contains(where: \.isNewline) { commit(list, at: spot) }
                }
            if !draft.listTrimmed.isEmpty {
                Button("Details", systemImage: "info.circle") {
                    editor = .item(ListItem(title: draft.listTrimmed, section: spot.section))
                    draft = ""
                    adding = nil
                }
                .labelStyle(.iconOnly).font(.system(size: 20)).foregroundStyle(Color.violet)
            }
            DictationButton(text: $draft)
        }
        .buttonStyle(.plain)
        .frame(minHeight: 54)
        .onAppear {
            guard opening else { return }
            opening = false
            typing = true
        }
        .onChange(of: typing) { _, now in
            guard !now else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !typing, adding == spot else { return }
                if !draft.listTrimmed.isEmpty { commit(list, at: spot) }
                adding = nil
            }
        }
    }

    /// A new heading, named in place. Return makes the section and starts its first item.
    private var newSection: some View {
            TextField(String(localized: "Section name, e.g. \(store.me)"), text: $sectionDraft)
                .font(.heading).tracking(-0.3).focused($naming).submitLabel(.done)
                .onSubmit { createSection() }
                .accessibilityIdentifier("section.name")
                .frame(minHeight: 44).padding(.top, 24).listRowSeparator(.hidden)
                .onAppear {
                    guard opening else { return }
                    opening = false
                    naming = true
                }
                .onChange(of: naming) { _, now in
                    guard !now else { return }
                    Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        if !naming, addingSection { createSection() }
                    }
                }
    }

    /// What else a note can hold, beside "Add an item".
    private func addTools(_ list: NestList) -> some View {
        HStack(spacing: 0) {
            Button("Text", systemImage: "text.alignleft") { startText(list) }.accessibilityIdentifier("text.add")
            Button("Table", systemImage: "tablecells") { addTable(list) }.accessibilityIdentifier("table.add")
            Button("Section", systemImage: "textformat.size") {
                commitPending()
                sectionDraft = ""
                opening = true
                addingSection = true
            }.accessibilityIdentifier("section.add")
        }
        .buttonStyle(NoteTool()).padding(.trailing, -11)
    }

    @ViewBuilder private func block(_ item: ListItem, list: NestList) -> some View {
        if let table = item.table {
            TableBlock(
                itemID: item.id, table: table, focus: $focus,
                update: { edit in
                    change { if $0.items[id: item.id]?.table != nil { edit(&$0.items[id: item.id]!.table!) } }
                },
                delete: { remove(item) })
        } else if item.style == .text {
            textBlock(item, list: list)
        } else if let link = item.link {
            WebCard(link: link) {
                Menu {
                    LinkMenuItems(link: link)
                    Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
                } label: { CardIcon("ellipsis") }.accessibilityLabel("Options for \(link.title)")
            }.padding(.vertical, 5)
        } else {
            itemRow(item, list: list)
        }
    }

    /// A paragraph or more of free text, typed on the page.
    /// `new` marks text that isn't in the note yet: its first words add it.
    private func textBlock(_ item: ListItem, list: NestList, new: NewText? = nil) -> some View {
        CommitField(
            String(localized: "Write something"), text: list.items[id: item.id]?.title ?? "", id: .block(item.id), focus: $focus,
            save: { value in
                change {
                    if $0.items[id: item.id] != nil {
                        $0.items[id: item.id]?.title = value
                    } else if let new, !value.listTrimmed.isEmpty {
                        // Not `newText`: by the time a field that lost focus saves, that may be cleared.
                        var added = item
                        added.title = value
                        let place = $0.items.firstIndex { $0.id == new.after }
                        $0.items.insert(added, at: place.map { $0 + 1 } ?? (new.after == nil ? 0 : $0.items.count))
                    }
                }
            },
            onEnd: { value in
                if value.listTrimmed.isEmpty, self.list?.items[id: item.id] != nil { remove(item) }
            }
        )
        .font(.nest(17, .regular)).lineSpacing(3).padding(.vertical, 8)
        .accessibilityIdentifier("note.body")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { remove(item) }
            Button("Checklist", systemImage: "checklist") { makeChecklist(item) }.tint(.violet)
        }
    }

    /// New things go at the end, which is inside the last section if there are any.
    private func end(of list: NestList) -> AddSpot { list.allHeadings.last.map { .section($0) } ?? .end }

    private func startText(_ list: NestList) {
        commitPending()
        let item = ListItem.text("", section: end(of: list).section)
        newText = NewText(item: item, after: list.items.last?.id)
        Task { focus = .block(item.id) }
    }

    private func addTable(_ list: NestList) {
        commitPending()
        let table = NestTable()
        let item = ListItem.table(table, section: end(of: list).section)
        change { $0.items.append(item) }
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            focus = .cell(item.id, row: table.rows[0].id, column: table.columns[0].id)
        }
    }

    /// Each line of the text becomes a checklist entry in its place.
    private func makeChecklist(_ item: ListItem) {
        focus = nil
        change { list in
            guard let index = list.items.firstIndex(where: { $0.id == item.id }) else { return }
            let entries = ListPlanning.parse(list.items[index].title, kind: .checklist, section: item.section)
            list.items.replaceSubrange(index...index, with: entries)
        }
    }

    private func createSection() {
        let name = sectionDraft.listTrimmed
        addingSection = false
        sectionDraft = ""
        guard !name.isEmpty, let list else { return }
        if !list.allHeadings.contains(name) {
            change { $0.sections = $0.allHeadings + [name] }
        }
        startAdding(at: .section(name))
    }

    private func renameSection(_ old: String, to new: String) {
        let name = new.listTrimmed
        guard !name.isEmpty, name != old else { return }
        change { list in
            let order = list.allHeadings
            for index in list.items.indices where list.items[index].section == old { list.items[index].section = name }
            var renamed = [String]()
            for heading in order.map({ $0 == old ? name : $0 }) where !renamed.contains(heading) { renamed.append(heading) }
            list.sections = renamed
        }
    }

    private func deleteSection(_ name: String, items: Bool) {
        if adding == .section(name) { adding = nil }
        change { list in
            let order = list.allHeadings.filter { $0 != name }
            if items {
                list.items.removeAll { $0.section == name }
            } else {
                for index in list.items.indices where list.items[index].section == name { list.items[index].section = "" }
            }
            list.sections = order
        }
    }

    /// Saves what was typed in an open item row before starting something else.
    private func commitPending() {
        if let spot = adding, let list, !draft.listTrimmed.isEmpty { commit(list, at: spot) }
        adding = nil
    }

    private func startAdding(at spot: AddSpot) {
        if adding != nil, !draft.listTrimmed.isEmpty, let list { commit(list, at: adding ?? spot) }
        focus = nil
        draft = ""
        adding = spot
        opening = true
        typing = true
    }

    private func commit(_ list: NestList, at spot: AddSpot) {
        let items = ListPlanning.parse(draft, kind: list.kind, section: spot.section)
        draft = ""
        if items.isEmpty {
            adding = nil
            typing = false
        } else {
            append(items)
        }
    }

    private func change(_ update: (inout NestList) -> Void) {
        guard let index = store.board.lists.firstIndex(where: { $0.id == id }) else {
            guard var note = store.newNote, note.id == id else { return }
            update(&note)
            guard note != store.newNote else { return }
            if note.title.listTrimmed.isEmpty { note.title = String(localized: "New note") }
            store.board.lists.insert(note, at: 0)
            store.newNote = nil
            return
        }
        var next = store.board.lists[index]
        let before = next
        update(&next)
        guard next != store.board.lists[index] else { return }
        previous = before
        expected = next
        store.board.lists[index] = next
    }

    private func remove(_ item: ListItem) {
        change { $0.items.removeAll { $0.id == item.id } }
        // Clear links that pointed at the removed item, so their titles can be edited again.
        var lists = store.board.lists
        for index in lists.indices {
            for row in lists[index].items.indices where lists[index].items[row].linkedItemID == item.id {
                lists[index].items[row].linkedItemID = nil
            }
        }
        if lists != store.board.lists { store.board.lists = lists }
    }

    private func append(_ items: [ListItem]) {
        guard !items.isEmpty else { return }
        change { current in
            for item in items { ListPlanning.append(item, to: &current.items, kind: current.kind) }
        }
    }

    private func deleteList(_ list: NestList) {
        store.deleteNote(id)
        dismiss()
    }

    private func go(_ route: Route) {
        if let openPage { openPage(route) } else { store.path.append(route) }
    }

    private func openNewList() {
        guard let key = openAfterSheet else { return }
        openAfterSheet = nil
        go(.list(key))
    }

    @ViewBuilder private func sheetContent(_ sheet: ListSheet, list: NestList) -> some View {
        switch sheet {
        case .item(let item):
            ListItemEditor(item: item, list: list) { value in
                change { current in
                    if let row = current.items.firstIndex(where: { $0.id == value.id }) {
                        current.items[row] = value
                    } else {
                        ListPlanning.append(value, to: &current.items, kind: current.kind)
                    }
                }
            }
        case .paste:
            ListPasteSheet(kind: list.kind, add: append)
        case .rename:
            ListRenameSheet(title: list.title) { newTitle in change { $0.title = newTitle } }
        case .copy:
            ListCopySheet(source: list, linked: linked) { openAfterSheet = $0 }
        case .link:
            ListLinkSheet(source: list) { openAfterSheet = $0 }
        case .schedule(let item):
            if let linked {
                let draft = ListItem(
                    title: item.title, detail: ListPlanning.time(in: item.detail), linkedItemID: item.id)
                ListItemEditor(item: draft, list: linked) { value in
                    guard let index = store.board.lists.firstIndex(where: { $0.id == linked.id }) else { return }
                    store.board.lists[index].items.append(value)
                    openAfterSheet = linked.id
                }
            }
        }
    }
}

/// One of the quiet icons beside "Add an item".
private struct NoteTool: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(.system(size: 17)).foregroundStyle(Color.muted)
            .frame(width: 44, height: 44).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.5 : 1)
    }
}
