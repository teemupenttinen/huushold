import SwiftUI

/// The laundry, for the one who looks after it and for the one who helps.
struct LaundryView: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        ScrollView {
            Group {
                if let laundry = store.board.laundry {
                    TimelineView(.everyMinute) { LaundryPage(laundry: laundry, now: $0.date) }
                } else {
                    LaundryStart()
                }
            }.page()
        }
        .toolbar {
            if let laundry = store.board.laundry, laundry.owner == store.me {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Laundry options", systemImage: "ellipsis") {
                        Button("\(store.partner) looks after this from now on", systemImage: "person.2") {
                            store.board.laundry?.handOver(to: store.partner)
                        }
                    }.tint(Color.ink).accessibilityIdentifier("laundry.options")
                }
            }
        }
    }
}

/// Before anyone has said who looks after it.
private struct LaundryStart: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Laundry").font(.page).tracking(-0.9)
                Text("One of you looks after the whole, and the other gets a reminder when a hand is useful.")
                    .font(.nest(16, .regular)).foregroundStyle(Color.muted)
            }
            VStack(alignment: .leading, spacing: 4) {
                NestHeading("Who looks after it?") { EmptyView() }
                person(store.me, id: "laundry.owner.me")
                person(store.partner, id: "laundry.owner.partner")
            }
        }
    }

    private func person(_ name: String, id: String) -> some View {
        Button {
            // The other one may have answered at the same time.
            if store.board.laundry == nil { store.board.laundry = Laundry(owner: name) }
        } label: {
            HStack(spacing: 14) {
                NestAvatar(name: name, size: 32).accessibilityHidden(true)
                Text(name).font(.nest(17, .regular)).foregroundStyle(Color.ink)
                Spacer()
            }.frame(minHeight: 56).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

private struct LaundryPage: View {
    @Environment(NestStore.self) private var store
    let laundry: Laundry
    let now: Date
    @AppStorage(LaundryNotices.key(.laundryDay)) private var tellDay = LaundryNotices.standard(.laundryDay)
    @AppStorage(LaundryNotices.key(.laundryReady)) private var tellReady = LaundryNotices.standard(.laundryReady)
    @AppStorage(LaundryNotices.key(.laundryFold)) private var tellFold = LaundryNotices.standard(.laundryFold)

    private var mine: Bool { store.me == laundry.owner }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Laundry").font(.page).tracking(-0.9)
                Text(
                    mine
                        ? "This is yours. \(store.partner) is reminded of the parts where help is welcome."
                        : "\(laundry.owner) looks after this. You’re reminded when a hand is useful."
                ).font(.nest(16, .regular)).foregroundStyle(Color.muted)
            }
            LaundryStatus(laundry: laundry, now: now)
            VStack(alignment: .leading, spacing: 0) {
                NestHeading("This load") { EmptyView() }
                ForEach(laundry.steps) { step($0) }
            }
            days
            if !mine { reminders }
        }
        .onChange(of: [tellDay, tellReady, tellFold]) { Reminders.shared.update(store) }
    }

    private func step(_ step: Laundry.Step) -> some View {
        let done = laundry.isDone(step.id, at: now)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(step.id.title).font(.nest(17, .regular)).foregroundStyle(done ? Color.muted : Color.ink)
                Text(detail(step, done: done)).font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let by = step.by { NestAvatar(name: by, size: 28) }
            if !done { choice(step) }
        }
        .frame(minHeight: 62)
        .overlay(alignment: .bottom) { Color.hairline.frame(height: 1) }
    }

    private func detail(_ step: Laundry.Step, done: Bool) -> String {
        if done { return String(localized: "Done") }
        if let by = step.by { return String(localized: "\(by) does this") }
        return step.welcome ? String(localized: "Help is welcome") : String(localized: "\(laundry.owner) likes to do this")
    }

    @ViewBuilder private func choice(_ step: Laundry.Step) -> some View {
        if mine {
            if step.by == nil {
                LittleButton(step.welcome ? "I’ll do it myself" : "Help welcome") {
                    store.board.laundry?.steps[id: step.id]?.welcome = !step.welcome
                }.accessibilityIdentifier("laundry.welcome.\(step.id.rawValue)")
            }
        } else if step.by == store.me {
            LittleButton("Undo") { store.board.laundry?.giveBack(step.id, by: store.me) }
                .accessibilityIdentifier("laundry.step.\(step.id.rawValue)")
        } else if laundry.stage != .none, laundry.isOpen(step.id, to: store.me) {
            LittleButton("I’ll take it") { store.board.laundry?.take(step.id, by: store.me) }
                .accessibilityIdentifier("laundry.step.\(step.id.rawValue)")
        }
    }

    private var days: some View {
        VStack(alignment: .leading, spacing: 12) {
            NestHeading("Laundry days") { EmptyView() }
            HStack(spacing: 6) { ForEach(0..<7, id: \.self) { day($0) } }
            if !mine {
                Text("\(laundry.owner) chooses the days.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
        }
    }

    private func day(_ day: Int) -> some View {
        let on = laundry.days.contains(day)
        return Button {
            let now = Set(store.board.laundry?.days ?? [])
            store.board.laundry?.days = (on ? now.subtracting([day]) : now.union([day])).sorted()
        } label: {
            Text(Self.name(day, .abbreviated)).font(.nest(15)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(on ? Color.paper : Color.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Color.ink : Color.field, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain).disabled(!mine)
        .accessibilityLabel(Self.name(day, .wide)).accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("laundry.day")
    }

    /// 5 January 2026 is a Monday.
    private static func name(_ day: Int, _ width: Date.FormatStyle.Symbol.Weekday) -> String {
        guard let monday = Day.date("2026-01-05"), let date = Day.calendar.date(byAdding: .day, value: day, to: monday) else { return "" }
        return date.formatted(.dateTime.weekday(width)).sentenceCased
    }

    /// On this phone only.
    private var reminders: some View {
        VStack(alignment: .leading, spacing: 8) {
            NestHeading("Remind me") { EmptyView() }
            VStack(spacing: 4) {
                Toggle("In the morning of a laundry day", isOn: $tellDay).frame(minHeight: 44).accessibilityIdentifier("laundry.tell.day")
                Toggle("When the machine is done", isOn: $tellReady).frame(minHeight: 44).accessibilityIdentifier("laundry.tell.ready")
                Toggle("When it’s dry and can be folded", isOn: $tellFold).frame(minHeight: 44).accessibilityIdentifier("laundry.tell.fold")
            }.font(.nest(16, .regular)).tint(Color.violet).panel()
            Text("Only you get these. If \(laundry.owner) has already done it, nothing comes.")
                .font(.nest(13, .regular)).foregroundStyle(Color.muted)
        }
    }
}

/// Where the load is, and what moves it on.
private struct LaundryStatus: View {
    @Environment(NestStore.self) private var store
    let laundry: Laundry
    let now: Date

    private var mine: Bool { store.me == laundry.owner }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "tshirt").font(.system(size: 20)).foregroundStyle(Color.violet).frame(width: 22)
                Text(laundry.text(at: now)).font(.nest(17)).foregroundStyle(Color.ink)
            }
            if mine { times }
            buttons
        }.panel()
    }

    /// The other one’s reminders go by these.
    @ViewBuilder private var times: some View {
        if laundry.stage == .washing, !laundry.isWashed(at: now) {
            Stepper("The wash takes \(laundry.minutes) min", value: minutes, in: 15...300, step: 15)
                .font(.nest(15, .regular)).accessibilityIdentifier("laundry.minutes")
        } else if laundry.stage == .drying, !laundry.isDry(at: now) {
            Stepper("Dries in \(laundry.dries) h", value: dries, in: 2...72, step: 2)
                .font(.nest(15, .regular)).accessibilityIdentifier("laundry.dries")
        }
    }

    private var minutes: Binding<Int> {
        Binding(get: { laundry.minutes }, set: { store.board.laundry?.setMinutes($0) })
    }
    private var dries: Binding<Int> {
        Binding(get: { laundry.dries }, set: { store.board.laundry?.dries = $0 })
    }

    @ViewBuilder private var buttons: some View {
        switch laundry.stage {
        case .none:
            if laundry.canDo(.wash, store.me) {
                LittleButton("Machine on", dark: true) { store.board.laundry?.start(by: store.me) }
                    .accessibilityIdentifier("laundry.start")
            }
        case .washing:
            HStack(spacing: 8) {
                if laundry.canDo(.hang, store.me) { LaundryHung(dark: laundry.isWashed(at: now)) }
                // Out of the tumble dryer, or started by mistake.
                if mine { LaundryAway(dark: false) }
            }
        case .drying:
            if laundry.canDo(.fold, store.me) || laundry.canDo(.away, store.me) { LaundryAway(dark: laundry.isDry(at: now)) }
        }
    }
}

private struct LaundryHung: View {
    @Environment(NestStore.self) private var store
    let dark: Bool
    var body: some View {
        LittleButton("Hung up", dark: dark) { store.board.laundry?.hangUp(by: store.me) }.accessibilityIdentifier("laundry.hung")
    }
}

private struct LaundryAway: View {
    @Environment(NestStore.self) private var store
    let dark: Bool
    var body: some View {
        LittleButton("All put away", dark: dark) { store.board.laundry?.putAway() }.accessibilityIdentifier("laundry.end")
    }
}

/// On Home on a laundry day.
struct LaundryHome: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        // Nothing while there is nothing the other one could do.
        if let laundry = store.board.laundry, let part = laundry.turn() {
            if store.me != laundry.owner {
                if laundry.isOpen(part, to: store.me) { helper(laundry, part) }
            } else if let name = laundry.taker(of: part), name != store.me {
                helped(laundry, part, by: name)
            }
        }
    }

    private func helper(_ laundry: Laundry, _ part: Laundry.Step.Part) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { store.path.append(.laundry) } label: {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "tshirt").font(.system(size: 20)).foregroundStyle(Color.violet).frame(width: 22).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(part == .hang ? "\(laundry.owner)’s laundry day" : "Laundry").font(.nest(17)).foregroundStyle(Color.ink)
                        Text(laundry.text()).font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                }.multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("laundry.home")
            if laundry.taker(of: part) == store.me { taken(laundry, part) } else { offer(part) }
        }.panel()
    }

    private func offer(_ part: Laundry.Step.Part) -> some View {
        LittleButton(part == .hang ? "I’ll hang it" : "I’ll fold it", dark: true) { store.board.laundry?.take(part, by: store.me) }
            .accessibilityIdentifier("laundry.take")
    }

    private func taken(_ laundry: Laundry, _ part: Laundry.Step.Part) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { store.board.laundry?.giveBack(part, by: store.me) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.violet)
                    Text(part == .hang ? "You’ll hang it. Change" : "You’ll fold it. Change").font(.nest(15)).foregroundStyle(Color.ink)
                }.frame(minHeight: 36).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("laundry.undo")
            if part == .fold { LaundryAway(dark: true) } else if laundry.isWashed() { LaundryHung(dark: true) }
        }
    }

    private func helped(_ laundry: Laundry, _ part: Laundry.Step.Part, by name: String) -> some View {
        HStack(spacing: 14) {
            NestAvatar(name: name, size: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(part == .hang ? "\(name) will hang the laundry" : "\(name) will fold the laundry").font(.nest(17))
                    .foregroundStyle(Color.ink)
                Text(laundry.text()).font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
        }.panel()
    }
}
