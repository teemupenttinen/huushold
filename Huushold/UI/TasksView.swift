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
        var name: LocalizedStringKey { LocalizedStringKey(rawValue) }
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
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tasks").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    Text("\(open.count) open").font(.nest(14, .regular)).foregroundStyle(Color.muted).padding(.bottom, 10)
                    HStack(spacing: 4) {
                        ChoiceButton(title: String(localized: "Everyone"), selected: owner == nil) { owner = nil }
                        ChoiceButton(title: store.me, selected: owner == store.me) { owner = store.me }
                        ChoiceButton(title: store.partner, selected: owner == store.partner) { owner = store.partner }
                    }.padding(4).background(Color.field, in: RoundedRectangle(cornerRadius: 14))
                    NewTaskRow(owner: $owner)
                    Color.hairline.frame(height: 1)
                }
                let groups = Dictionary(grouping: open, by: bucket)
                VStack(spacing: 0) {
                    ForEach(Bucket.allCases, id: \.self) { key in
                        if let tasks = groups[key] {
                            VStack(spacing: 0) {
                                NestHeading(key.name) {
                                    if key == .overdue { Text("\(tasks.count)").foregroundStyle(Color.violet) }
                                }
                                ForEach(tasks) { TaskRow(task: $0) }
                            }.padding(.top, key == Bucket.allCases.first { groups[$0] != nil } ? 0 : .sectionGap)
                        }
                    }
                    if open.isEmpty {
                        Text(owner == nil ? "Nothing open. Nice." : "Nothing open for \(owner ?? "").")
                            .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    }
                    FoldedDone(title: "\(done.count) completed", empty: done.isEmpty, expanded: $showDone) {
                        ForEach(done) { TaskRow(task: $0) }
                    }.padding(.top, open.isEmpty ? 0 : .sectionGap)
                }
            }.page()
        }
        .foregroundStyle(Color.ink)
        .toolbar(.visible, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .taskPage()
        .refreshable { await store.refresh() }
    }
}
