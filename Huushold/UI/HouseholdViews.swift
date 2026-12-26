import SwiftUI

struct HouseholdView: View {
    @Environment(NestStore.self) private var store
    @State private var edited: Routine?
    @State private var allRoutines = false
    @State private var expandedRoom: String?
    @State private var planning = false

    private var routines: [Routine] { store.board.routines }
    private var active: [Routine] { routines.filter { !$0.paused } }
    private var due: [Routine] { routines.filter(\.due) }
    private var pausedTogether: Bool { routines.contains { $0.pausedTogether == true } }
    private var rooms: [String] { Array(Set(routines.map(\.room))).sorted() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: .sectionGap) {
                PageHeader(String(localized: "Household"))
                VStack(spacing: 0) {
                    NestHeading(allRoutines ? "All routines" : "Routines") {
                        if !routines.isEmpty {
                            Button(allRoutines ? "For today" : "See all") { allRoutines.toggle() }
                        }
                    }
                    if due.isEmpty && !allRoutines && !routines.isEmpty {
                        Text(
                            active.isEmpty && pausedTogether
                                ? "Routines are paused, so nothing is due." : "Nothing needs doing today."
                        )
                        .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    } else {
                        ForEach(allRoutines ? routines : due) { routine in
                            routineRow(routine)
                        }
                    }
                    AddRow(routines.isEmpty ? "Add your first routine" : "Add a routine") {
                        edited = Routine(title: "", room: "", owner: store.me, started: .now)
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
                    LinkRow("Dates to remember", icon: "calendar.badge.clock") { store.path.append(.dates) }
                    LinkRow("Household memory", icon: "brain.head.profile") { store.path.append(.memory) }
                    LinkRow("Weekly check-in", icon: "calendar") { store.showWeekly = true }
                    if !active.isEmpty {
                        LinkRow("Plan a 30-minute reset", icon: "sparkles") { planning = true }
                    }
                    if pausedTogether {
                        LinkRow("Resume routines", icon: "play.circle") { withAnimation { store.pauseRoutines(false) } }
                    } else if !active.isEmpty {
                        LinkRow("Pause routines", icon: "pause.circle") { withAnimation { store.pauseRoutines(true) } }
                    }
                }
            }.page()
        }
        .refreshable { await store.refresh() }
        .sheet(item: $edited) {
            // A new one isn't due yet, so it would seem to vanish from today's.
            RoutineEditor(routine: $0) { allRoutines = true }
        }
        .task(id: store.focusRoutine) {
            guard let id = store.focusRoutine else { return }
            store.focusRoutine = nil
            edited = store.board.routines[id: id]
        }
        .sheet(isPresented: $planning) { CleaningSession() }
    }

    private func freshness(_ entries: [Routine]) -> Int {
        Int((100 * (entries.freshness ?? 0)).rounded())
    }

    private func icon(for room: String) -> String {
        switch room.lowercased() {
        case "kitchen", "keittiö": "frying.pan"
        case "living room", "olohuone": "sofa"
        case "bedroom", "makuuhuone": "bed.double"
        case "bathroom", "kylpyhuone", "vessa", "wc": "shower"
        case "garden", "puutarha", "piha": "leaf"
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
                Image(systemName: icon(for: name)).font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Color.muted).frame(width: 22)
                Text(name).font(.nest(17, .regular)).frame(maxWidth: .infinity, alignment: .leading)
                Text(included.isEmpty ? "Paused" : "\(score)% fresh").font(.nest(14, .regular))
                    .monospacedDigit().foregroundStyle(Color.muted)
            }.frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if expanded {
            VStack(spacing: 0) {
                ForEach(members) { routineRow($0) }
                AddRow("Add to \(name)") { edited = Routine(title: "", room: name, owner: store.me, started: .now) }
            }.padding(.leading, 36)
        }
    }

    private func routineRow(_ routine: Routine) -> some View {
        let done = routine.lastDone.map { Calendar.current.isDateInToday($0) } ?? false
        let frequency = routine.interval == 1 ? String(localized: "Daily") : String(localized: "Every \(routine.interval) days")
        let subtitle = routine.paused ? String(localized: "Paused") : done ? String(localized: "Done today") : routine.due ? routine.room : frequency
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

/// A full-width row that opens something: an icon and a title.
struct LinkRow: View {
    let title: LocalizedStringKey
    let icon: String
    let action: () -> Void
    init(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Color.muted).frame(width: 22)
                Text(title).font(.nest(17, .regular)).foregroundStyle(Color.ink)
                Spacer()
            }.frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain)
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
                    Text(finished.count == 1 ? "You finished 1 task" : "You finished \(finished.count) tasks")
                        .font(.display(25))
                    let count = routines.filter { ($0.lastDone ?? .distantPast) >= pastWeek }.count
                    Text(
                        count == 1
                            ? "In the past seven days you also took care of 1 routine together."
                            : "In the past seven days you also took care of \(count) routines together."
                    )
                    .font(.nest(15)).foregroundStyle(Color.muted)
                    if !finished.isEmpty {
                        DisclosureGroup("See completed tasks") {
                            ForEach(finished) { task in weeklyRow(task.title, note: "", owner: task.doer) }
                        }.font(.nest(15, .semibold))
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Coming up").font(.nest(18, .medium))
                    ForEach(next) { task in
                        weeklyRow(
                            task.title, note: task.due?.formatted(date: .abbreviated, time: .omitted) ?? "",
                            owner: task.owner)
                    }
                    let pending = store.board.openLists.filter {
                        !$0.personal && $0.kind == .packing && $0.pinned && $0.remaining > 0
                    }
                    ForEach(pending) { list in
                        weeklyRow(list.title, note: String(localized: "\(list.remaining) left to pack"), owner: nil)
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
