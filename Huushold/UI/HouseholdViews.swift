import SwiftUI

struct HomeView: View {
    @Environment(NestStore.self) private var store
    @State private var edited: Routine?
    @State private var allRoutines = false
    @State private var expandedRoom: String?
    @State private var planning = false

    private var routines: [Routine] { store.board.routines }
    private var active: [Routine] { routines.filter { !$0.paused } }
    private var due: [Routine] { routines.filter(\.due) }
    private var rooms: [String] { Array(Set(routines.map(\.room))).sorted() }
    private var offers: [Area] { store.board.areas.filter { $0.offeredTo == store.me && $0.owner != store.me } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageHeader("Home")
                VStack(spacing: 0) {
                    NestHeading(allRoutines ? "All routines" : "Routines") {
                        if !routines.isEmpty {
                            Button(allRoutines ? "For today" : "See all") { allRoutines.toggle() }
                        }
                    }
                    if due.isEmpty && !allRoutines && !routines.isEmpty {
                        Text("Nothing needs doing today.").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        Hairline()
                    } else {
                        ForEach(allRoutines ? routines : due) { routine in
                            routineRow(routine)
                            Hairline(inset: 36)
                        }
                    }
                    AddRow(routines.isEmpty ? "Add your first routine" : "Add a routine") {
                        edited = Routine(title: "", room: "", owner: store.me)
                    }
                }
                if !rooms.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        NestHeading("Rooms") {
                            if !active.isEmpty { Text("\(freshness(active))% fresh").foregroundStyle(Color.muted) }
                        }
                        ForEach(rooms, id: \.self) { name in room(name) }
                    }
                }
                VStack(spacing: 0) {
                    NestHeading("Areas") {
                        Button("Manage") { store.path.append(.areas) }.accessibilityLabel("Manage areas")
                    }
                    ForEach(offers) { area in
                        Button {
                            store.path.append(.areas)
                        } label: {
                            HStack(spacing: 10) {
                                NestAvatar(name: area.owner)
                                Text("\(area.owner) offered you \(area.title)").font(.nest(15, .regular))
                                Spacer()
                                Text("Review").font(.nest(15, .medium)).foregroundStyle(Color.violet)
                            }.panel()
                        }.buttonStyle(.plain).padding(.bottom, 8)
                    }
                    ForEach(store.board.areas) { area in
                        AreaRow(area: area) { store.path.append(.areas) }
                    }
                }
                VStack(spacing: 0) {
                    Hairline()
                    LinkRow("Weekly check-in", icon: "calendar") { store.showWeekly = true }
                    if !active.isEmpty {
                        Hairline(inset: 36)
                        LinkRow("Plan a 30-minute reset", icon: "sparkles") { planning = true }
                    }
                }
            }.page()
        }
        .refreshable { await store.refresh() }
        .sheet(item: $edited) { RoutineEditor(routine: $0) }
        .task(id: store.focusRoutine) {
            guard let id = store.focusRoutine else { return }
            store.focusRoutine = nil
            edited = store.board.routines[id: id]
        }
        .sheet(isPresented: $planning) { CleaningSession() }
    }

    private func freshness(_ entries: [Routine]) -> Int {
        let total = entries.reduce(0.0) { $0 + $1.freshness }
        return Int((100 * total / Double(max(1, entries.count))).rounded())
    }

    private func icon(for room: String) -> String {
        switch room.lowercased() {
        case "kitchen": "frying.pan"
        case "living room": "sofa"
        case "bedroom": "bed.double"
        case "bathroom": "shower"
        case "garden": "leaf"
        default: "house"
        }
    }

    @ViewBuilder private func room(_ name: String) -> some View {
        let members = routines.filter { $0.room == name }
        let included = members.filter { !$0.paused }
        let score = freshness(included)
        let expanded = expandedRoom == name
        Button {
            withAnimation { expandedRoom = expanded ? nil : name }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon(for: name)).font(.system(size: 17, weight: .regular)).frame(width: 22)
                Text(name).font(.nest(16, .regular)).frame(maxWidth: .infinity, alignment: .leading)
                Text(included.isEmpty ? "Paused" : "\(score)% fresh").font(.nest(14, .regular))
                    .monospacedDigit().foregroundStyle(Color.muted)
                Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }.frame(minHeight: 54).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if expanded {
            VStack(spacing: 0) {
                ForEach(members) { routineRow($0) }
                AddRow("Add to \(name)") { edited = Routine(title: "", room: name, owner: store.me) }
            }.padding(.leading, 36)
        }
    }

    private func routineRow(_ routine: Routine) -> some View {
        let done = routine.lastDone.map { Calendar.current.isDateInToday($0) } ?? false
        let frequency = routine.interval == 1 ? "Daily" : "Every \(routine.interval) days"
        let subtitle = routine.paused ? "Paused" : done ? "Done today" : routine.due ? routine.room : frequency
        return HStack(spacing: 14) {
            TickButton(done, label: "Complete \(routine.title)") { store.finishRoutine(routine) }
                .disabled(done || routine.paused)
            Button {
                edited = routine
            } label: {
                RowText(
                    title: routine.title, detail: "\(subtitle) · \(routine.minutes) min", owner: routine.owner,
                    done: done || routine.paused)
            }.buttonStyle(.plain)
        }
    }
}

/// A full-width row that opens something: an orange icon, a title and a chevron.
struct LinkRow: View {
    let title: String
    let icon: String
    let action: () -> Void
    init(_ title: String, icon: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                Text(title).font(.nest(16, .medium)).foregroundStyle(Color.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted)
            }.frame(minHeight: 60).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct AreasView: View {
    @Environment(NestStore.self) private var store
    @State private var edit: Area?
    private var incoming: [Area] { store.board.areas.filter { $0.offeredTo == store.me && $0.owner != store.me } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("Areas").font(.display(38)).tracking(-0.9).padding(.top, 4)
                ForEach(incoming) { area in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            NestAvatar(name: area.owner)
                            Text("\(area.owner) offered you \(area.title)").font(.nest(16, .medium))
                        }
                        Text("Accept to take over this area and its open shared tasks from \(area.owner).")
                            .font(.nest(14, .regular)).foregroundStyle(Color.muted)
                        HStack(spacing: 9) {
                            LittleButton("Accept", dark: true) { respond(to: area, accept: true) }
                            LittleButton("Decline") { respond(to: area, accept: false) }
                        }
                    }.panel()
                }
                VStack(spacing: 0) {
                    NestHeading("Your household") { EmptyView() }
                    ForEach(store.board.areas) { area in tile(area) }
                    AddRow("New area") { edit = Area(title: "", owner: store.me) }
                }
            }.page()
        }
        .background(Color.snow).foregroundStyle(Color.ink)
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .refreshable { await store.refresh() }
        .sheet(item: $edit) { AreaEditor(area: $0) }
        .task(id: store.focusArea) {
            guard let id = store.focusArea else { return }
            store.focusArea = nil
            edit = store.board.areas[id: id]
        }
    }

    private func tile(_ area: Area) -> some View {
        AreaRow(area: area) { edit = area }
    }

    private func respond(to area: Area, accept: Bool) {
        AreaHandover.respond(to: area, accept: accept, store: store)
    }
}

/// An area as a Paper row: its icon, name, how many shared tasks are open, and who owns it.
struct AreaRow: View {
    @Environment(NestStore.self) private var store
    let area: Area
    var action: () -> Void

    var body: some View {
        let count = store.board.tasks.filter { !$0.personal && $0.area == area.title && $0.completed == nil }.count
        let detail = count == 0 ? "All caught up" : "\(count) open \(count == 1 ? "task" : "tasks")"
        return Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: area.icon).font(.system(size: 17, weight: .regular)).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(area.title).font(.nest(16, .regular)).lineLimit(1)
                    Text(area.offeredTo == nil ? detail : "Handover pending")
                        .font(.nest(13, .regular)).foregroundStyle(area.offeredTo == nil ? Color.muted : .violet)
                }
                Spacer()
                Text(area.owner).font(.nest(14, .regular)).foregroundStyle(Color.muted)
            }.frame(minHeight: 58).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

enum AreaHandover {
    @MainActor static func respond(to area: Area, accept: Bool, store: NestStore) {
        var board = store.board
        guard let current = board.areas[id: area.id], current.offeredTo == store.me,
            current.owner != store.me
        else { return }
        board.areas[id: area.id]?.offeredTo = nil
        if accept {
            board.areas[id: area.id]?.owner = store.me
            for index in board.tasks.indices {
                var task = board.tasks[index]
                guard !task.personal, task.area == current.title, task.completed == nil,
                    task.owner == current.owner
                else { continue }
                task.owner = store.me
                for step in task.steps.indices where !task.steps[step].done && task.steps[step].owner == current.owner {
                    task.steps[step].owner = store.me
                }
                board.tasks[index] = task
            }
        }
        store.board = board
    }
}

struct WeeklyView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var tasks: [NestTask] { store.board.tasks.filter { !$0.personal } }
    private var pastWeek: Date { Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now }
    private var nextWeek: Date { Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now }
    private var finished: [NestTask] { tasks.filter { ($0.completed ?? .distantPast) >= pastWeek } }
    private var next: [NestTask] {
        tasks.filter { $0.completed == nil && ($0.due ?? .distantFuture) <= nextWeek }
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
    }
    private var routines: [Routine] { store.board.routines.filter { !$0.paused } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SheetTop(title: "Weekly check-in")
                VStack(alignment: .leading, spacing: 10) {
                    Text("You finished \(finished.count) \(finished.count == 1 ? "task" : "tasks")")
                        .font(.display(25))
                    let count = routines.filter { ($0.lastDone ?? .distantPast) >= pastWeek }.count
                    Text(
                        "In the past seven days you also took care of \(count) \(count == 1 ? "routine" : "routines") together."
                    )
                    .font(.nest(15)).foregroundStyle(Color.muted)
                    if !finished.isEmpty {
                        DisclosureGroup("See completed tasks") {
                            ForEach(finished) { task in weeklyRow(task.title, note: task.area, owner: task.owner) }
                        }.font(.nest(15, .semibold))
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Coming up").font(.nest(18, .medium))
                    ForEach(next) { task in
                        weeklyRow(
                            task.title, note: task.due?.formatted(date: .abbreviated, time: .omitted) ?? task.area,
                            owner: task.owner)
                    }
                    let pending = store.board.lists.filter {
                        !$0.personal && $0.kind == .packing && $0.pinned && $0.remaining > 0
                    }
                    ForEach(pending) { list in
                        weeklyRow(list.title, note: "\(list.remaining) left to pack", owner: nil)
                    }
                    if next.isEmpty && pending.isEmpty {
                        Text("No shared deadlines in the next seven days.").font(.nest(15)).foregroundStyle(Color.muted)
                    }
                }
                if let routine = routines.first(where: { $0.owner == store.me && !$0.alternating }) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("A question for both of you", systemImage: "sparkles").foregroundStyle(Color.violet)
                            .font(.nest(15, .semibold))
                        Text("Would you like to take turns with “\(routine.title)”? You’ll go first.").font(.nest(15))
                        LittleButton("Alternate turns", dark: true) {
                            store.board.routines[id: routine.id]?.alternating = true
                        }
                    }.panel()
                }
                if let previous = store.board.household.checkIn {
                    Text("Last check-in · \(previous.formatted(date: .abbreviated, time: .omitted))")
                        .font(.nest(14)).foregroundStyle(Color.muted)
                }
                PrimaryButton("Finish check-in", icon: "checkmark") {
                    store.board.household.checkIn = .now
                    dismiss()
                }
            }.page().padding(.top, 18)
        }.background(Color.snow)
    }

    private func weeklyRow(_ title: String, note: String, owner: String?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: owner == nil ? "suitcase" : "calendar")
                .font(.system(size: 17)).foregroundStyle(Color.ink).frame(width: 22)
            RowText(title: title, detail: note)
            if let owner { NestAvatar(name: owner) } else { MemberPair(size: 24) }
        }
    }
}
