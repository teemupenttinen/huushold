import SwiftUI

/// Every task in the household, grouped by when it's due, with a filter by person.
struct TasksView: View {
    @Environment(NestStore.self) private var store
    /// Whose tasks to show; nil shows everyone's.
    @State private var owner: String?
    @State private var showDone = false

    private var visible: [NestTask] { store.board.tasks.filter { owner == nil || $0.owner == owner } }
    private var open: [NestTask] {
        visible.filter { $0.completed == nil }.sorted {
            ($0.due ?? .distantFuture, $0.created) < ($1.due ?? .distantFuture, $1.created)
        }
    }
    private var done: [NestTask] {
        visible.filter { $0.completed != nil }.sorted { ($0.completed ?? .now) > ($1.completed ?? .now) }
    }

    private enum Bucket: String, CaseIterable {
        case overdue = "Overdue"
        case today = "Today"
        case week = "This week"
        case later = "Later"
        case undated = "No date"
    }

    private func bucket(_ task: NestTask) -> Bucket {
        guard let due = task.due else { return .undated }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        if due < start { return .overdue }
        if calendar.isDateInToday(due) { return .today }
        if let week = calendar.date(byAdding: .day, value: 7, to: start), due < week { return .week }
        return .later
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageHeader("Tasks", subtitle: "\(open.count) open")
                filter
                let groups = Dictionary(grouping: open, by: bucket)
                ForEach(Bucket.allCases, id: \.self) { key in
                    if let tasks = groups[key] {
                        VStack(spacing: 0) {
                            NestHeading(key.rawValue) {
                                Text("\(tasks.count)").foregroundStyle(key == .overdue ? Color.violet : .muted)
                            }
                            ForEach(tasks) { TaskRow(task: $0) }
                        }
                    }
                }
                VStack(spacing: 0) {
                    if open.isEmpty {
                        Text(owner == nil ? "Nothing open. Nice." : "Nothing open for \(owner ?? "").")
                            .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    }
                    NewTaskRow(owner: owner)
                    if !done.isEmpty {
                        Button {
                            withAnimation(.snappy) { showDone.toggle() }
                        } label: {
                            Label("Completed  \(done.count)", systemImage: showDone ? "chevron.down" : "chevron.right")
                                .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if showDone { ForEach(done) { TaskRow(task: $0) } }
                    }
                }
            }.page()
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.refresh() }
    }

    /// Everyone, me, or my partner: the same pill control as Ask Huushold's Household and Private.
    private var filter: some View {
        HStack(spacing: 4) {
            ForEach([nil, store.me, store.partner], id: \.self) { (value: String?) in
                let selected = owner == value
                Button {
                    withAnimation(.snappy) { owner = value }
                } label: {
                    HStack(spacing: 7) {
                        if let value { NestAvatar(name: value, size: 20) } else {
                            Image(systemName: "person.2").font(.system(size: 13))
                        }
                        Text(value ?? "Everyone").font(.nest(15, selected ? .medium : .regular)).lineLimit(1)
                    }
                    .foregroundStyle(selected ? Color.ink : .muted)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(selected ? Color.raised : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(4).background(Color.field, in: Capsule())
    }
}
