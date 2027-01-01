import SwiftUI

/// Each one’s responsibilities, and what’s open in them.
struct DutiesView: View {
    @Environment(NestStore.self) private var store
    @State private var adding = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Responsibilities").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    Text("Each keeps their own. Both see what’s going on, so either can lend a hand early.")
                        .font(.nest(15, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                }
                ForEach([store.partner, store.me], id: \.self) { section($0) }
                AddRow(store.board.duties.isEmpty ? "Add your first responsibility" : "Add a responsibility") { adding = true }
                    .accessibilityIdentifier("duty.add")
            }.page()
        }
        .foregroundStyle(Color.ink)
        .toolbar(.visible, for: .navigationBar)
        .refreshable { await store.refresh() }
        .sheet(isPresented: $adding) { DutyEditor(duty: Duty(title: "", icon: DutyIcon.all[0].symbol, owner: store.me), existing: false) }
    }

    @ViewBuilder private func section(_ name: String) -> some View {
        let duties = store.board.duties.filter { $0.owner == name }
        if !duties.isEmpty {
            VStack(spacing: 0) {
                NestHeading("\(name)") { NestAvatar(name: name).accessibilityHidden(true) }
                ForEach(duties) { row($0) }
            }
        }
    }

    private func row(_ duty: Duty) -> some View {
        NavigationLink(value: Route.duty(duty.id)) {
            HStack(spacing: 14) {
                Image(systemName: duty.icon).font(.system(size: 17)).foregroundStyle(duty.heavy ? Color.violet : Color.muted).frame(width: 22)
                RowText(title: duty.title, detail: detail(duty))
                if duty.heavy { Text("Heavy now").font(.nest(14)).foregroundStyle(Color.violet).fixedSize() }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("duty.open")
    }

    private func detail(_ duty: Duty) -> String {
        let open = store.board.openTasks(in: duty.id)
        var parts = [open.isEmpty ? String(localized: "Nothing open") : String(localized: "\(open.count) open")]
        if open.contains(where: { $0.waiting != nil }) { parts.append(String(localized: "waiting for a reply")) }
        if duty.own { parts.append(String(localized: "no help needed")) }
        return parts.joined(separator: " · ")
    }
}

/// One responsibility.
struct DutyView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var editing = false
    @State private var adding = false

    var body: some View {
        if let duty = store.board.duties[id: id] {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(duty)
                    if duty.owner == store.me { switches(duty) }
                    HelpDoneRow(about: [id])
                    open(duty)
                    if !duty.pieces.isEmpty { pieces(duty) }
                    if !duty.know.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            NestHeading("Good to know") { EmptyView() }
                            Text(duty.know).font(.nest(16, .regular)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.page()
            }
            .foregroundStyle(Color.ink)
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                if duty.owner == store.me {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Edit", systemImage: "pencil") { editing = true }
                            .labelStyle(.iconOnly).tint(Color.ink).accessibilityIdentifier("duty.edit")
                    }
                }
            }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $editing) { DutyEditor(duty: duty, existing: true) }
            .onDisappear { store.helping.clearDone() }
            .onChange(of: store.board.duties[id: id] == nil) { if store.board.duties[id: id] == nil { dismiss() } }
        } else {
            ContentUnavailableView("Responsibility removed", systemImage: "person.2")
        }
    }

    private func header(_ duty: Duty) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(duty.title).font(.page).tracking(-0.9).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            HStack(spacing: 7) {
                NestAvatar(name: duty.owner).accessibilityHidden(true)
                Text(duty.owner).foregroundStyle(Color.muted)
                if duty.heavy {
                    Text(verbatim: "·").foregroundStyle(Color.violet).accessibilityHidden(true)
                    Text("Heavy now").foregroundStyle(Color.violet)
                }
            }.font(.nest(14, .regular))
            if !duty.about.isEmpty {
                Text(duty.about).font(.nest(16, .regular)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One or the other: what’s heavy isn’t handled alone.
    private func switches(_ duty: Duty) -> some View {
        VStack(spacing: 0) {
            Toggle("This is heavy right now", isOn: Binding(get: { duty.heavy }, set: { mark(heavy: $0, own: $0 ? false : duty.own) }))
                .frame(minHeight: 44).accessibilityIdentifier("duty.heavy")
            Toggle("I’ll handle this alone", isOn: Binding(get: { duty.own }, set: { mark(heavy: $0 ? false : duty.heavy, own: $0) }))
                .frame(minHeight: 44).accessibilityIdentifier("duty.own")
        }.font(.nest(16, .regular)).tint(.violet).panel()
    }

    private func mark(heavy: Bool, own: Bool) {
        guard var duty = store.board.duties[id: id] else { return }
        duty.heavy = heavy
        duty.own = own
        store.board.duties[id: id] = duty
    }

    private func open(_ duty: Duty) -> some View {
        let tasks = store.board.openTasks(in: id)
        return VStack(spacing: 0) {
            NestHeading("Still open") { EmptyView() }
            if tasks.isEmpty && !adding {
                Text("Nothing open").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            ForEach(tasks) { task in
                NavigationLink(value: Route.task(task.id)) { RowText(title: task.title, detail: Self.detail(task), owner: task.owner) }
                    .buttonStyle(.plain).accessibilityIdentifier("duty.task")
            }
            if duty.owner == store.me {
                if adding {
                    NewTaskField(duty: id, adding: $adding)
                } else {
                    AddRow("Add a task") { adding = true }.accessibilityIdentifier("duty.newtask")
                }
            }
        }
    }

    /// How it stands: "In progress · no reply in 6 days".
    private static func detail(_ task: NestTask) -> String {
        var parts: [String] = []
        if task.doing == true { parts.append(String(localized: "In progress")) }
        if task.help == .ask { parts.append(String(localized: "Would like help")) }
        if task.help == .own { parts.append(String(localized: "No help needed")) }
        if let waiting = task.waiting {
            switch Day.between(waiting, .now) {
            case ..<1: parts.append(String(localized: "waiting for a reply"))
            case 1: parts.append(String(localized: "no reply in a day"))
            case let days: parts.append(String(localized: "no reply in \(days) days"))
            }
        }
        if let due = task.due { parts.append(TaskRow.day(due)) }
        return parts.joined(separator: " · ").sentenceCased
    }

    private func pieces(_ duty: Duty) -> some View {
        let open = Set(store.board.openTasks(in: id).map(\.title))
        return VStack(spacing: 0) {
            NestHeading("What helps") { EmptyView() }
            ForEach(Array(duty.pieces.enumerated()), id: \.offset) { _, piece in
                HStack(spacing: 14) {
                    Text(piece).font(.nest(16, .regular)).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if duty.owner != store.me {
                        LittleButton("I’ll do this") { withAnimation(.snappy) { store.helping.take(piece: piece, of: id, in: store) } }
                            .disabled(open.contains(piece)).accessibilityIdentifier("duty.piece")
                    }
                }.frame(minHeight: 56)
            }
        }
    }
}

/// The few pictures a responsibility can have.
struct DutyIcon: Identifiable {
    let symbol: String
    let name: LocalizedStringKey
    var id: String { symbol }

    @MainActor static let all = [
        DutyIcon(symbol: "house", name: "Home"), DutyIcon(symbol: "tshirt", name: "Clothes"), DutyIcon(symbol: "backpack", name: "School"),
        DutyIcon(symbol: "gift", name: "Gifts"), DutyIcon(symbol: "bag", name: "Hobbies"), DutyIcon(symbol: "heart", name: "Health"),
        DutyIcon(symbol: "sun.max", name: "Mornings and evenings"), DutyIcon(symbol: "sparkles", name: "Cleaning"),
        DutyIcon(symbol: "car", name: "Car"), DutyIcon(symbol: "leaf", name: "Garden"), DutyIcon(symbol: "pawprint", name: "Pets"),
        DutyIcon(symbol: "frying.pan", name: "Food"), DutyIcon(symbol: "banknote", name: "Money"), DutyIcon(symbol: "person", name: "Person"),
    ]
}

struct DutyEditor: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var duty: Duty
    @State private var pieces: String
    @State private var removing = false
    let existing: Bool
    /// Saving applies only the fields edited here, so what changed elsewhere meanwhile is kept.
    private let original: Duty

    init(duty: Duty, existing: Bool) {
        _duty = State(initialValue: duty)
        _pieces = State(initialValue: duty.pieces.joined(separator: "\n"))
        original = duty
        self.existing = existing
    }

    var body: some View {
        LibrarySheetFrame(
            heading: existing ? "Edit responsibility" : "New responsibility", action: "Save", disabled: duty.title.trimmed.isEmpty, onCommit: save
        ) {
            labelled("Name") {
                TextField("Hobbies", text: $duty.title).listFieldStyle().accessibilityIdentifier("duty.title")
            }
            icons
            labelled("Whose is it?") {
                Picker("Whose is it?", selection: $duty.owner) {
                    Text(store.me).tag(store.me)
                    Text(store.partner).tag(store.partner)
                }.pickerStyle(.segmented).accessibilityIdentifier("duty.owner")
            }
            labelled("What it includes") {
                TextField("Signing up, absences, gear", text: $duty.about, axis: .vertical).lineLimit(2...6).listFieldStyle()
                    .accessibilityIdentifier("duty.about")
            }
            labelled("What would help, one per line") {
                TextField("Pack the bag the night before", text: $pieces, axis: .vertical).lineLimit(3...8).listFieldStyle()
                    .accessibilityIdentifier("duty.pieces")
            }
            labelled("Good to know") {
                TextField("Contacts, sizes, habits", text: $duty.know, axis: .vertical).lineLimit(2...8).listFieldStyle()
                    .accessibilityIdentifier("duty.know")
            }
            if existing {
                Button("Delete responsibility", systemImage: "trash", role: .destructive) { removing = true }
                    .font(.nest(15, .medium)).foregroundStyle(.red).accessibilityIdentifier("duty.delete")
            }
        }
        .confirmationDialog("Delete this responsibility?", isPresented: $removing, titleVisibility: .visible) {
            Button("Delete responsibility", role: .destructive) {
                store.board.duties[id: duty.id] = nil
                dismiss()
            }
        } message: {
            Text("Its tasks stay.")
        }
    }

    private var icons: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(DutyIcon.all) { icon in
                let chosen = duty.icon == icon.symbol
                Button { duty.icon = icon.symbol } label: {
                    Image(systemName: icon.symbol).font(.system(size: 17))
                        .foregroundStyle(chosen ? Color.paper : Color.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(chosen ? Color.ink : Color.field, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain).accessibilityLabel(Text(icon.name)).accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("duty.icon.\(icon.symbol)")
            }
        }
    }

    private func labelled(_ title: LocalizedStringKey, @ViewBuilder _ field: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.nest(14)).foregroundStyle(Color.muted)
            field()
        }
    }

    private func save() {
        var edited = duty
        edited.title = edited.title.trimmed
        edited.about = edited.about.trimmed
        edited.know = edited.know.trimmed
        edited.pieces = pieces.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
        guard existing else {
            store.board.duties.append(edited)
            return
        }
        // Deleted elsewhere while editing: don't bring it back.
        guard var current = store.board.duties[id: duty.id] else { return }
        func apply<T: Equatable>(_ path: WritableKeyPath<Duty, T>) {
            if edited[keyPath: path] != original[keyPath: path] { current[keyPath: path] = edited[keyPath: path] }
        }
        apply(\.title)
        apply(\.icon)
        apply(\.owner)
        apply(\.about)
        apply(\.pieces)
        apply(\.know)
        store.board.duties[id: duty.id] = current
    }
}

// MARK: This week

/// What weighs this week, and what the other one could take.
struct WeekHelpView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var heavy = Set<UUID>()
    @State private var routines = Set<UUID>()
    @State private var words = ""
    @State private var opened = false

    private var ownDuties: [Duty] { store.board.duties.filter { $0.owner == store.me && !$0.own } }
    private var ownRoutines: [Routine] { store.board.routines.filter { $0.owner == store.me && $0.helping == nil && !$0.paused } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SheetTop(title: "This week")
                theirs
                offers
                mine
                PrimaryButton("Done", icon: "checkmark") {
                    store.tellWeek(heavy: heavy, routines: routines, words: words.trimmed)
                    dismiss()
                }.accessibilityIdentifier("week.send")
            }.page().padding(.top, 18)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(Color.ink).background(Color.snow)
        .presentationDragIndicator(.visible).presentationCornerRadius(31)
        .onAppear(perform: open)
        .onDisappear { store.helping.clearDone() }
    }

    private func open() {
        guard !opened else { return }
        opened = true
        heavy = Set(ownDuties.filter(\.heavy).map(\.id))
        routines = Set(ownRoutines.filter { $0.isHeavy() }.map(\.id))
        words = store.board.freshWeekNote(by: store.me)?.words ?? ""
    }

    @ViewBuilder private var theirs: some View {
        let note = store.board.freshWeekNote(by: store.partner)
        let things = store.board.heavyThings(of: store.partner)
        if note != nil || !things.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    NestAvatar(name: store.partner).accessibilityHidden(true)
                    Text("\(store.partner): what’s heavy now").font(.nest(15))
                }
                Text(things.isEmpty ? String(localized: "Nothing in particular") : things.joined(separator: " · "))
                    .font(.display(20)).fixedSize(horizontal: false, vertical: true)
                if let words = note?.words, !words.isEmpty {
                    Text(verbatim: "“\(words)”").font(.nest(16, .regular)).fixedSize(horizontal: false, vertical: true)
                }
            }.panel()
        }
    }

    @ViewBuilder private var offers: some View {
        let tasks = store.helpful.prefix(3)
        let heavyOnes = store.heavyRoutines
        if !tasks.isEmpty || !heavyOnes.isEmpty || store.helping.done != nil {
            VStack(alignment: .leading, spacing: 0) {
                NestHeading("Choose what you’ll take") { EmptyView() }
                HelpDoneRow()
                ForEach(tasks) { reason in
                    HelpCard(reason: reason) { store.open(AgentLog.Link(kind: .task, id: reason.id)) }
                }
                ForEach(heavyOnes) { HeavyRoutineCard(routine: $0) }
            }
        }
    }

    private var mine: some View {
        VStack(alignment: .leading, spacing: 12) {
            NestHeading("What’s heavy for you right now?") { EmptyView() }
            if !ownDuties.isEmpty {
                ChipFlow {
                    ForEach(ownDuties) { duty in
                        chip(duty.title, icon: duty.icon, on: heavy.contains(duty.id)) { toggle(duty.id, in: $heavy) }
                            .accessibilityIdentifier("week.duty")
                    }
                }
            }
            if !ownRoutines.isEmpty {
                Text("Routines").font(.nest(13, .regular)).foregroundStyle(Color.muted)
                ChipFlow {
                    ForEach(ownRoutines) { routine in
                        chip(routine.title, icon: "sparkles", on: routines.contains(routine.id)) { toggle(routine.id, in: $routines) }
                            .accessibilityIdentifier("week.routine")
                    }
                }
            }
            TextField("What would help most? (optional)", text: $words, axis: .vertical).font(.nest(16, .regular)).lineLimit(2...6).listFieldStyle()
                .accessibilityIdentifier("week.words")
            Text("\(store.partner) sees this. Your responsibilities stay yours.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
        }
    }

    private func toggle(_ id: UUID, in chosen: Binding<Set<UUID>>) {
        if chosen.wrappedValue.contains(id) { chosen.wrappedValue.remove(id) } else { chosen.wrappedValue.insert(id) }
    }

    private func chip(_ title: String, icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 14)).accessibilityHidden(true)
                Text(title).font(.nest(15, .regular)).multilineTextAlignment(.leading)
            }
            .foregroundStyle(on ? Color.paper : Color.ink)
            .padding(.horizontal, 15).padding(.vertical, 8).frame(minHeight: 40)
            .background(on ? Color.ink : Color.field, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Things side by side, going on to the next line when one is full.
private struct ChipFlow: Layout {
    private static let gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width).frames
        for (index, frame) in frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var line: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += line + Self.gap
                line = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + Self.gap
            line = max(line, size.height)
            widest = max(widest, x - Self.gap)
        }
        return (frames, CGSize(width: widest, height: y + line))
    }
}

// MARK: Helping

/// At the top of the suggestions on Home: where a hand is useful.
struct HelpSuggestions: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        let tasks = store.helpful
        let routines = store.heavyRoutines
        if !tasks.isEmpty || !routines.isEmpty || store.helping.done != nil {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("You could help")
                    Spacer()
                    Button {
                        store.tab = .household
                        store.path = [.duties]
                    } label: {
                        Text(tasks.count > 2 ? "\(tasks.count - 2) more" : "See all").frame(minHeight: 36).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("help.more")
                }.font(.nest(15)).foregroundStyle(Color.muted)
                HelpDoneRow()
                ForEach(tasks.prefix(2)) { reason in
                    HelpCard(reason: reason) { store.path.append(.task(reason.id)) }
                }
                ForEach(routines.prefix(2)) { HeavyRoutineCard(routine: $0) }
            }.padding(.bottom, 10)
        }
    }
}

/// What the last tap took, with Undo. With `about`, only when it’s about one of those.
private struct HelpDoneRow: View {
    @Environment(NestStore.self) private var store
    var about: [UUID]? = nil

    var body: some View {
        if let done = store.helping.done, about?.contains(done.about) ?? true {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.muted).frame(width: 22)
                Text(done.text).font(.nest(15, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Undo") { withAnimation(.snappy) { store.helping.undo(in: store) } }
                    .font(.nest(15, .medium)).foregroundStyle(Color.violet).frame(minHeight: 44).accessibilityIdentifier("help.undo")
            }.padding(.bottom, 8)
        }
    }
}

private struct HelpCard: View {
    @Environment(NestStore.self) private var store
    let reason: HelpReason
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                HelpCardText(
                    icon: reason.duty?.icon ?? "checkmark.circle", title: reason.task.title,
                    detail: [reason.text, reason.duty?.title ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
            }.buttonStyle(.plain).accessibilityIdentifier("help.open")
            HStack(spacing: 8) {
                TakeHelp(task: reason.task)
                LittleButton("Not now") { withAnimation(.snappy) { store.helping.postpone(reason.id) } }.accessibilityIdentifier("help.later")
            }.padding(.leading, 36)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain).accessibilityIdentifier("help.card")
    }
}

/// A routine the other one marked as heavy. Taking it is for this time only.
private struct HeavyRoutineCard: View {
    @Environment(NestStore.self) private var store
    let routine: Routine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HelpCardText(
                icon: "sparkles", title: routine.title,
                detail: String(localized: "Heavy for \(routine.owner) this week") + " · " + String(localized: "\(routine.minutes) min"))
            HStack(spacing: 8) {
                LittleButton("I’ll do it this time", dark: true) {
                    withAnimation(.snappy) { store.helping.take(routine: routine.id, in: store) }
                }.accessibilityIdentifier("help.routine")
                LittleButton("Not now") { withAnimation(.snappy) { store.helping.postpone(routine.id) } }.accessibilityIdentifier("help.later")
            }.padding(.leading, 36)
        }.padding(.vertical, 10)
    }
}

private struct HelpCardText: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22, height: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.nest(17, .regular)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.nest(13, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }.contentShape(Rectangle())
    }
}

/// Takes a task on. One with steps asks which part.
private struct TakeHelp: View {
    @Environment(NestStore.self) private var store
    let task: NestTask

    var body: some View {
        let steps = task.openSteps(of: task.owner)
        if steps.isEmpty {
            LittleButton("I’ll do this", dark: true) { take() }.accessibilityIdentifier("help.take")
        } else {
            Menu {
                Section("Which part will you take?") {
                    ForEach(steps) { step in
                        Button(step.title, systemImage: "checkmark.circle") {
                            withAnimation(.snappy) { store.helping.take(step: step.id, of: task.id, in: store) }
                        }.accessibilityIdentifier("help.step")
                    }
                }
                Button("All of it", systemImage: "checkmark") { take() }.accessibilityIdentifier("help.all")
            } label: {
                Text("Take a part").font(.nest(14, .medium)).padding(.horizontal, 16).frame(minHeight: 38)
                    .foregroundStyle(Color.paper).background(Color.ink, in: Capsule())
            }.accessibilityIdentifier("help.take")
        }
    }

    private func take() { withAnimation(.snappy) { store.helping.take(task: task.id, in: store) } }
}

/// On Home: what the other one has taken on.
struct HelpTaken: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        let tasks = store.board.helpedTasks(of: store.me)
        let routines = store.board.routines.filter { $0.helping == store.me }
        if !tasks.isEmpty || !routines.isEmpty {
            VStack(spacing: 0) {
                NestHeading("\(store.partner) is helping") { EmptyView() }
                ForEach(tasks) { task in
                    row(title(task), detail: task.helping == nil ? task.title : store.board.duty(of: task)?.title ?? "") {
                        store.path.append(.task(task.id))
                    }
                }
                ForEach(routines) { routine in
                    row(routine.title, detail: String(localized: "This time")) { store.open(AgentLog.Link(kind: .routine, id: routine.id)) }
                }
            }
        }
    }

    /// The whole task, or the parts taken.
    private func title(_ task: NestTask) -> String {
        task.helping != nil ? task.title : task.openSteps(of: store.partner).map(\.title).joined(separator: ", ")
    }

    private func row(_ title: String, detail: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle").font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                RowText(title: title, detail: detail, owner: store.partner)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("help.taken")
    }
}

/// On a task’s page: taking it, or how much the other one is asked in.
struct TaskHelp: View {
    @Environment(NestStore.self) private var store
    @Environment(\.openPage) private var openPage
    let task: NestTask

    private var mine: Bool { task.owner == store.me }
    /// An everyday task has nothing here.
    private func shown(_ duty: Duty?) -> Bool {
        guard task.completed == nil, !store.isDisplay else { return false }
        return duty != nil || task.help == .ask || task.waiting != nil || task.doing == true || task.helping != nil
            || store.helping.done?.about == task.id
    }

    var body: some View {
        let duty = store.board.duty(of: task)
        if shown(duty) {
            VStack(alignment: .leading, spacing: 18) {
                if let duty { link(duty) }
                doing
                HelpDoneRow(about: [task.id])
                if let helping = task.helping {
                    Text("\(task.owner) is helping \(helping).").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                } else if !mine {
                    offer
                    message
                } else if duty == nil || duty?.owner == store.me {
                    wishes
                    message
                }
            }
            .onDisappear { store.helping.clearDone() }
        }
    }

    private func link(_ duty: Duty) -> some View {
        NavigationLink(value: Route.duty(duty.id)) {
            HStack(spacing: 8) {
                Image(systemName: duty.icon).font(.system(size: 15))
                Text(duty.title).font(.nest(15, .regular))
            }.foregroundStyle(Color.muted).frame(minHeight: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("duty.open")
    }

    @ViewBuilder private var doing: some View {
        if mine {
            Toggle("I’m on it now", isOn: Binding(get: { task.doing == true }, set: { store.board.tasks[id: task.id]?.doing = $0 ? true : nil }))
                .font(.nest(16, .regular)).tint(.violet).frame(minHeight: 44).accessibilityIdentifier("task.doing")
        } else if task.doing == true {
            Label("\(task.owner) is on it now", systemImage: "clock").font(.nest(15)).foregroundStyle(Color.violet)
        }
    }

    @ViewBuilder private var offer: some View {
        if let reason = store.board.helpReason(task, for: store.me) {
            VStack(alignment: .leading, spacing: 12) {
                if !reason.text.isEmpty { Text(reason.text).font(.nest(15, .regular)).fixedSize(horizontal: false, vertical: true) }
                TakeHelp(task: task)
            }.panel()
        }
    }

    private var wishes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Would you like help?").font(.nest(15))
            HStack(spacing: 4) {
                wish(.show, String(localized: "Can help"))
                wish(.ask, String(localized: "I’d like help"))
                wish(.own, String(localized: "I’ll do it"))
            }.padding(4).background(Color.field, in: RoundedRectangle(cornerRadius: 14))
            Toggle("Waiting for a reply", isOn: Binding(get: { task.waiting != nil }, set: { store.board.tasks[id: task.id]?.waiting = $0 ? .now : nil }))
                .font(.nest(15, .regular)).tint(.violet).frame(minHeight: 44).accessibilityIdentifier("help.waiting")
            Text("\(store.partner) always sees what’s open, whichever you choose.")
                .font(.nest(13, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
        }.panel()
    }

    private func wish(_ wish: HelpWish, _ title: String) -> some View {
        ChoiceButton(title: title, selected: (task.help ?? .show) == wish) { store.board.tasks[id: task.id]?.help = wish }
            .accessibilityIdentifier("help.choose.\(wish.rawValue)")
    }

    private var message: some View {
        LittleButton("Write a message together") {
            let letter = Letter(about: task.title, duty: store.board.duty(of: task)?.id, by: store.me)
            store.board.letters.insert(letter, at: 0)
            if let openPage { openPage(.letter(letter.id)) } else { store.path.append(.letter(letter.id)) }
        }.accessibilityIdentifier("letter.fromTask")
    }
}
