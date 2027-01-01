import Foundation

// The rounds of the laundry: nothing in the machine, washing, drying, and put away again.

extension Laundry {
    /// The machine has stopped.
    func isWashed(at now: Date = .now) -> Bool { stage == .washing && (ready ?? .distantPast) <= now }
    /// When it’s dry, about.
    var dry: Date? { stage == .drying ? hung?.addingTimeInterval(Double(dries) * 3600) : nil }
    func isDry(at now: Date = .now) -> Bool { stage == .drying && (dry ?? .distantPast) <= now }

    /// What a hand is useful for next: hanging from when the machine goes on, and folding once it’s dry.
    func turn(at now: Date = .now) -> Step.Part? {
        switch stage {
        case .none: nil
        case .washing: .hang
        case .drying: isDry(at: now) ? .fold : nil
        }
    }

    func isDone(_ part: Step.Part, at now: Date = .now) -> Bool {
        switch part {
        case .wash: stage == .drying || isWashed(at: now)
        case .hang: stage == .drying
        case .fold, .away: false
        }
    }

    /// Who has taken a part this time.
    func taker(of part: Step.Part) -> String? { steps[id: part]?.by }

    /// Whether the one who helps can take this part, or has taken it.
    func isOpen(_ part: Step.Part, to name: String) -> Bool {
        guard name != owner, let step = steps[id: part] else { return false }
        return step.by == name || (step.by == nil && step.welcome)
    }

    /// Whether this person’s buttons move the round on from this part.
    func canDo(_ part: Step.Part, _ name: String) -> Bool { name == owner || isOpen(part, to: name) }

    mutating func take(_ part: Step.Part, by name: String) {
        if isOpen(part, to: name) { steps[id: part]?.by = name }
    }

    mutating func giveBack(_ part: Step.Part, by name: String) {
        if steps[id: part]?.by == name { steps[id: part]?.by = nil }
    }

    mutating func start(by name: String, at now: Date = .now) {
        stage = .washing
        ready = now.addingTimeInterval(Double(minutes) * 60)
        hung = nil
        steps[id: .wash]?.by = name
    }

    /// A longer or shorter wash moves this one’s end, and is remembered for the next.
    mutating func setMinutes(_ new: Int) {
        ready = ready?.addingTimeInterval(Double(new - minutes) * 60)
        minutes = new
    }

    mutating func hangUp(by name: String, at now: Date = .now) {
        stage = .drying
        hung = now
        steps[id: .hang]?.by = name
    }

    /// Everything is in the cupboards, and the next round starts from nothing.
    mutating func putAway() {
        stage = .none
        ready = nil
        hung = nil
        for index in steps.indices { steps[index].by = nil }
    }

    mutating func handOver(to name: String) {
        owner = name
        for index in steps.indices { steps[index].by = nil }
    }

    /// How it stands, for the page and Home.
    @MainActor func text(at now: Date = .now) -> String {
        switch stage {
        case .none: return String(localized: "Nothing in the machine.")
        case .washing:
            guard let ready, ready > now else { return String(localized: "The machine is done.") }
            return String(localized: "The machine is done around \(Self.clock(ready)).")
        case .drying:
            guard let dry, dry > now else { return String(localized: "The laundry is dry.") }
            return String(localized: "Drying · \(TaskRow.day(dry)) \(Self.clock(dry))")
        }
    }

    private static func clock(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }
}

extension Laundry.Step.Part {
    var title: String {
        switch self {
        case .wash: String(localized: "Sort and wash")
        case .hang: String(localized: "Hang up to dry")
        case .fold: String(localized: "Fold")
        case .away: String(localized: "Put away")
        }
    }
}
