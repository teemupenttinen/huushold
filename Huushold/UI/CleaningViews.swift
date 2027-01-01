import SwiftUI

/// The routines by day or by room.
struct CleaningPlanView: View {
    @Environment(NestStore.self) private var store
    @State private var byRoom = false
    @State private var offering = false
    @State private var opened: Routine?
    /// A new one being written.
    @State private var added: Routine?

    private var routines: [Routine] { store.board.routines }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Cleaning plan").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    if routines.isEmpty {
                        Text("Nothing here yet. Add what suits you with one tap, and change it as you like.")
                            .font(.nest(16, .regular)).foregroundStyle(Color.muted)
                    } else {
                        Picker("Show the plan", selection: $byRoom) {
                            Text("By day").tag(false)
                            Text("By room").tag(true)
                        }.pickerStyle(.segmented).accessibilityIdentifier("plan.by")
                    }
                }
                if !routines.isEmpty {
                    if byRoom { rooms } else { week(CleaningPlan(routines)) }
                }
                adding
            }.page()
        }
        .refreshable { await store.refresh() }
        .sheet(item: $opened) { RoutineGuideView(routine: $0) }
        .sheet(item: $added) { RoutineEditor(routine: $0) }
    }

    // MARK: By day

    @ViewBuilder private func week(_ plan: CleaningPlan) -> some View {
        if !plan.daily.isEmpty { dailyPanel(plan.daily) }
        if !plan.weekly.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { day in dayRow(day, plan.on(day)) }
                }
                if plan.minutes > 0 {
                    Text("\(plan.minutes) minutes a week, besides the daily things.")
                        .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
            }
        }
        if !plan.rest.isEmpty {
            VStack(spacing: 0) {
                NestHeading("Every so many days") { EmptyView() }
                ForEach(plan.rest) { routine in
                    row(routine, detail: routine.paused ? String(localized: "Paused") : "\(Self.left(routine)) · \(routine.rhythmText)")
                }
            }
        }
    }

    /// The little things of every day, on top so they don't fill each day below.
    private func dailyPanel(_ daily: [Routine]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Every day, along the way").font(.nest(17))
                Spacer()
                Text("\(daily.totalMinutes) min").font(.nest(14)).monospacedDigit().foregroundStyle(Color.muted)
            }
            ForEach(daily) { routine in
                Button { opened = routine } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(routine.title).font(.nest(16, .regular))
                        let steps = (routine.guide?.steps ?? []).map(\.title).joined(separator: " · ")
                        if routine.paused {
                            Text("Paused").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                        } else if !steps.isEmpty {
                            Text(steps).font(.nest(15, .regular)).foregroundStyle(Color.muted).multilineTextAlignment(.leading)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("plan.round")
            }
        }.panel()
    }

    private func dayRow(_ day: Int, _ list: [Routine]) -> some View {
        let today = day == Routine.weekday(of: .now)
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Text(Routine.dayShort(day)).font(.nest(16)).foregroundStyle(today ? Color.violet : Color.muted)
                    .frame(width: 34, alignment: .leading).padding(.top, 13)
                    .accessibilityLabel(Routine.dayName(day))
                VStack(alignment: .leading, spacing: 0) {
                    if list.isEmpty {
                        Text("Free").font(.nest(16, .regular)).foregroundStyle(Color.muted).frame(minHeight: 44)
                    }
                    ForEach(list) { routine in row(routine, detail: Self.detail(routine)) }
                }
            }.padding(.vertical, 5)
            Color.hairline.frame(height: 1)
        }
    }

    private static func detail(_ routine: Routine) -> String {
        if routine.paused { return "\(routine.room) · \(String(localized: "Paused"))" }
        let time = routine.remind.map(Routine.clock)
        return [routine.room, String(localized: "\(routine.minutes) min"), time].compactMap { $0 }.joined(separator: " · ")
    }

    private static func left(_ routine: Routine) -> String {
        let days = Day.between(.now, routine.dueDay())
        return days <= 0 ? String(localized: "Today") : days == 1 ? String(localized: "Tomorrow") : String(localized: "in \(days) days")
    }

    private func row(_ routine: Routine, detail: String) -> some View {
        Button { opened = routine } label: {
            RowText(title: routine.title, detail: detail, owner: routine.owner, done: routine.paused)
        }.buttonStyle(.plain).accessibilityIdentifier("plan.routine")
    }

    // MARK: By room

    private var rooms: some View {
        let groups = Dictionary(grouping: routines, by: \.room)
        let names = groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return ForEach(names, id: \.self) { name in
            VStack(spacing: 0) {
                NestHeading("\(name)") { EmptyView() }
                ForEach(groups[name] ?? []) { routine in
                    let rhythm = routine.paused ? String(localized: "Paused") : routine.rhythmText
                    row(routine, detail: "\(rhythm) · \(String(localized: "\(routine.minutes) min"))")
                }
            }
        }
    }

    // MARK: Adding

    private var adding: some View {
        let ready = ReadyRoutines.missing(from: routines)
        return VStack(spacing: 0) {
            if routines.isEmpty || offering {
                ForEach(ready) { item in readyRow(item) }
            } else if !ready.isEmpty {
                AddRow("Add something ready-made") { withAnimation(.snappy) { offering = true } }
                    .accessibilityIdentifier("plan.ready")
            }
            AddRow("Add a routine") { added = Routine(title: "", room: "", owner: store.me, started: .now) }
                .accessibilityIdentifier("plan.add")
        }
    }

    private func readyRow(_ item: ReadyRoutine) -> some View {
        let routine = item.routine(for: store.me)
        return Button {
            withAnimation(.snappy) {
                // Still offering after the first one, when the page began empty.
                offering = true
                // Two quick taps add it once.
                if store.board.routines[id: routine.id] == nil { store.board.routines.append(routine) }
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "plus.circle").font(.system(size: 19)).foregroundStyle(Color.muted).frame(width: 22)
                RowText(title: item.title, detail: "\(item.room) · \(routine.daysText) · \(String(localized: "\(item.minutes) min"))")
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("plan.ready.add")
    }
}

/// With what and how a routine is done. Ticks last only while it's open.
struct RoutineGuideView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let routine: Routine
    @State private var quick = false
    @State private var done = Set<UUID>()
    @State private var editing: Routine?
    @State private var writing: Routine?
    @State private var cleaners = false

    /// As it is now: the other one may have changed it.
    private var current: Routine? { store.board.routines[id: routine.id] }

    var body: some View {
        let shown = current ?? routine
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    SheetTop(title: "\(shown.title)")
                    Text("\(shown.room) · \(shown.minutes) min").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
                if let guide = shown.guide, !guide.isBlank { instructions(guide, shown) } else { missing(shown) }
                links(shown)
            }.page().padding(.top, 18)
        }
        .scrollDismissesKeyboard(.interactively)
        .font(.nest(16)).foregroundStyle(Color.ink).tint(.violet).background(Color.snow)
        .sheet(item: $editing) { RoutineEditor(routine: $0) }
        .sheet(item: $writing) { GuideEditor(routine: $0) }
        .sheet(isPresented: $cleaners) { CleanersView() }
        // Deleted here or by the other one.
        .onChange(of: current == nil) { _, gone in if gone { dismiss() } }
    }

    private func finish() {
        if let current, !current.doneToday { store.finishRoutine(current) }
        dismiss()
    }

    @ViewBuilder private func instructions(_ guide: Guide, _ routine: Routine) -> some View {
        let steps = guide.steps.filter { $0.quick || !quick }
        if guide.hasQuick {
            Picker("How much time", selection: $quick) {
                Text("The whole clean").tag(false)
                Text("Only 5 minutes").tag(true)
            }.pickerStyle(.segmented).accessibilityIdentifier("clean.quick")
        }
        if !guide.take.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Take these").font(.nest(15, .regular)).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader)
                ChipFlow(spacing: 8) {
                    ForEach(guide.take, id: \.self) { thing in
                        Text(thing).font(.nest(16, .regular)).padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Color.field, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
            }
        }
        if !steps.isEmpty {
            VStack(spacing: 0) {
                ForEach(steps) { step in stepRow(step) }
            }
        }
        doneButton(routine, steps)
        if !guide.kid.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "heart").font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text("A child can help").font(.nest(16))
                    Text(guide.kid).font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
            }.panel()
        }
        VStack(alignment: .leading, spacing: 10) {
            LinkRow("Can I use this here?", icon: "questionmark.circle") { cleaners = true }
                .accessibilityIdentifier("clean.canuse")
            NeverMix()
        }
        OwnNotes(routine: routine.id, text: guide.own)
    }

    private func stepRow(_ step: GuideStep) -> some View {
        let on = done.contains(step.id)
        return Button {
            if on { done.remove(step.id) } else { done.insert(step.id) }
        } label: {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 14) {
                    Tick(on)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(step.title).font(.nest(17))
                        if !step.how.isEmpty { Text(step.how).font(.nest(15, .regular)).foregroundStyle(Color.muted) }
                    }.multilineTextAlignment(.leading).opacity(on ? 0.5 : 1)
                    Spacer(minLength: 0)
                }.padding(.vertical, 12).frame(minHeight: 61)
                Color.hairline.frame(height: 1)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("clean.step")
    }

    /// Part of it is enough. There's nothing to tick when it's already done today or on a pause.
    @ViewBuilder private func doneButton(_ routine: Routine, _ steps: [GuideStep]) -> some View {
        if routine.doneToday || routine.paused {
            Text(routine.paused ? "Paused" : "Done today").font(.nest(15, .regular)).foregroundStyle(Color.muted)
        } else {
            let all = steps.allSatisfy { done.contains($0.id) }
            let title: LocalizedStringKey = steps.isEmpty ? "It’s done" : all ? "All done" : "This is enough for today"
            Button(action: finish) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .medium))
                    Text(title).font(.nest(16, .medium))
                }
            }
            .buttonStyle(CapsuleActionStyle(primary: all)).disabled(!steps.isEmpty && done.isEmpty)
            .accessibilityIdentifier("clean.done")
        }
    }

    @ViewBuilder private func missing(_ routine: Routine) -> some View {
        let ready = ReadyRoutines.guide(for: routine.title)
        VStack(alignment: .leading, spacing: 12) {
            Text("No instructions yet. Write them once, and neither of you has to think about it again.")
                .font(.nest(16, .regular))
            if let ready {
                PrimaryButton("Suggest instructions", icon: "sparkles") {
                    var guide = ready
                    guide.own = current?.guide?.own ?? ""
                    withAnimation(.snappy) { store.board.routines[id: routine.id]?.guide = guide }
                }.accessibilityIdentifier("clean.suggest")
            }
            LittleButton("Write them yourself") { writing = routine }.accessibilityIdentifier("clean.write")
        }.panel()
        doneButton(routine, [])
    }

    private func links(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let guide = routine.guide, !guide.isBlank {
                quiet("Edit the instructions", id: "clean.write") { writing = routine }
            }
            quiet("Edit the routine", id: "clean.edit") { editing = routine }
        }
    }

    private func quiet(_ title: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.nest(15)).foregroundStyle(Color.muted).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

/// The home's own words about a routine, such as where the cloths are. Saved when typing ends.
private struct OwnNotes: View {
    @Environment(NestStore.self) private var store
    let routine: UUID
    @State private var text: String
    /// What it said when typing began. Unchanged text isn't saved over what the other one wrote meanwhile.
    @State private var before: String
    @FocusState private var focused: Bool

    init(routine: UUID, text: String) {
        self.routine = routine
        _text = State(initialValue: text)
        _before = State(initialValue: text)
    }

    private var saved: String { store.board.routines[id: routine]?.guide?.own ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NestHeading("Our own notes") { EmptyView() }
            TextField("Such as where the cloths are", text: $text, axis: .vertical).lineLimit(2...8)
                .focused($focused).listFieldStyle().accessibilityIdentifier("clean.own")
        }
        .onChange(of: focused) { if !focused { save() } }
        .onChange(of: saved) { if !focused { (text, before) = (saved, saved) } }
        .onDisappear { save() }
    }

    private func save() {
        let new = text.trimmed
        guard new != before.trimmed else { return }
        store.board.routines[id: routine]?.guide?.own = new
        before = new
    }
}

/// Writing or changing how a routine is done.
private struct GuideEditor: View {
    @Environment(NestStore.self) private var store
    let routine: Routine
    /// One thing per line.
    @State private var take: String
    @State private var steps: [GuideStep]
    @State private var kid: String

    init(routine: Routine) {
        self.routine = routine
        let guide = routine.guide ?? Guide()
        _take = State(initialValue: guide.take.joined(separator: "\n"))
        _steps = State(initialValue: guide.steps.isEmpty ? [GuideStep(title: "", quick: true)] : guide.steps)
        _kid = State(initialValue: guide.kid)
    }

    private var written: Guide {
        var guide = Guide(
            take: take.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }, steps: [], kid: kid.trimmed)
        for step in steps where !step.title.trimmed.isEmpty {
            guide.steps.append(GuideStep(id: step.id, title: step.title.trimmed, how: step.how.trimmed, quick: step.quick))
        }
        return guide
    }

    var body: some View {
        LibrarySheetFrame(heading: "Instructions", action: "Save the instructions") {
            store.board.routines[id: routine.id]?.apply(written, changedFrom: routine.guide)
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                label("Take these")
                TextField("One thing per line", text: $take, axis: .vertical).lineLimit(2...10).listFieldStyle()
                    .accessibilityIdentifier("guide.take")
            }
            VStack(alignment: .leading, spacing: 10) {
                label("In this order")
                ForEach($steps) { $step in stepFields($step) }
                AddRow("Add a step") { steps.append(GuideStep(title: "")) }.accessibilityIdentifier("guide.add")
            }
            VStack(alignment: .leading, spacing: 8) {
                label("What a child can do")
                TextField("Such as taking the towels to the laundry", text: $kid, axis: .vertical).lineLimit(1...4)
                    .listFieldStyle().accessibilityIdentifier("guide.kid")
            }
        }
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.nest(15, .regular)).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader)
    }

    private func stepFields(_ step: Binding<GuideStep>) -> some View {
        let id = step.wrappedValue.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("What to do", text: step.title, axis: .vertical).font(.nest(17))
                    .accessibilityIdentifier("guide.title")
                Menu("Step options", systemImage: "ellipsis") {
                    if steps.first?.id != id {
                        Button("Move up", systemImage: "arrow.up") { moveUp(id) }
                    }
                    Button("Remove the step", systemImage: "trash", role: .destructive) { steps.removeAll { $0.id == id } }
                }.labelStyle(.iconOnly).foregroundStyle(Color.muted).frame(minWidth: 36, minHeight: 36)
            }
            TextField("With what and how", text: step.how, axis: .vertical).font(.nest(15, .regular))
                .accessibilityIdentifier("guide.how")
            Toggle("Also when there are only 5 minutes", isOn: step.quick).font(.nest(15, .regular)).foregroundStyle(Color.muted)
        }.listFieldStyle()
    }

    private func moveUp(_ id: UUID) {
        guard let index = steps.firstIndex(where: { $0.id == id }), index > 0 else { return }
        withAnimation(.snappy) { steps.swapAt(index, index - 1) }
    }
}

/// Whether a cleaner can be used on a surface.
struct CleanersView: View {
    @State private var cleaner = Cleaner.dish

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SheetTop(title: "Can I use this here?")
                ChipFlow(spacing: 8) {
                    ForEach(Cleaner.allCases) { item in chip(item) }
                }
                Text(cleaner.about).font(.nest(16, .regular)).foregroundStyle(Color.muted)
                VStack(spacing: 0) {
                    ForEach(Surface.allCases) { surface in row(surface) }
                }
                NeverMix()
                Text("The label on the bottle and the surface’s own care instructions come first.")
                    .font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }.page().padding(.top, 18)
        }
        .font(.nest(16)).foregroundStyle(Color.ink).tint(.violet).background(Color.snow)
    }

    private func chip(_ item: Cleaner) -> some View {
        let on = item == cleaner
        return Button { cleaner = item } label: {
            Text(item.name).font(.nest(15, .regular)).padding(.horizontal, 15).frame(minHeight: 40)
                .foregroundStyle(on ? Color.paper : Color.ink)
                .background(on ? Color.ink : Color.field, in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("canuse.\(item.rawValue)")
    }

    private func row(_ surface: Surface) -> some View {
        let answer = cleaner.use(on: surface)
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: answer.verdict.symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(answer.verdict.color).frame(width: 30, height: 30)
                    .background(Color.field, in: Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(surface.name).font(.nest(17))
                    Text(answer.why).font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
                Text(answer.verdict.word).font(.nest(15)).foregroundStyle(answer.verdict.color).fixedSize()
            }.padding(.vertical, 10).frame(minHeight: 61)
            Color.hairline.frame(height: 1)
        }.accessibilityElement(children: .combine)
    }
}

private extension Cleaner.Verdict {
    var word: LocalizedStringKey {
        switch self {
        case .yes: "Fine"
        case .care: "With care"
        case .no: "Not here"
        }
    }
    var symbol: String {
        switch self {
        case .yes: "checkmark"
        case .care: "exclamationmark.triangle"
        case .no: "xmark"
        }
    }
    var color: Color {
        switch self {
        case .yes: .ink
        case .care: .muted
        case .no: .violet
        }
    }
}

/// The one thing about cleaners that must not be missed.
private struct NeverMix: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 16)).accessibilityHidden(true)
            Text("Never mix chlorine with other cleaners, acids above all. It makes a poisonous gas.")
                .font(.nest(15, .regular)).fixedSize(horizontal: false, vertical: true)
        }.foregroundStyle(Color.violet)
    }
}

/// Small things side by side, on as many lines as they need.
private struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let places = arrange(subviews, width: bounds.width)
        for (subview, point) in zip(subviews, places.points) {
            subview.place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var (x, y, line, widest): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}
