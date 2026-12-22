import SwiftUI

struct ListsView: View {
    @Environment(NestStore.self) private var store
    @State private var search = ""
    @State private var sheet: LibrarySheet?
    @State private var created: UUID?
    @State private var editingPins = false
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    private enum LibrarySheet: String, Identifiable {
        case create, paste
        var id: String { rawValue }
    }

    private var results: [NestList] {
        let term = search.listTrimmed
        return store.board.lists.filter { list in
            term.isEmpty || list.title.localizedCaseInsensitiveContains(term)
                || list.items.contains {
                    $0.title.localizedCaseInsensitiveContains(term) || $0.section.localizedCaseInsensitiveContains(term)
                }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                PageHeader("Lists") {
                    Button {
                        withAnimation(.snappy) { searching.toggle() }
                        if searching { searchFocused = true } else { search = "" }
                    } label: {
                        Image(systemName: searching ? "xmark" : "magnifyingglass")
                            .font(.system(size: 19, weight: .regular)).frame(width: 40, height: 40)
                    }.accessibilityLabel(searching ? "Close search" : "Search all lists")
                    Button {
                        sheet = .create
                    } label: {
                        Image(systemName: "plus").font(.system(size: 19, weight: .medium)).foregroundStyle(Color.paper)
                            .frame(width: 42, height: 42).background(Color.ink, in: Circle())
                    }.accessibilityLabel("New list")
                }
                .buttonStyle(.plain)
                if searching { searchBar }
                if search.listTrimmed.isEmpty {
                    library
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else {
                    rows(results)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 6).padding(.bottom, 12)
        }
        .background(Color.snow)
        .foregroundStyle(Color.ink)
        .toolbar(.hidden, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            HStack {
                AccentLink("Paste from Notes", icon: "doc.on.clipboard") { sheet = .paste }
                Spacer()
            }
            .padding(.horizontal, 24).padding(.vertical, 6)
            .background(Color.snow)
        }
        .sheet(item: $sheet, onDismiss: openNewList) { action in
            ListComposer(paste: action == .paste) { created = $0 }
        }
    }

    private func openNewList() {
        guard let id = created else { return }
        created = nil
        search = ""
        store.path.append(.list(id))
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField("Search all lists", text: $search)
                .textInputAutocapitalization(.never).autocorrectionDisabled().focused($searchFocused)
            if !search.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { search = "" }
                    .labelStyle(.iconOnly).foregroundStyle(Color.muted)
            }
            DictationButton(text: $search)
        }
        .font(.nest(15, .regular)).padding(.leading, 16).padding(.trailing, 6).frame(minHeight: 48)
        .background(Color.field, in: Capsule())
    }

    @ViewBuilder private var library: some View {
        let pins = results.filter(\.pinned)
        let recent = results.filter { !$0.pinned && $0.kind != .packing }
        let packing = results.filter { $0.kind == .packing }
        if !pins.isEmpty || editingPins {
            VStack(alignment: .leading, spacing: 0) {
                NestHeading("Pinned") {
                    Button(editingPins ? "Done" : "Edit") { editingPins.toggle() }
                }
                if editingPins {
                    ForEach(results) { list in
                        Button {
                            togglePin(list.id)
                        } label: {
                            HStack(spacing: 14) {
                                Tick(list.pinned)
                                Text(list.title).font(.nest(16, .regular))
                                Spacer()
                            }.frame(minHeight: 52).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                } else {
                    rows(pins)
                }
            }
        }
        if !editingPins {
            VStack(alignment: .leading, spacing: 0) {
                if !pins.isEmpty { NestHeading("Recent") { EmptyView() } }
                rows(recent)
                Hairline(inset: 36)
                NavigationLink(value: Route.packing) {
                    LibraryRow(
                        title: "Packing lists",
                        subtitle: packing.isEmpty
                            ? "Plan a trip" : "\(packing.count) \(packing.count == 1 ? "trip" : "trips")",
                        icon: "folder")
                }.buttonStyle(.plain)
                Hairline(inset: 36)
                NavigationLink(value: Route.memory) {
                    LibraryRow(title: "Household memory", subtitle: "", icon: "sparkles")
                }.buttonStyle(.plain)
            }
        }
    }

    private func rows(_ lists: [NestList]) -> some View {
        VStack(spacing: 0) {
            ForEach(lists) { list in
                NavigationLink(value: Route.list(list.id)) {
                    LibraryRow(
                        title: list.title, subtitle: list.listSubtitle,
                        icon: list.personal ? "lock" : list.kind.nestIcon)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(list.pinned ? "Unpin" : "Pin list", systemImage: list.pinned ? "pin.slash" : "pin") {
                        togglePin(list.id)
                    }
                }
                if list.id != lists.last?.id { Hairline(inset: 36) }
            }
        }
    }

    private func togglePin(_ id: UUID) {
        guard let index = store.board.lists.firstIndex(where: { $0.id == id }) else { return }
        store.board.lists[index].pinned.toggle()
    }
}

/// A Paper list row: a line icon, the title, and a short count on the right.
struct LibraryRow: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular)).foregroundStyle(Color.ink)
                .frame(width: 22)
            Text(title).font(.nest(16, .regular)).foregroundStyle(Color.ink).lineLimit(1)
            Spacer(minLength: 8)
            Text(subtitle).font(.nest(13, .regular)).foregroundStyle(Color.muted).lineLimit(1)
        }
        .frame(minHeight: 60).contentShape(Rectangle())
    }
}

/// A shared sheet style for the review, import and memory flows.
struct LibrarySheetFrame<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var heading: String
    var action: String
    var icon: String = "checkmark"
    var disabled = false
    var onCommit: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(heading).font(.display(34)).tracking(-0.8)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        .frame(width: 36, height: 36).background(Color.field, in: Circle())
                }.accessibilityLabel("Close")
            }
            .padding(.horizontal, 20).padding(.top, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 6)
            }.scrollDismissesKeyboard(.interactively)
            PrimaryButton(action, icon: icon) {
                onCommit()
                dismiss()
            }
            .disabled(disabled).opacity(disabled ? 0.45 : 1)
            .padding(.horizontal, 20).padding(.bottom, 14)
        }
        .font(.nest(16)).foregroundStyle(Color.ink).tint(.violet).background(Color.snow)
    }
}

extension View {
    func listFieldStyle() -> some View {
        self.padding(.horizontal, 15).padding(.vertical, 14)
            .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ListComposer: View {
    @Environment(NestStore.self) private var store
    var paste: Bool
    var created: (UUID) -> Void
    @State private var title = ""
    @State private var bodyText = ""
    @State private var kind = ListKind.checklist
    @State private var personal = false
    @State private var pinned = false

    var body: some View {
        let items = ListPlanning.parse(bodyText, kind: kind)
        LibrarySheetFrame(
            heading: paste ? "Paste from Notes" : "New list", action: "Create list", icon: "plus",
            disabled: title.listTrimmed.isEmpty || (paste && items.isEmpty)
        ) {
            let list = NestList(
                title: title.listTrimmed, kind: kind, pinned: pinned, personal: personal,
                useForSuggestions: !personal, items: items)
            store.board.lists.insert(list, at: 0)
            created(list.id)
        } content: {
            TextField("List name", text: $title).font(.display(21)).listFieldStyle()
            HStack {
                Text("Type").font(.nest(16, .semibold))
                Spacer()
                Picker("Type", selection: $kind) {
                    ForEach(ListKind.allCases, id: \.self) { value in
                        Label(value.nestName, systemImage: value.nestIcon).tag(value)
                    }
                }.labelsHidden()
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(items.isEmpty ? "Items" : "\(items.count) \(items.count == 1 ? "item" : "items")").font(
                        .nest(18, .medium))
                    Spacer()
                    PasteButton(payloadType: String.self) { parts in
                        let text = parts.joined(separator: "\n")
                        bodyText = bodyText.isEmpty ? text : bodyText + "\n" + text
                    }.buttonBorderShape(.capsule)
                }
                TextField("One item per line", text: $bodyText, axis: .vertical)
                    .lineLimit(4...9).listFieldStyle()
                Text(
                    kind == .schedule
                        ? "Add a day on its own line, then a time and plan on each line below."
                        : "End a heading with a colon to group the items below it."
                )
                .font(.nest(13)).foregroundStyle(Color.muted)
            }
            Toggle("Pin this list", isOn: $pinned)
            Toggle("Only me", isOn: $personal)
            Text(
                personal
                    ? "This list stays in your personal space."
                    : "Everyone in the household can see and edit this list."
            )
            .font(.nest(13)).foregroundStyle(Color.muted)
        }
    }
}
