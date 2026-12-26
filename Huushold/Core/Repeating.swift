import CryptoKit
import Foundation

extension NestTask {
    /// The next round of a repeating task finished at `date`: the same task with nothing ticked, due on the first
    /// day of its rhythm after that. Comments stay with the finished one. Nil when it doesn't repeat.
    func next(after date: Date) -> NestTask? {
        guard repeatDays > 0 else { return nil }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        var due = self.due ?? today
        // Finished late, it isn't late again at once.
        let late = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: today).day ?? 0
        let rounds = max(1, late / repeatDays + 1)
        guard let moved = calendar.date(byAdding: .day, value: rounds * repeatDays, to: due) else { return nil }
        due = moved
        var next = self
        next.id = nextID
        next.previous = id
        next.due = due
        next.created = date
        next.completed = nil
        next.autoDone = nil
        next.thankedBy = nil
        next.comments = nil
        for index in next.steps.indices { next.steps[index].done = false }
        return next
    }

    /// The same on both phones, so a task both of them finish before syncing still comes back once.
    var nextID: UUID {
        let hash = Array(SHA256.hash(data: Data("next-\(id.uuidString)".utf8)))
        return hash.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// "Every week", for the task's page.
    var rhythm: String? {
        switch repeatDays {
        case ...0: nil
        case 1: "Every day"
        case 7: "Every week"
        default: "Every \(repeatDays) days"
        }
    }
}
