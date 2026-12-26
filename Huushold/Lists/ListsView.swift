import SwiftUI

struct ListsView: View {
    @Environment(NestStore.self) private var store
    @State private var search = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    /// Every note in use, pinned ones first.
    private var results: [NestList] {
        let found = matching(store.board.openLists)
        return found.filter(\.pinned) + found.filter { !$0.pinned }
    }

    private func matching(_ lists: [NestList]) -> [NestList] {
        let term = search.listTrimmed
        guard !term.isEmpty else { return lists }
        return lists.filter { list in
            list.title.localizedCaseInsensitiveContains(term) || list.items.contains { $0.contains(term) }
        }
    }

    var body: some View {
        let results = results
        let archive = store.board.archivedLists
        // While searching, the archive is searched too.
        let old = search.listTrimmed.isEmpty ? [] : matching(archive)
        List {
            Group {
                header.padding(.top, 6).padding(.bottom, searching ? 20 : .sectionGap)
                if searching { searchBar.padding(.bottom, .sectionGap) }
                if results.isEmpty && old.isEmpty {
                    if search.listTrimmed.isEmpty {
                        Text("No notes yet.").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
                ForEach(results) { row($0) }
                if !old.isEmpty {
                    NestHeading("Archive") { EmptyView() }.padding(.top, results.isEmpty ? 0 : .sectionGap)
                    ForEach(old) { ArchivedRow(list: $0) }
                } else if !archive.isEmpty, search.listTrimmed.isEmpty {
                    Button { store.path.append(.archive) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "archivebox").font(.system(size: 15)).frame(width: 22)
                            Text("\(archive.count) archived").font(.nest(15, .regular))
                            Spacer()
                        }.foregroundStyle(Color.faint).frame(minHeight: 54).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("notes.archive")
                }
            }.noteRow()
        }
        .noteList()
        .toolbar(.hidden, for: .navigationBar)
        .animation(.snappy, value: results.map(\.id))
    }

    private var header: some View {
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
                store.startNote()
            } label: {
                Image(systemName: "plus").font(.system(size: 19, weight: .medium)).foregroundStyle(Color.paper)
                    .frame(width: 42, height: 42).background(Color.ink, in: Circle())
            }.accessibilityLabel("New note")
        }
        .buttonStyle(.plain)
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

    private func row(_ list: NestList) -> some View {
        HStack(spacing: 0) {
            // Not a navigation link: in a list that adds an arrow, and the pin has the right edge.
            Button { store.path.append(.list(list.id)) } label: {
                LibraryRow(title: list.title, subtitle: list.listSubtitle, icon: list.personal ? "lock" : list.kindIcon)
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
        // A full swipe archives, which loses nothing.
        .swipeActions(edge: .trailing) {
            Button("Archive", systemImage: "archivebox") { withAnimation(.snappy) { store.archive(list.id) } }.tint(.violet)
            Button("Delete", systemImage: "trash", role: .destructive) { withAnimation(.snappy) { store.deleteNote(list.id) } }.tint(.red)
        }
    }

    private func togglePin(_ id: UUID) {
        guard let index = store.board.lists.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) { store.board.lists[index].pinned.toggle() }
    }
}

/// Notes put away: out of the way, but there to look back at, and for the AI to learn from.
struct ArchiveView: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        let notes = store.board.archivedLists
        List {
            Group {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Archive").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    if notes.isEmpty { Text("Swipe a note in Notes to put it here.").font(.nest(15, .regular)).foregroundStyle(Color.muted) }
                }.padding(.top, 4).padding(.bottom, .sectionGap)
                ForEach(notes) { ArchivedRow(list: $0) }
            }.noteRow()
        }
        .noteList()
        .toolbar(.visible, for: .navigationBar)
        .animation(.snappy, value: notes.map(\.id))
    }
}

private struct ArchivedRow: View {
    @Environment(NestStore.self) private var store
    let list: NestList

    var body: some View {
        let day = list.archived ?? .now
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let thisYear = Calendar.current.isDate(day, equalTo: .now, toGranularity: .year)
        Button { store.path.append(.list(list.id)) } label: {
            LibraryRow(
                title: list.title, subtitle: day.formatted(thisYear ? style : style.year()), icon: list.personal ? "lock" : list.kindIcon)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button("Move back", systemImage: "tray.and.arrow.up") { withAnimation(.snappy) { store.unarchive(list.id) } }.tint(.violet)
            Button("Delete", systemImage: "trash", role: .destructive) { withAnimation(.snappy) { store.deleteNote(list.id) } }.tint(.red)
        }
    }
}

/// Undo for a note just archived or deleted. It goes away by itself.
private struct RemovedNoteBar: View {
    @Environment(NestStore.self) private var store
    var body: some View {
        VStack(spacing: 0) { bar }.animation(.snappy, value: store.removedNote?.id)
    }

    @ViewBuilder private var bar: some View {
        if let removed = store.removedNote {
            HStack(spacing: 12) {
                Text("“\(removed.note.title)” \(removed.deleted ? "deleted" : "archived")").lineLimit(1).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                Button("Undo") { withAnimation(.snappy) { store.undoRemovedNote() } }.foregroundStyle(Color.violet)
                    .frame(minHeight: 44).buttonStyle(.plain).accessibilityIdentifier("notes.undo")
            }
            .font(.nest(15, .medium)).padding(.horizontal, 18).background(Color.field, in: Capsule())
            .padding(.horizontal, 24).padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

extension View {
    /// A list row that looks like the app's other pages.
    fileprivate func noteRow() -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
    }
    /// The page around them. A real list, since that's what can be swiped.
    fileprivate func noteList() -> some View {
        listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 1)
            .background(Color.snow).foregroundStyle(Color.ink)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { RemovedNoteBar() }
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
