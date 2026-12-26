import SwiftUI

/// What the page was opened with: the things to offer, the first one first.
struct OneThingStart: Identifiable {
    let id = UUID()
    var things: [OneThing]
}

/// One thing on an otherwise empty page: its next small step, five minutes to begin with, and a good place to stop.
/// The time makes no sound and sends no alert.
struct OneThingView: View {
    private enum Ending: Equatable {
        case finished(title: String)
        case partner(title: String)
        case paused
    }

    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var things: [OneThing]
    @State private var index = 0
    @State private var began: Date?
    @State private var ends = Date.now
    @State private var ending: Ending?
    /// The routine as it was, for Undo.
    @State private var routineBefore: Routine?
    /// The help for being stuck, or the field for what's left, is open.
    @State private var stuck = false
    /// Where to pick it up next time.
    @State private var draft = ""
    @State private var ticks = 0
    @FocusState private var typing: Bool

    private static let length: TimeInterval = 5 * 60

    init(_ start: OneThingStart) { _things = State(initialValue: start.things) }

    private var thing: OneThing? { things.indices.contains(index) ? things[index] : nil }
    private var task: NestTask? {
        guard case .task(let id)? = thing else { return nil }
        return store.board.tasks[id: id]
    }
    private var routine: Routine? {
        guard case .routine(let id)? = thing else { return nil }
        return store.board.routines[id: id]
    }
    private var part: NestTask.Part? { task.flatMap { $0.completed == nil ? $0.part(for: store.me) : nil } }
    private var step: WorkStep? { if case .step(let step)? = part { step } else { nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                SheetTop(title: "Just one thing")
                if let ending {
                    end(ending)
                } else if let task, let part, part != .partner {
                    page(task, part)
                } else if let routine, routine.due {
                    page(routine)
                } else {
                    Text(things.isEmpty ? "Nothing is waiting for you." : "This one is taken care of.")
                        .font(.nest(17, .regular)).foregroundStyle(Color.muted)
                }
            }
            .page().padding(.top, 18)
            .animation(reduceMotion ? nil : .snappy, value: step?.id)
            .animation(reduceMotion ? nil : .snappy, value: ending)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.snow).foregroundStyle(Color.ink)
        .safeAreaInset(edge: .bottom) { if !typing { buttons.padding(.horizontal, 24).padding(.vertical, 8).background(Color.snow) } }
        .sensoryFeedback(.success, trigger: ticks)
        .onChange(of: step?.id) { stuck = false }
        .onDisappear {
            // However the page is closed, the place to pick up from is kept.
            if ending == .paused, let task { store.board.tasks[id: task.id]?.begin(with: draft, for: store.me) }
        }
    }

    // MARK: The thing itself

    @ViewBuilder private func page(_ task: NestTask, _ part: NestTask.Part) -> some View {
        let done = task.steps.filter(\.done).count
        VStack(alignment: .leading, spacing: 10) {
            switch part {
            case .step(let step):
                Text(task.title).font(.nest(15, .regular)).foregroundStyle(Color.muted)
                title(step.title)
                if done > 0 {
                    Text("\(done) of \(task.steps.count) steps done").font(.nest(14, .regular)).foregroundStyle(Color.muted)
                }
            case .check:
                Text("Every step is done").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                title(String(localized: "Is “\(task.title)” finished?"))
            default:
                title(task.title)
            }
            if part != .check, !task.notes.isEmpty {
                Text(task.notes).font(.nest(15, .regular)).foregroundStyle(Color.muted).lineLimit(6).padding(.top, 4)
            }
        }
        if part != .check { time }
        if stuck, part == .check {
            FirstThingField(task: task, prompt: "What’s left?", example: "The next small thing", typing: $typing) { stuck = false }
        } else if stuck {
            StuckPanel(task: task, step: step, typing: $typing) { stuck = false }
        } else if part != .check {
            LittleButton("I’m stuck") { stuck = true }.accessibilityIdentifier("one.stuck")
        }
    }

    @ViewBuilder private func page(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            title(routine.title)
            Text("\(routine.room) · \(routine.minutes) min").font(.nest(15, .regular)).foregroundStyle(Color.muted)
        }
        time
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.display(30)).tracking(-0.5).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("one.title")
    }

    /// A line that fills slowly. When it's full it says so, and waits.
    @ViewBuilder private var time: some View {
        if began != nil {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let over = context.date >= ends
                VStack(alignment: .leading, spacing: 10) {
                    ProgressView(value: min(1, max(0, 1 - ends.timeIntervalSince(context.date) / Self.length))).tint(Color.violet)
                        .accessibilityHidden(true)
                    Text(over ? String(localized: "That was five minutes. Go on if you like, or stop here. Both are fine.") : OneThing.left(until: ends, now: context.date))
                        .font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    if over { LittleButton("5 more minutes") { ends = .now.addingTimeInterval(Self.length) } }
                }
            }
        }
    }

    // MARK: Buttons

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 4) {
            if let ending {
                PrimaryButton("That’s enough for now") { dismiss() }
                if case .finished = ending, !more.isEmpty { quiet("One more thing") { startOver() } }
            } else if part == .check, let task {
                PrimaryButton("Yes, it’s finished", icon: "checkmark") { finish(task) }
                quiet("Something’s left") {
                    stuck = true
                    typing = true
                }
            } else if (part != nil && part != .partner) || routine?.due == true {
                if began == nil {
                    PrimaryButton("Start with 5 minutes") {
                        began = .now
                        ends = .now.addingTimeInterval(Self.length)
                    }
                    if things.count > 1 { quiet("Something else") { skip() } }
                } else {
                    PrimaryButton(step == nil ? "It’s done" : "Done with this step", icon: "checkmark") { tick() }
                    quiet("Stop here") {
                        stuck = false
                        ending = .paused
                    }
                }
            } else {
                PrimaryButton("Close") { dismiss() }
            }
        }
    }

    private func quiet(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.nest(15, .medium)).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func skip() {
        stuck = false
        index = (index + 1) % things.count
    }

    private func tick() {
        if let task, let step {
            store.board.tasks[id: task.id]?.steps[id: step.id]?.tick(true, by: store.me)
            ticks += 1
            if store.board.tasks[id: task.id]?.part(for: store.me) == .partner { ending = .partner(title: task.title) }
        } else if let task {
            finish(task)
        } else if let routine {
            routineBefore = routine
            store.finishRoutine(routine)
            ticks += 1
            ending = .finished(title: routine.title)
        }
    }

    private func finish(_ task: NestTask) {
        store.complete(task, quietly: true)
        ticks += 1
        ending = .finished(title: task.title)
    }

    // MARK: The end

    private var more: [OneThing] { OneThing.order(store.board, for: store.me).filter { $0 != thing } }

    private func startOver() {
        things = more
        (index, began, ending, routineBefore, stuck, draft) = (0, nil, nil, nil, false, "")
    }

    @ViewBuilder private func end(_ ending: Ending) -> some View {
        switch ending {
        case .finished(let title):
            mark
            words("Done", "\(title)")
            Button("Undo") { undo() }.font(.nest(14, .medium)).foregroundStyle(Color.muted).frame(minHeight: 44)
        case .partner(let title):
            mark
            words("Your part is done", "\(store.partner) has the rest of “\(title)”.")
        case .paused:
            words("That counts", "You began, and that’s often the hardest part. It’s all kept as it is.")
            if task != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Where to pick it up next time, if you like").font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    TextField("Next time, start with…", text: $draft).font(.nest(16, .regular)).focused($typing).submitLabel(.done)
                        .padding(.horizontal, 16).frame(minHeight: 48)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .accessibilityIdentifier("one.next")
                }
            }
        }
    }

    private var mark: some View {
        Image(systemName: "checkmark").font(.system(size: 26, weight: .semibold)).foregroundStyle(Color.paper)
            .frame(width: 64, height: 64).background(Color.check, in: Circle()).accessibilityHidden(true)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity))
    }

    private func words(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.display(30)).tracking(-0.5).accessibilityAddTraits(.isHeader)
            Text(detail).font(.nest(16, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func undo() {
        if let routineBefore {
            store.board.routines[id: routineBefore.id] = routineBefore
        } else if let task {
            store.reopen(task.id)
        }
        (ending, routineBefore) = (nil, nil)
    }
}

/// The way in, a small pill that never asks for attention by itself.
struct OneThingButton: View {
    let title: LocalizedStringKey
    let things: [OneThing]
    @State private var start: OneThingStart?
    var body: some View {
        // The page hangs on the stack, not the button: finishing the last thing takes the button away.
        VStack(alignment: .leading, spacing: 0) {
            if !things.isEmpty {
                Button {
                    start = OneThingStart(things: things)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(Color.violet)
                        Text(title).font(.nest(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 38).background(Color.field, in: Capsule())
                    .padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("one.start")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $start) { OneThingView($0) }
    }
}
