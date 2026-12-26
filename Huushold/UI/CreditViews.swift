import SwiftUI

/// Who did a finished task. Ticking it for the other one is common, so the name can be changed.
struct DoneBy: View {
    @Environment(NestStore.self) private var store
    let task: NestTask

    var body: some View {
        let label = Label("Completed by \(task.doer)", systemImage: "checkmark.circle")
        if task.personal || task.completed == nil {
            label
        } else {
            Menu {
                Picker("Who did it?", selection: Binding(get: { task.doer }, set: { store.board.tasks[id: task.id]?.credit($0) })) {
                    Text(store.me).tag(store.me)
                    Text(store.partner).tag(store.partner)
                }
            } label: {
                HStack(spacing: 7) {
                    label
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .medium)).foregroundStyle(Color.muted)
                        .accessibilityHidden(true)
                }.frame(minHeight: 36).contentShape(Rectangle())
            }
            .tint(Color.ink).accessibilityIdentifier("done.by")
        }
    }
}

/// On a finished task's page: who did it, and thanks.
struct TaskCredit: View {
    @Environment(NestStore.self) private var store
    let task: NestTask

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DoneBy(task: task)
            if task.canThank(store.partner) {
                Button { store.thank(task.id) } label: {
                    Label("Thank \(store.partner)", systemImage: "heart").frame(minHeight: 36).contentShape(Rectangle())
                }.tint(Color.violet).accessibilityIdentifier("done.thank")
            } else if task.thankedBy == store.me {
                Label("Thanks sent to \(store.partner)", systemImage: "heart.fill").foregroundStyle(Color.muted).frame(minHeight: 36)
            } else if let name = task.thankedBy {
                Label("\(name) said thanks", systemImage: "heart.fill").frame(minHeight: 36)
            }
        }
        .font(.nest(15, .regular)).foregroundStyle(Color.ink)
    }
}

/// A heart beside a finished task: to give when the partner did it, or given when they thanked you.
struct ThanksHeart: View {
    @Environment(NestStore.self) private var store
    let task: NestTask

    var body: some View {
        if task.canThank(store.partner) {
            Button("Thank \(store.partner)", systemImage: "heart") { store.thank(task.id) }
                .labelStyle(.iconOnly).font(.system(size: 17)).foregroundStyle(Color.muted)
                .frame(width: 32, height: 44).contentShape(Rectangle()).buttonStyle(.plain)
        } else if let name = task.thankedBy, task.completedBy != nil {
            Image(systemName: "heart.fill").font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 32, height: 44)
                .accessibilityLabel(name == store.me ? "Thanks sent to \(store.partner)" : "\(name) said thanks")
        }
    }
}

/// How often the task comes back, in the task's editor.
struct RepeatPicker: View {
    @Binding var task: NestTask
    @State private var custom: Bool
    private static let common: [TaskRhythm] = [.never, .days(1), .days(7), .days(14), .months(1), .months(12)]

    init(task: Binding<NestTask>) {
        _task = task
        if case .days = task.wrappedValue.repeats { custom = !Self.common.contains(task.wrappedValue.repeats) } else { custom = false }
    }

    /// The usual ones, and what Ask set if it's something else, such as every three months.
    private var choices: [TaskRhythm] {
        if case .months = task.repeats, !Self.common.contains(task.repeats) { return Self.common + [task.repeats] }
        return Self.common
    }

    /// Nil is any other number of days.
    private var choice: Binding<TaskRhythm?> {
        Binding {
            custom ? nil : task.repeats
        } set: { new in
            custom = new == nil
            if let new { task.repeats = new } else if case .days = task.repeats {} else { task.repeats = .days(3) }
        }
    }

    var body: some View {
        Section {
            Picker("Repeat", selection: choice) {
                ForEach(choices, id: \.self) { Text($0.name).tag(Optional($0)) }
                Text("Another interval").tag(TaskRhythm?.none)
            }.accessibilityIdentifier("task.repeat")
            if custom {
                Stepper(
                    task.repeats.name, value: Binding(get: { task.repeatDays }, set: { task.repeats = .days($0) }), in: 1...365)
            }
        } footer: {
            if task.repeats != .never { Text("It comes back when it’s marked as done.") }
        }
    }
}
