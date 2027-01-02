import CryptoKit
import Foundation

/// How often a task comes back.
enum TaskRhythm: Hashable {
    case never, days(Int), months(Int)

    /// "Every week"
    var name: String {
        switch self {
        case .never: String(localized: "Never")
        case .days(1): String(localized: "Every day")
        case .days(7): String(localized: "Every week")
        case .days(let days) where days.isMultiple(of: 7): String(localized: "Every \(days / 7) weeks")
        case .days(let days): String(localized: "Every \(days) days")
        case .months(1): String(localized: "Every month")
        case .months(12): String(localized: "Every year")
        case .months(let months): String(localized: "Every \(months) months")
        }
    }
}

extension NestTask {
    var repeats: TaskRhythm {
        get {
            if let repeatMonths, repeatMonths > 0 { return .months(repeatMonths) }
            return repeatDays > 0 ? .days(repeatDays) : .never
        }
        set {
            (repeatDays, repeatMonths) = (0, nil)
            switch newValue {
            case .never: break
            case .days(let days): repeatDays = days
            case .months(let months): repeatMonths = months
            }
        }
    }

    /// The next round of a repeating task finished at `date`: the same task with nothing ticked, due on the first
    /// day of its rhythm after that. Comments stay with the finished one. Nil when it doesn't repeat.
    func next(after date: Date) -> NestTask? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        let due = self.due ?? today
        var next = self
        // Finished late, it isn't late again at once.
        switch repeats {
        case .never: return nil
        case .days(let days):
            let late = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: today).day ?? 0
            let rounds = max(1, late / days + 1)
            guard let moved = calendar.date(byAdding: .day, value: rounds * days, to: due) else { return nil }
            next.due = moved
            next.monthDay = nil
        case .months(let months):
            let late = calendar.dateComponents([.month], from: calendar.startOfDay(for: due), to: today).month ?? 0
            var rounds = max(1, late / months)
            guard var moved = later(due, months: rounds * months) else { return nil }
            while calendar.startOfDay(for: moved.date) <= today {
                rounds += 1
                guard let further = later(due, months: rounds * months) else { return nil }
                moved = further
            }
            (next.due, next.monthDay) = (moved.date, moved.day)
        }
        next.id = nextID
        next.previous = id
        next.created = date
        next.completed = nil
        next.completedBy = nil
        next.autoDone = nil
        next.thankedBy = nil
        next.comments = nil
        // Help and waiting were about this round.
        next.waiting = nil
        next.doing = nil
        next.why = nil
        if let helping { (next.owner, next.helping) = (helping, nil) }
        for index in next.steps.indices { next.steps[index].tick(false, by: "") }
        return next
    }

    /// The same day some months on, or that month's last day when it's shorter. `day` is then the one to go back to.
    private func later(_ due: Date, months: Int) -> (date: Date, day: Int?)? {
        let calendar = Calendar.current
        func length(_ date: Date) -> Int { calendar.range(of: .day, in: .month, for: date)?.count ?? 28 }
        var wanted = calendar.component(.day, from: due)
        // Moved to another day since, the date itself counts.
        if let monthDay, wanted == length(due) { wanted = max(wanted, monthDay) }
        guard let moved = calendar.date(byAdding: .month, value: months, to: due) else { return nil }
        let day = min(wanted, length(moved))
        guard let date = calendar.date(byAdding: .day, value: day - calendar.component(.day, from: moved), to: moved) else { return nil }
        return (date, day < wanted ? wanted : nil)
    }

    /// The same on both phones, so a task both of them finish before syncing still comes back once.
    var nextID: UUID {
        let hash = Array(SHA256.hash(data: Data("next-\(id.uuidString)".utf8)))
        return hash.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// "Every week", for the task's page.
    var rhythm: String? { repeats == .never ? nil : repeats.name }
}
