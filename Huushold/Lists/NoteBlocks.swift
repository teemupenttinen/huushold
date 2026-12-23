import SwiftUI

/// What is being typed in on a note's page.
enum NoteFocus: Hashable {
    case title
    case block(UUID)
    case cell(UUID, row: UUID, column: UUID)
}

/// Text edited in place. It saves after a pause, when the field loses focus and when it
/// leaves the screen. A partner's change shows up unless something is being typed here.
struct CommitField: View {
    let prompt: String
    let text: String
    let id: NoteFocus
    var focus: FocusState<NoteFocus?>.Binding
    let save: (String) -> Void
    /// Set for one-line fields: Return ends the line instead of breaking it.
    var onReturn: (() -> Void)?
    /// Editing ended, with the final text.
    var onEnd: ((String) -> Void)?
    @State private var draft: String
    /// The saved text the draft started from.
    @State private var base: String
    /// Being typed in, and `onEnd` not called yet.
    @State private var active = false

    init(
        _ prompt: String, text: String, id: NoteFocus, focus: FocusState<NoteFocus?>.Binding,
        save: @escaping (String) -> Void, onReturn: (() -> Void)? = nil, onEnd: ((String) -> Void)? = nil
    ) {
        self.prompt = prompt
        self.text = text
        self.id = id
        self.focus = focus
        self.save = save
        self.onReturn = onReturn
        self.onEnd = onEnd
        _draft = State(initialValue: text)
        _base = State(initialValue: text)
    }

    var body: some View {
        TextField(prompt, text: $draft, axis: .vertical)
            .focused(focus, equals: id)
            .onChange(of: draft) { _, value in
                guard let onReturn, value.contains(where: \.isNewline) else { return }
                draft = value.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
                commit()
                onReturn()
            }
            .onChange(of: text) { _, value in
                if draft == base { draft = value }
                base = value
            }
            .onChange(of: focus.wrappedValue) { old, new in
                if new == id { active = true }
                guard old == id, new != id else { return }
                commit()
                end()
            }
            .onAppear { if focus.wrappedValue == id { active = true } }
            .task(id: draft) {
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { commit() }
            }
            .onDisappear {
                // The page can take the field away before the change of focus gets here.
                commit()
                end()
            }
    }

    private func end() {
        guard active else { return }
        active = false
        onEnd?(draft)
    }

    private func commit() {
        guard draft != base else { return }
        base = draft
        save(draft)
    }
}

/// A table in a note: tap a cell to type, Return moves to the next one.
struct TableBlock: View {
    let itemID: UUID
    let table: NestTable
    var focus: FocusState<NoteFocus?>.Binding
    let update: ((inout NestTable) -> Void) -> Void
    let delete: () -> Void
    @State private var width: CGFloat = 0
    /// The cell last typed in: what "this row" and "this column" mean in the menu.
    @State private var last: (row: UUID, column: UUID)?

    var body: some View {
        let cell = max(112, width / CGFloat(max(1, table.columns.count)))
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                VStack(spacing: 0) {
                    ForEach(Array(table.rows.enumerated()), id: \.element.id) { number, row in
                        HStack(spacing: 0) {
                            ForEach(Array(table.columns.enumerated()), id: \.element.id) { place, column in
                                CommitField(
                                    "", text: table[row.id, column.id],
                                    id: .cell(itemID, row: row.id, column: column.id), focus: focus,
                                    save: { value in update { $0[row.id, column.id] = value } },
                                    onReturn: { next(after: row.id, column.id) }
                                )
                                .font(.nest(15, .regular))
                                .padding(.horizontal, 10).padding(.vertical, 9)
                                .frame(width: cell, alignment: .topLeading)
                                .frame(minHeight: 40, maxHeight: .infinity, alignment: .topLeading)
                                .contentShape(Rectangle())
                                .onTapGesture { focus.wrappedValue = .cell(itemID, row: row.id, column: column.id) }
                                .overlay(alignment: .leading) {
                                    if place > 0 { Rectangle().fill(Color.hairline).frame(width: 1) }
                                }
                                .accessibilityLabel("Row \(number + 1), column \(place + 1)")
                                .accessibilityIdentifier("table.cell.\(number + 1).\(place + 1)")
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .overlay(alignment: .top) {
                            if number > 0 { Rectangle().fill(Color.hairline).frame(height: 1) }
                        }
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.hairline))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            HStack(spacing: 0) {
                Button {
                    addRow()
                } label: {
                    Label("Row", systemImage: "plus").font(.nest(14, .regular))
                        .frame(minWidth: 44, minHeight: 40, alignment: .leading).contentShape(Rectangle())
                }.accessibilityLabel("Add row").accessibilityIdentifier("table.addRow")
                Spacer()
                Menu {
                    options
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15))
                        .frame(width: 44, height: 40, alignment: .trailing).contentShape(Rectangle())
                }.accessibilityLabel("Table options")
            }
            .buttonStyle(.plain).foregroundStyle(Color.muted)
        }
        .padding(.top, 8)
        .onChange(of: focus.wrappedValue) { _, now in
            if case .cell(itemID, let row, let column)? = now { last = (row, column) }
        }
    }

    @ViewBuilder private var options: some View {
        let row = last.flatMap { cell in table.rows.firstIndex { $0.id == cell.row } }
        let column = last.flatMap { cell in table.columns.firstIndex { $0.id == cell.column } }
        Section {
            if let row { Button("Add row above", systemImage: "arrow.up") { update { $0.addRow(at: row) } } }
            Button(row == nil ? "Add row" : "Add row below", systemImage: "arrow.down") {
                update { $0.addRow(at: row.map { $0 + 1 }) }
            }
            if let row, table.rows.count > 1 {
                Button("Delete this row", systemImage: "minus", role: .destructive) {
                    let id = table.rows[row].id
                    leave()
                    update { $0.remove(row: id) }
                }
            }
        }
        Section {
            if table.columns.count < NestTable.maxColumns {
                if let column { Button("Add column before", systemImage: "arrow.left") { update { $0.addColumn(at: column) } } }
                Button(column == nil ? "Add column" : "Add column after", systemImage: "arrow.right") {
                    update { $0.addColumn(at: column.map { $0 + 1 }) }
                }
            }
            if let column, table.columns.count > 1 {
                Button("Delete this column", systemImage: "minus", role: .destructive) {
                    let id = table.columns[column].id
                    leave()
                    update { $0.remove(column: id) }
                }
            }
        }
        Button("Delete table", systemImage: "trash", role: .destructive) {
            leave()
            delete()
        }
    }

    private func leave() {
        last = nil
        focus.wrappedValue = nil
    }

    private func addRow() {
        var added: UUID?
        update { added = $0.addRow() }
        if let added, let first = table.columns.first { move(to: added, first.id) }
    }

    /// Across, then down. After the last cell a new row starts, or typing ends if that row is empty.
    private func next(after row: UUID, _ column: UUID) {
        guard let r = table.rows.firstIndex(where: { $0.id == row }),
            let c = table.columns.firstIndex(where: { $0.id == column })
        else { return }
        if c + 1 < table.columns.count {
            move(to: row, table.columns[c + 1].id)
        } else if r + 1 < table.rows.count {
            move(to: table.rows[r + 1].id, table.columns[0].id)
        } else {
            // Read the board's version: the last cell was saved just now.
            var blank = false
            update { blank = $0.rows[id: row].map($0.isBlank) ?? true }
            if blank { focus.wrappedValue = nil } else { addRow() }
        }
    }

    private func move(to row: UUID, _ column: UUID) {
        Task { focus.wrappedValue = .cell(itemID, row: row, column: column) }
    }
}
