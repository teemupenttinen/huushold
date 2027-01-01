import SwiftUI

struct HouseholdView: View {
    @Environment(NestStore.self) private var store
    /// A new one being written.
    @State private var edited: Routine?
    @State private var opened: Routine?
    @State private var allRoutines = false
    @State private var expandedRoom: String?
    @State private var planning = false
    @State private var cleaners = false

    private var routines: [Routine] { store.board.routines }
    private var active: [Routine] { routines.filter { !$0.paused } }
    private var due: [Routine] { routines.filter(\.due) }
    private var pausedTogether: Bool { routines.contains { $0.pausedTogether == true } }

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
                if !routines.isEmpty {
                    let rooms = Dictionary(grouping: routines, by: \.room)
                    let names = rooms.keys.sorted()
                    VStack(alignment: .leading, spacing: 0) {
                        NestHeading("Rooms") {
                            Text(RoutineStatus(routines).summary)
                                .monospacedDigit().multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("household.rooms.summary")
                        }
                        ForEach(names, id: \.self) { name in
                            if name != names.first { Color.hairline.frame(height: 1) }
                            room(name, members: rooms[name, default: []])
                        }
                    }
                }
                VStack(spacing: 0) {
                    NestHeading("Together") { EmptyView() }
                    LinkRow("Responsibilities", icon: "person.2") { store.path.append(.duties) }
                        .accessibilityIdentifier("duties.open")
                    LinkRow("What’s heavy this week?", icon: "heart") { store.showWeekHelp = true }
                        .accessibilityIdentifier("help.week")
                    LinkRow("Messages together", icon: "bubble.left") { store.path.append(.letters) }
                        .accessibilityIdentifier("letters.open")
                    LinkRow("Our weeks", icon: "house") { store.path.append(.weeks) }
                        .accessibilityIdentifier("weeks.open")
                }
                VStack(spacing: 0) {
                    NestHeading("Home") { EmptyView() }
                    LinkRow("Cleaning plan", icon: "calendar") { store.path.append(.plan) }
                        .accessibilityIdentifier("plan.open")
                    LinkRow("Cleaners and surfaces", icon: "sparkles") { cleaners = true }
                        .accessibilityIdentifier("cleaners.open")
                    LinkRow("Laundry", icon: "tshirt") { store.path.append(.laundry) }
                        .accessibilityIdentifier("laundry.open")
                    LinkRow("The home’s details", icon: "umbrella") { store.path.append(.homeDetails) }
                        .accessibilityIdentifier("details.open")
                    LinkRow("Who’s in this home", icon: "person.crop.circle") { store.path.append(.members) }
                        .accessibilityIdentifier("members.open")
                    LinkRow("The home’s AI", icon: "desktopcomputer") { store.path.append(.homeAI) }
                        .accessibilityIdentifier("homeai.open")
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
            opened = store.board.routines[id: id]
        }
        .sheet(item: $opened) { RoutineGuideView(routine: $0) }
        .sheet(isPresented: $planning) { CleaningSession() }
        .sheet(isPresented: $cleaners) { CleanersView() }
    }

    @ViewBuilder private func room(_ name: String, members: [Routine]) -> some View {
        let status = RoutineStatus(members)
        let title = Text(name).font(.nest(17, .medium)).foregroundStyle(Color.ink)
        let detail = Text(status.roomLabel).font(.nest(14, .medium)).monospacedDigit()
            .foregroundStyle(status.needsAttention ? Color.violet : Color.muted)
        let expanded = expandedRoom == name
        Button {
            withAnimation { expandedRoom = expanded ? nil : name }
        } label: {
            HStack(spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        title
                        Spacer(minLength: 12)
                        detail
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        title
                        detail
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.muted).rotationEffect(.degrees(expanded ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading).padding(.vertical, 8)
            .frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name).accessibilityValue(Text(status.roomLabel))
        .accessibilityHint(expanded ? "Hide routines" : "Show routines")
        .accessibilityIdentifier("household.room.\(name)")
        if expanded {
            VStack(spacing: 0) {
                ForEach(members) { routineRow($0, inRoom: true) }
                AddRow("Add a routine to this room") { edited = Routine(title: "", room: name, owner: store.me, started: .now) }
            }.padding(.leading, 16)
        }
    }

    private func routineRow(_ routine: Routine, inRoom: Bool = false) -> some View {
        let done = routine.doneToday
        let subtitle: String
        if routine.paused {
            subtitle = String(localized: "Paused")
        } else if done {
            subtitle = String(localized: "Done today")
        } else if routine.due {
            subtitle = inRoom ? String(localized: "To do") : routine.room
        } else {
            subtitle = routine.rhythmText
        }
        return HStack(spacing: 14) {
            TickButton(done, label: "Complete \(routine.title)") { store.finishRoutine(routine) }
                .disabled(done || routine.paused)
            Button {
                opened = routine
            } label: {
                RowText(
                    title: routine.title, detail: "\(subtitle) · \(routine.minutes) min", owner: routine.owner,
                    done: done || routine.paused)
            }.buttonStyle(.plain).accessibilityIdentifier("routine.open")
        }
    }
}

private extension RoutineStatus {
    var summary: LocalizedStringKey {
        switch self {
        case .due(1, let minutes): "1 routine today · \(minutes) min"
        case .due(let count, let minutes): "\(count) routines today · \(minutes) min"
        case .doneToday: "All done today"
        case .nothingDue: "Nothing to do"
        case .paused: "Paused"
        }
    }

    var roomLabel: LocalizedStringKey {
        if case .due(let count, let minutes) = self { return "\(count) left · \(minutes) min" }
        return summary
    }

    var needsAttention: Bool {
        if case .due = self { return true }
        return false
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
    @State private var rotation = Rotation.offered

    /// One offer per check-in. Keep the accepted routine on screen until the review ends.
    @MainActor
    enum Rotation {
        case offered, skipped, enabled(Routine)

        func routine(in store: NestStore) -> Routine? {
            switch self {
            case .offered:
                store.board.routines.first { !$0.paused && !$0.alternating && $0.owner == store.me }
            case .skipped:
                nil
            case .enabled(let saved):
                // A completion or another edit on either phone invalidates the confirmation and its undo.
                store.board.routines[id: saved.id] == saved ? saved : nil
            }
        }

        mutating func accept(_ offer: Routine, in store: NestStore) {
            guard case .offered = self, routine(in: store) == offer else { return }
            var saved = offer
            saved.alternating = true
            store.board.routines[id: saved.id] = saved
            self = .enabled(saved)
        }

        mutating func undo(in store: NestStore) {
            guard case .enabled = self, let saved = routine(in: store) else { return }
            store.board.routines[id: saved.id]?.alternating = false
            self = .offered
        }
    }

    private var tasks: [NestTask] { store.board.tasks }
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
                        $0.kind == .packing && $0.pinned && $0.remaining > 0
                    }
                    ForEach(pending) { list in
                        weeklyRow(list.title, note: String(localized: "\(list.remaining) left to pack"), owner: nil)
                    }
                    if next.isEmpty && pending.isEmpty {
                        Text("No deadlines in the next seven days.").font(.nest(15)).foregroundStyle(Color.muted)
                    }
                }
                if let routine = rotation.routine(in: store) { rotationCard(routine) }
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

    private func rotationCard(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(routine.title).font(.heading)
            if routine.alternating {
                Label("Alternating turns enabled", systemImage: "checkmark").foregroundStyle(Color.violet)
                    .accessibilityIdentifier("weekly.rotation.confirmation")
            } else {
                Text("Take turns from now on?")
            }
            let first = turn(routine.owner, "\(routine.owner) starts")
            let next = turn(store.partner, "Next up, \(store.partner)")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { first; next }
                VStack(alignment: .leading, spacing: 8) { first; next }
            }
            if routine.alternating {
                LittleButton("Undo") { rotation.undo(in: store) }
                    .accessibilityIdentifier("weekly.rotation.undo")
            } else {
                let accept = LittleButton("Enable alternating turns", dark: true) { rotation.accept(routine, in: store) }
                    .accessibilityIdentifier("weekly.rotation.accept")
                let skip = LittleButton("Not now") { rotation = .skipped }
                    .accessibilityIdentifier("weekly.rotation.skip")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { accept; skip }
                    VStack(alignment: .leading, spacing: 8) { accept; skip }
                }
            }
        }.font(.nest(15)).panel()
    }

    private func turn(_ name: String, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 7) {
            NestAvatar(name: name).accessibilityHidden(true)
            Text(label).font(.nest(14)).foregroundStyle(Color.muted)
        }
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
