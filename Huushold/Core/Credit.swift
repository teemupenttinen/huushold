import Foundation

/// Who did a task, and thanks for it. Whoever ticks it gets the credit, unless they say it was the other one.
extension NestTask {
    /// Whose picture a finished task shows. Older ones only know their owner.
    var doer: String { completed == nil ? owner : completedBy ?? owner }

    mutating func finish(by name: String, at date: Date) {
        completed = date
        completedBy = name
        autoDone = steps.filter { !$0.done }.map(\.id)
        for index in steps.indices where !steps[index].done { steps[index].tick(true, by: name) }
    }

    /// It was really this person who did it, with the steps that finishing the task ticked.
    mutating func credit(_ name: String) {
        guard completed != nil, completedBy != name else { return }
        completedBy = name
        // Thanks for something they didn't do would be odd.
        thankedBy = nil
        let ticked = Set(autoDone ?? [])
        for index in steps.indices where ticked.contains(steps[index].id) { steps[index].doneBy = name }
    }

    /// Whether this person did the task or a step of it.
    func helped(_ name: String) -> Bool {
        guard completed != nil, let completedBy else { return false }
        return completedBy == name || steps.contains { $0.done && ($0.doneBy ?? $0.owner) == name }
    }

    /// Thanks go to the one who did it, and never to yourself.
    func canThank(_ partner: String) -> Bool { !personal && thankedBy == nil && helped(partner) }
}
