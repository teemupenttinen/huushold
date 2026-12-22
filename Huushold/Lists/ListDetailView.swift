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
    @State private var addingSection = false
    @State private var sectionDraft = ""
    @FocusState private var naming: Bool
    @State private var renaming: String?
    @State private var newName = ""
    @State private var deleting: String?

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

    private var list: NestList? { store.board.lists.first { $0.id == id } }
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
                                Menu("List options", systemImage: "ellipsis") { options(list) }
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
                        Button("Delete list", role: .destructive) { deleteList(list) }
                    } message: {
                        Text("This removes all its entries. Linked lists will stay.")
                    }
                    .sheet(isPresented: $showHistory) {
                        NavigationStack {
                            HistoryView(matching: ["list-\(list.id)", "entry-\(list.id)-"], title: list.title)
                                .toolbar { Button("Done") { showHistory = false } }
                        }
                    }
                    .alert("Added to Today", isPresented: $promoted) {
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
                        "Delete \(deleting ?? "section")?",
                        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                        titleVisibility: .visible
                    ) {
                        if let deleting {
                            let count = list.items.filter { $0.section == deleting }.count
                            if count > 0 {
                                Button("Keep its items") { deleteSection(deleting, items: false) }
                            }
                            Button(count > 0 ? "Delete with \(count) item\(count == 1 ? "" : "s")" : "Delete section", role: .destructive) {
                                deleteSection(deleting, items: true)
                            }
                        }
                    } message: {
                        Text("Kept items move to the top of the list.")
                    }
            } else {
                ContentUnavailableView("List unavailable", systemImage: "list.bullet")
            }
        }
        .background(Color.snow).foregroundStyle(Color.ink)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func contents(_ list: NestList) -> some View {
        let moveChecked = list.checkedToBottom && list.kind != .schedule
        let visible = list.items.filter { !moveChecked || !$0.checked }
        let sections = list.headings(for: visible)
        return List {
            Group {
                summary(list)
                if visible.isEmpty {
                    if list.items.isEmpty {
                        Text(
                            list.kind == .schedule
                                ? "Add a day and your first plan below."
                                : "Add your first item, or paste a list from Notes."
                        )
                        .foregroundStyle(Color.muted).padding(.vertical, 16)
                    } else {
                        Label(list.kind == .packing ? "All packed!" : "All done!", systemImage: "checkmark.seal.fill")
                            .font(.display(21)).foregroundStyle(Color.violet).padding(.vertical)
                    }
                }
                ForEach(sections, id: \.self) { name in
                    section(name, rows: visible.filter { $0.section == name }, list: list)
                }
                if adding == .end {
                    inlineEntry(list, at: .end)
                } else {
                    AddRow(list.kind == .schedule ? "Add a plan" : "Add an item") {
                        if list.kind == .schedule {
                            editor = .item(ListItem(title: ""))
                        } else {
                            // Like Reminders: with sections, the new item goes into the last one.
                            startAdding(at: list.allHeadings.last.map { .section($0) } ?? .end)
                        }
                    }
                    .accessibilityIdentifier("list.add").listRowSeparator(.hidden)
                }
                if list.kind != .schedule {
                    newSection(list)
                }
                if moveChecked && list.checkedCount > 0 {
                    completed(list)
                }
                suggestions(list)
            }
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(Color.hairline)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 36 }
            .alignmentGuide(.listRowSeparatorTrailing) { d in d.width }
            .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .animation(.snappy, value: list.checkedCount)
        .environment(\.editMode, $sorting)
        .sensoryFeedback(.success, trigger: list.checkedCount) { old, new in
            old < new && new == list.items.count
        }
    }

    private func summary(_ list: NestList) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(list.title).font(.display(38)).tracking(-0.9).fixedSize(horizontal: false, vertical: true)
            HStack {
                let suffix = list.kind == .packing ? "packed" : list.kind == .groceries ? "in the basket" : "done"
                Text(
                    [
                        list.kind == .schedule || list.items.isEmpty
                            ? "" : "\(list.checkedCount) of \(list.items.count) \(suffix)",
                        list.personal ? "Only you" : "",
                    ].filter { !$0.isEmpty }.joined(separator: " · ")
                )
                .font(.nest(14, .regular)).foregroundStyle(Color.muted)
                Spacer()
                if let linked {
                    Button {
                        store.path.append(.list(linked.id))
                    } label: {
                        Label(
                            linked.kind == .schedule ? "Schedule" : linked.title,
                            systemImage: linked.kind == .schedule ? "calendar" : linked.kind.nestIcon
                        )
                        .font(.nest(15, .medium)).foregroundStyle(Color.violet).lineLimit(1)
                    }.buttonStyle(.plain)
                }
            }
        }.padding(.top, 4).padding(.bottom, 8).listRowSeparator(.hidden)
    }

    @ViewBuilder private func section(_ name: String, rows: [ListItem], list: NestList) -> some View {
        if !name.isEmpty {
            HStack {
                Text(name).font(.nest(18, .medium))
                Spacer()
                Button {
                    startAdding(at: .section(name))
                } label: {
                    Image(systemName: "plus").font(.system(size: 15)).foregroundStyle(Color.muted)
                        .frame(width: 38, height: 40)
                }.accessibilityLabel("Add to \(name)").buttonStyle(.plain)
                if list.kind != .schedule {
                    Menu {
                        Button("Rename section", systemImage: "pencil") {
                            newName = name
                            renaming = name
                        }
                        Button("Delete section", systemImage: "trash", role: .destructive) { deleting = name }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Color.muted)
                            .frame(width: 32, height: 40)
                    }
                    .accessibilityLabel("\(name) options")
                }
            }.padding(.top, 18).listRowSeparator(.hidden)
        }
        ForEach(rows) { item in
            itemRow(item, list: list)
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
                Label("From \(linked.title)", systemImage: "sparkles")
                    .font(.nest(15, .semibold)).foregroundStyle(Color.violet)
                HStack {
                    Text(ListPlanning.time(in: candidate.detail)).foregroundStyle(Color.violet)
                    Text(candidate.title)
                }.font(.nest(16, .semibold))
                HStack {
                    Button("Link to this day") {
                        let copy = ListItem(
                            title: candidate.title, section: name,
                            detail: ListPlanning.time(in: candidate.detail), linkedItemID: candidate.id)
                        change { $0.items.append(copy) }
                    }.buttonStyle(.borderedProminent).tint(.ink).foregroundStyle(Color.paper)
                    Button("Skip") { skipped.insert(candidate.id) }.buttonStyle(.bordered)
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
                Text(item.detail.isEmpty ? "All day" : item.detail).font(.nest(14, .regular)).foregroundStyle(Color.muted)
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
            Button {
                var current = item
                if let original { current.title = original.title }
                editor = .item(current)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(original?.title ?? item.title)
                        .font(.nest(16, .regular))
                        .foregroundStyle(item.checked ? Color.muted : Color.ink)
                    if !scheduled && !item.detail.isEmpty {
                        Text(item.detail).font(.nest(13)).foregroundStyle(Color.muted)
                    }
                    if !item.source.isEmpty {
                        Text(
                            item.source == "Household memory" || store.board.lists.contains { $0.title == item.source }
                                ? "From \(item.source)" : item.source
                        )
                        .font(.nest(13)).foregroundStyle(Color.muted)
                    }
                }.frame(maxWidth: .infinity, minHeight: scheduled ? 40 : 54, alignment: .leading).contentShape(Rectangle())
            }
            if original != nil || !item.source.isEmpty {
                Image(systemName: original != nil ? "link" : "sparkles")
                    .foregroundStyle(Color.violet).font(.system(size: 13))
            }
        }
        .buttonStyle(.plain)
        .listRowSeparator(scheduled ? .hidden : .visible, edges: .bottom)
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
            let name = list.kind == .packing ? "Packed" : list.kind == .groceries ? "In the basket" : "Completed"
            Label("\(name)  \(list.checkedCount)", systemImage: expanded ? "chevron.down" : "chevron.right")
                .font(.nest(15, .regular)).foregroundStyle(Color.muted).padding(.vertical, 14)
        }.listRowSeparator(.hidden)
        if expanded {
            ForEach(list.items.filter(\.checked)) { item in itemRow(item, list: list) }
        }
    }

    @ViewBuilder private func suggestions(_ list: NestList) -> some View {
        if list.isChristmas || list.kind == .template {
            Button(list.isChristmas ? "Plan next Christmas" : "Use template", systemImage: "sparkles") {
                editor = .copy
            }.font(.nest(15, .medium)).foregroundStyle(Color.violet).padding(.vertical, 8).listRowSeparator(.hidden)
        } else if linked == nil && list.kind == .checklist {
            Button("Link a schedule", systemImage: "calendar.badge.plus") { editor = .link }
                .font(.nest(15, .medium)).foregroundStyle(Color.violet).padding(.vertical, 8)
                .listRowSeparator(.hidden)
        }
        if list.kind == .packing && store.board.useSuggestions,
            let suggestion = ListPlanning.repeatedItem(
                in: store.board.lists, memories: store.board.memories, subject: id,
                excluded: Set(dismissedHints.split(separator: ",").map(String.init)))
        {
            Button {
                store.path.append(.memory)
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
        Button("Ask Huushold", systemImage: "sparkles") { store.ask(list: id) }
        if !list.personal {
            Button("Household settings", systemImage: "person.badge.plus") { store.showSettings = true }
        }
        Button("Rename", systemImage: "pencil") { editor = .rename }
        Button(list.pinned ? "Unpin" : "Pin list", systemImage: "pin") { change { $0.pinned.toggle() } }
        Button("Paste from Notes", systemImage: "doc.on.clipboard") { editor = .paste }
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
        Button("Delete list", systemImage: "trash", role: .destructive) { confirmingDelete = true }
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
                .lineLimit(1...4).font(.nest(16, .regular)).focused($typing)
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
        .onAppear { typing = true }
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

    /// "+ Add a section", which becomes a heading to name in place. Return makes
    /// the section and starts its first item.
    @ViewBuilder private func newSection(_ list: NestList) -> some View {
        if addingSection {
            TextField("Section name, e.g. \(store.me)", text: $sectionDraft)
                .font(.nest(18, .medium)).focused($naming).submitLabel(.done)
                .onSubmit { createSection() }
                .accessibilityIdentifier("section.name")
                .frame(minHeight: 44).padding(.top, 10).listRowSeparator(.hidden)
                .onAppear { naming = true }
                .onChange(of: naming) { _, now in
                    guard !now else { return }
                    Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        if !naming, addingSection { createSection() }
                    }
                }
        } else {
            Button {
                commitPending()
                sectionDraft = ""
                addingSection = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "rectangle.stack.badge.plus").font(.system(size: 16)).frame(width: 22)
                    Text("Add a section").font(.nest(16, .regular))
                    Spacer()
                }
                .foregroundStyle(Color.violet).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).listRowSeparator(.hidden)
            .accessibilityIdentifier("section.add")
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
        draft = ""
        adding = spot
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
        guard let index = store.board.lists.firstIndex(where: { $0.id == id }) else { return }
        var next = store.board.lists[index]
        previous = next
        update(&next)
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
        var lists = store.board.lists
        lists.removeAll { $0.id == id }
        for index in lists.indices where lists[index].linkedID == id {
            lists[index].linkedID = nil
            for row in lists[index].items.indices { lists[index].items[row].linkedItemID = nil }
        }
        store.board.lists = lists
        dismiss()
    }

    private func openNewList() {
        guard let key = openAfterSheet else { return }
        openAfterSheet = nil
        store.path.append(.list(key))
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
