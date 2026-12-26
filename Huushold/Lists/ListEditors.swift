import SwiftUI

struct ListItemEditor: View {
    @State var item: ListItem
    let list: NestList
    var save: (ListItem) -> Void

    var body: some View {
        let scheduled = list.kind == .schedule
        let editing = list.items.contains { $0.id == item.id }
        let groups = list.allHeadings
        LibrarySheetFrame(
            heading: editing ? "Edit item" : scheduled ? "Add a plan" : "Add an item",
            action: editing ? "Save changes" : "Add to note", disabled: item.title.listTrimmed.isEmpty
        ) {
            item.title = item.title.listTrimmed
            item.section = item.section.listTrimmed
            item.detail = item.detail.listTrimmed
            save(item)
        } content: {
            TextField(scheduled ? "Plan" : "Item", text: $item.title, axis: .vertical)
                .disabled(item.linkedItemID != nil).listFieldStyle()
            if item.linkedItemID != nil {
                Text("The title comes from the linked checklist.").font(.nest(13)).foregroundStyle(Color.muted)
            }
            HStack {
                TextField(scheduled ? "Day, e.g. Friday 25 Dec" : "Heading (optional)", text: $item.section)
                if !groups.isEmpty {
                    Menu("Choose heading", systemImage: "chevron.down") {
                        ForEach(groups, id: \.self) { name in
                            Button(name) { item.section = name }
                        }
                    }.labelStyle(.iconOnly)
                }
            }.listFieldStyle()
            TextField(
                scheduled ? "Time, e.g. 10:00 (optional)" : "Detail, quantity or date (optional)", text: $item.detail
            )
            .listFieldStyle()
            if !scheduled { Toggle("Completed", isOn: $item.checked) }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ListPasteSheet: View {
    let kind: ListKind
    var add: ([ListItem]) -> Void
    @State private var text = ""

    var body: some View {
        let items = ListPlanning.parse(text, kind: kind)
        LibrarySheetFrame(
            heading: "Paste from Apple Notes", action: items.count == 1 ? "Add 1 item" : "Add \(items.count) items",
            disabled: items.isEmpty
        ) {
            add(items)
        } content: {
            PasteButton(payloadType: String.self) { parts in text = parts.joined(separator: "\n") }
            TextField("One item on each line", text: $text, axis: .vertical).lineLimit(5...10).listFieldStyle()
            Text("Huushold keeps checkmarks. End section headings with a colon.").font(.nest(14)).foregroundStyle(
                Color.muted)
        }
    }
}

struct ListRenameSheet: View {
    @State var title: String
    var save: (String) -> Void

    var body: some View {
        LibrarySheetFrame(heading: "Rename note", action: "Save", disabled: title.listTrimmed.isEmpty) {
            save(title.listTrimmed)
        } content: {
            TextField("Note name", text: $title).listFieldStyle()
        }.presentationDetents([.medium])
    }
}

struct ListLinkSheet: View {
    @Environment(NestStore.self) private var store
    let source: NestList
    var open: (UUID) -> Void
    @State private var selection: UUID?
    @State private var title = ""

    private var choices: [NestList] {
        store.board.openLists.filter { $0.kind == .schedule && $0.linkedID == nil && $0.personal == source.personal }
    }

    var body: some View {
        LibrarySheetFrame(
            heading: "Link a schedule", action: selection == nil ? "Create and link" : "Link schedule",
            icon: "link", disabled: selection == nil && title.listTrimmed.isEmpty
        ) {
            var lists = store.board.lists
            guard let index = lists.firstIndex(where: { $0.id == source.id && $0.linkedID == nil }) else { return }
            if let selection {
                guard
                    let target = lists.firstIndex(where: {
                        $0.id == selection && $0.linkedID == nil && $0.personal == source.personal
                    })
                else { return }
                lists[target].linkedID = source.id
                lists[index].linkedID = selection
                store.board.lists = lists
                open(selection)
            } else {
                let schedule = NestList(
                    title: title.listTrimmed, kind: .schedule, personal: source.personal,
                    useForSuggestions: source.useForSuggestions, linkedID: source.id)
                lists[index].linkedID = schedule.id
                lists.insert(schedule, at: 0)
                store.board.lists = lists
                open(schedule.id)
            }
        } content: {
            Text("Connect \(source.title) to a day-by-day plan. Hold any checklist item to put it on the schedule.")
                .font(.nest(15)).foregroundStyle(Color.muted)
            if !choices.isEmpty {
                Picker("Schedule", selection: $selection) {
                    Text("New schedule").tag(UUID?.none)
                    ForEach(choices) { value in Text(value.title).tag(Optional(value.id)) }
                }.pickerStyle(.inline)
            }
            if selection == nil { TextField("Schedule name", text: $title).listFieldStyle() }
        }
        .onAppear { if title.isEmpty { title = ListPlanning.scheduleName(source.title) } }
    }
}

struct ListCopySheet: View {
    @Environment(NestStore.self) private var store
    let sources: [NestList]
    let year: Int?
    var open: (UUID) -> Void
    @State private var keep: Set<UUID>
    @State private var title: String
    @State private var paired: Bool

    init(source: NestList, linked: NestList?, open: @escaping (UUID) -> Void) {
        let lists = [source, linked].compactMap { $0 }
        sources = lists
        self.open = open
        let target = source.isChristmas ? ListPlanning.nextYear(source.title) : nil
        year = target
        _paired = State(initialValue: source.isChristmas && linked != nil)
        _title = State(
            initialValue: target == nil ? "\(source.title) copy" : ListPlanning.redated(source.title, year: target))
        _keep = State(initialValue: Set(lists.flatMap(\.items).map(\.id)))
    }

    var body: some View {
        let included = paired ? sources : [sources[0]]
        LibrarySheetFrame(
            heading: year == nil ? "Reuse a note" : "Next Christmas",
            action: paired ? "Create two notes" : "Create note", icon: "square.on.square",
            disabled: title.listTrimmed.isEmpty
        ) {
            let copies = ListPlanning.copies(of: included, keeping: keep, title: title.listTrimmed, year: year)
            store.board.lists.insert(contentsOf: copies, at: 0)
            open(copies[0].id)
        } content: {
            Text("Choose what to reuse. Copies start unchecked and your originals stay as they are.")
                .font(.nest(15)).foregroundStyle(Color.muted)
            TextField("New note name", text: $title).listFieldStyle()
            if sources.count == 2 { Toggle("Copy the linked note too", isOn: $paired) }
            ForEach(included) { list in
                VStack(alignment: .leading, spacing: 4) {
                    Label(ListPlanning.redated(list.title, year: year), systemImage: list.kind.nestIcon)
                        .font(.nest(18, .medium))
                    ForEach(list.items) { row in
                        let detail = [row.section, row.detail].filter { !$0.isEmpty }.joined(separator: " · ")
                        LibraryChoice(
                            title: row.label, note: ListPlanning.redated(detail, year: year),
                            selected: keep.contains(row.id)
                        ) {
                            if !keep.insert(row.id).inserted { keep.remove(row.id) }
                        }
                    }
                }
            }
        }
    }
}

struct LibraryChoice: View {
    var title: String
    var note: String
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Tick(selected)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nest(16, .semibold))
                    if !note.isEmpty { Text(note).font(.nest(13)).foregroundStyle(Color.muted) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 50).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
