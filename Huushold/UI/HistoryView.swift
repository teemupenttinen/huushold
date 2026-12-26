import SwiftUI

/// Who changed what, newest first, with a way back to the earlier version.
/// Opened from household settings for everything, or from a task or list for its own changes.
struct HistoryView: View {
    @Environment(NestStore.self) private var store
    /// Record keys to show, for example `task-<id>`. Nil shows everything.
    var matching: [String]? = nil
    var title: LocalizedStringKey = "History"
    @State private var restoring: HistoryEntry?

    private var entries: [HistoryEntry] {
        guard let matching else { return store.board.history }
        return store.board.history.filter { entry in matching.contains { entry.record.contains($0) } }
    }

    private var days: [(Date, [HistoryEntry])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.at) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0]!.sorted { $0.at > $1.at }) }
    }

    var body: some View {
        List {
            if entries.isEmpty {
                Text("Changes you and \(store.partner) make will show up here.")
                    .font(.nest(15)).foregroundStyle(Color.muted)
            }
            ForEach(days, id: \.0) { day, items in
                Section(heading(day)) {
                    ForEach(items) { entry in row(entry) }
                }
            }
            Section {
                Text(
                    "History is kept for 180 days. Earlier versions can be restored for 30 days. Household changes are shared with \(store.partner). Private changes stay on your devices."
                ).font(.nest(13)).foregroundStyle(Color.muted)
            }
        }
        .scrollContentBackground(.hidden).background(Color.snow)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            dialogTitle(restoring),
            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
            titleVisibility: .visible, presenting: restoring
        ) { entry in
            Button(entry.kind == .added ? "Remove" : "Restore") { store.restore(entry) }
        } message: { entry in
            if let fields = partialFields(entry) {
                Text(
                    "Only the \(fields) goes back to the version that wasn’t kept. Everything else stays as it is now. The change appears in the history too."
                )
            } else {
                Text("\(entry.author) \(entry.summary). The change you make now appears in the history too.")
            }
        }
    }

    private func row(_ entry: HistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: entry.personal ? "lock" : icon(entry.kind))
                .foregroundStyle(Color.violet).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(entry.author) \(entry.summary)").font(.nest(15))
                Text(entry.at.formatted(date: .omitted, time: .shortened)).font(.nest(12)).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .swipeActions(edge: .trailing) {
            if History.canRestore(entry) {
                Button(entry.kind == .added ? "Remove" : "Restore", systemImage: "arrow.uturn.backward") {
                    restoring = entry
                }.tint(.violet)
            }
        }
        .contextMenu {
            if History.canRestore(entry) {
                Button(entry.kind == .added ? "Remove again" : "Restore earlier version", systemImage: "arrow.uturn.backward") {
                    restoring = entry
                }
            }
        }
    }

    private func dialogTitle(_ entry: HistoryEntry?) -> String {
        if entry?.kind == .added { return String(localized: "Remove this again?") }
        if let entry, partialFields(entry) != nil { return String(localized: "Put back the version that wasn’t kept?") }
        return String(localized: "Restore the earlier version?")
    }

    /// The fields a clash restore changes, when it changes only some.
    private func partialFields(_ entry: HistoryEntry) -> String? {
        guard History.clashVersion(entry, board: store.board) != nil, let fields = entry.fields else { return nil }
        return ListFormatter.localizedString(byJoining: History.names(of: fields))
    }

    private func heading(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide)).sentenceCased
    }

    private func icon(_ kind: HistoryEntry.Kind) -> String {
        switch kind {
        case .added: "plus.circle"
        case .edited: "pencil.circle"
        case .removed: "trash.circle"
        }
    }
}
