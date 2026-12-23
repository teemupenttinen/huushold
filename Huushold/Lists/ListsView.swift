import SwiftUI

struct ListsView: View {
    @Environment(NestStore.self) private var store
    @State private var search = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    /// Every note, pinned ones first.
    private var results: [NestList] {
        let term = search.listTrimmed
        let found = store.board.lists.filter { list in
            term.isEmpty || list.title.localizedCaseInsensitiveContains(term)
                || list.items.contains { $0.contains(term) }
        }
        return found.filter(\.pinned) + found.filter { !$0.pinned }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: .sectionGap) {
                PageHeader("Notes") {
                    Button {
                        withAnimation(.snappy) { searching.toggle() }
                        if searching { searchFocused = true } else { search = "" }
                    } label: {
                        Image(systemName: searching ? "xmark" : "magnifyingglass")
                            .font(.system(size: 19, weight: .regular)).frame(width: 40, height: 40)
                    }.accessibilityLabel(searching ? "Close search" : "Search all notes")
                    Menu {
                        Button("Packing lists", systemImage: "suitcase") { store.path.append(.packing) }
                        Button("Household memory", systemImage: "sparkles") { store.path.append(.memory) }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 19, weight: .regular)).frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }.accessibilityLabel("More")
                    Button {
                        let note = NestList(title: "")
                        store.newNote = note
                        store.path.append(.list(note.id))
                    } label: {
                        Image(systemName: "plus").font(.system(size: 19, weight: .medium)).foregroundStyle(Color.paper)
                            .frame(width: 42, height: 42).background(Color.ink, in: Circle())
                    }.accessibilityLabel("New note")
                }
                .buttonStyle(.plain)
                if searching { searchBar }
                if results.isEmpty {
                    if search.listTrimmed.isEmpty {
                        Text("No notes yet.").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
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
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField("Search all notes", text: $search)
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

    private func rows(_ lists: [NestList]) -> some View {
        VStack(spacing: 0) {
            ForEach(lists) { list in
                HStack(spacing: 0) {
                    NavigationLink(value: Route.list(list.id)) {
                        LibraryRow(
                            title: list.title, subtitle: list.listSubtitle,
                            icon: list.personal ? "lock" : list.kindIcon)
                    }
                    .buttonStyle(.plain)
                    Button {
                        togglePin(list.id)
                    } label: {
                        Image(systemName: list.pinned ? "pin.fill" : "pin").font(.system(size: 15))
                            .foregroundStyle(list.pinned ? Color.violet : .faint)
                            .frame(width: 44, height: 54, alignment: .trailing).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(list.pinned ? "Unpin" : "Pin").accessibilityValue(list.title)
                }
            }
        }
    }

    private func togglePin(_ id: UUID) {
        guard let index = store.board.lists.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) { store.board.lists[index].pinned.toggle() }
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
                .font(.system(size: 17, weight: .regular)).foregroundStyle(Color.muted)
                .frame(width: 22)
            Text(title).font(.nest(17, .regular)).foregroundStyle(Color.ink).lineLimit(1)
            Spacer(minLength: 8)
            Text(subtitle).font(.nest(13, .regular)).foregroundStyle(Color.muted).lineLimit(1)
        }
        .frame(minHeight: 54).contentShape(Rectangle())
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
                Text(heading).font(.sheet).tracking(-0.7)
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
