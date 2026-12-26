import SwiftUI

struct RoutineEditor: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var routine: Routine
    @State private var removing = false
    private let onAdd: () -> Void
    private var existing: Routine? { store.board.routines[id: routine.id] }
    /// Saving an existing routine applies only edited fields, so a turn that
    /// flipped while the sheet was open (the partner finished it) is kept.
    private let original: Routine

    init(routine: Routine, onAdd: @escaping () -> Void = {}) {
        _routine = State(initialValue: routine)
        original = routine
        self.onAdd = onAdd
    }

    var body: some View {
        LibrarySheetFrame(
            heading: existing == nil ? "New routine" : "Edit routine", action: "Save routine",
            disabled: routine.title.trimmed.isEmpty || routine.room.trimmed.isEmpty
        ) {
            var edited = routine
            edited.title = edited.title.trimmed
            edited.room = edited.room.trimmed
            guard var result = existing else {
                let paused = edited.paused
                edited.paused = false
                edited.pause(paused)
                store.board.routines[id: edited.id] = edited
                onAdd()
                return
            }
            func apply<T: Equatable>(_ path: WritableKeyPath<Routine, T>) {
                if edited[keyPath: path] != original[keyPath: path] { result[keyPath: path] = edited[keyPath: path] }
            }
            apply(\.title)
            apply(\.room)
            apply(\.interval)
            apply(\.minutes)
            apply(\.owner)
            apply(\.alternating)
            if edited.paused != original.paused { result.pause(edited.paused) }
            store.board.routines[id: result.id] = result
        } content: {
            TextField("What needs doing?", text: $routine.title).listFieldStyle()
            HStack {
                TextField("Room", text: $routine.room)
                Menu("Choose room", systemImage: "chevron.down") {
                    let rooms = Set(
                        store.board.routines.map(\.room) + [
                            String(localized: "Kitchen"), String(localized: "Living room"), String(localized: "Bedroom"), String(localized: "Bathroom"), String(localized: "Whole home"),
                        ])
                    ForEach(rooms.sorted(), id: \.self) { room in Button(room) { routine.room = room } }
                }.labelStyle(.iconOnly)
            }.listFieldStyle()
            Stepper(
                routine.interval == 1 ? "Every day" : "Every \(routine.interval) days", value: $routine.interval,
                in: 1...365)
            Stepper("\(routine.minutes) min", value: $routine.minutes, in: 5...240, step: 5)
            Picker("Next turn", selection: $routine.owner) {
                Text(store.me).tag(store.me)
                Text(store.partner).tag(store.partner)
            }.pickerStyle(.segmented)
            Toggle("Alternate turns", isOn: $routine.alternating)
            Toggle("Pause this routine", isOn: $routine.paused)
            if let current = existing {
                if let date = current.lastDone {
                    Text("Last done · \(date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.nest(14)).foregroundStyle(Color.muted)
                }
                Button("Delete routine", systemImage: "trash", role: .destructive) { removing = true }
            }
        }
        .confirmationDialog("Delete this routine?", isPresented: $removing, titleVisibility: .visible) {
            Button("Delete routine", role: .destructive) {
                store.board.routines[id: routine.id] = nil
                dismiss()
            }
        }
    }
}

struct CleaningSession: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 30
    @State private var sessionIDs: [UUID]?
    @State private var finished = Set<UUID>()

    /// Keep each person's work within their own budget, using the existing rota.
    private var plan: [Routine] {
        let eligible = store.board.routines.filter {
            !$0.paused && !done($0)
        }.sorted { lhs, rhs in
            if lhs.freshness == rhs.freshness { return lhs.minutes < rhs.minutes }
            return lhs.freshness < rhs.freshness
        }
        var budget = [String: Int]()
        return eligible.filter { routine in
            guard budget[routine.owner, default: minutes] >= routine.minutes else { return false }
            budget[routine.owner, default: minutes] -= routine.minutes
            return true
        }
    }

    private var selection: [Routine] {
        guard let sessionIDs else { return plan }
        return sessionIDs.compactMap { store.board.routines[id: $0] }.filter { !$0.paused }
    }

    private func done(_ routine: Routine) -> Bool {
        finished.contains(routine.id) || (routine.lastDone.map { Calendar.current.isDateInToday($0) } ?? false)
    }

    var body: some View {
        VStack(spacing: 16) {
            SheetTop(title: "Home reset")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if sessionIDs == nil {
                        Text("How long do you have?").font(.nest(18, .medium))
                        Picker("Time per person", selection: $minutes) {
                            ForEach([15, 30, 45, 60], id: \.self) { n in Text("\(n) min").tag(n) }
                        }.pickerStyle(.segmented)
                        Text("We’ll start with what’s due, keeping each person’s turns within \(minutes) minutes.")
                            .font(.nest(15)).foregroundStyle(Color.muted)
                    } else {
                        let count = selection.filter { done($0) }.count
                        Text(count == selection.count ? "All done together!" : "\(count) of \(selection.count) done")
                            .font(.display(24))
                        ProgressView(value: Double(count), total: Double(max(1, selection.count)))
                    }
                    ForEach(selection) { item in
                        Button {
                            guard let current = store.board.routines[id: item.id], !done(current) else { return }
                            finished.insert(item.id)
                            store.finishRoutine(current)
                        } label: {
                            HStack(spacing: 12) {
                                if sessionIDs != nil { Tick(done(item)) }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.nest(16, .semibold)).strikethrough(done(item))
                                    Text("\(item.room) · \(item.minutes) min").font(.nest(14)).foregroundStyle(
                                        Color.muted)
                                }
                                Spacer()
                                if !done(item) { NestAvatar(name: item.owner) }
                            }.frame(minHeight: 50).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(sessionIDs == nil || done(item))
                        Divider()
                    }
                    if selection.isEmpty && sessionIDs == nil {
                        Text("No routines fit this session. Try a longer reset or check back tomorrow.").panel(.butter)
                    }
                }
            }
            PrimaryButton(sessionIDs == nil ? "Start reset" : "Finish reset", icon: "checkmark") {
                if sessionIDs == nil { sessionIDs = selection.map(\.id) } else { dismiss() }
            }.disabled(sessionIDs == nil && selection.isEmpty)
        }.padding(20).background(Color.snow)
    }
}
