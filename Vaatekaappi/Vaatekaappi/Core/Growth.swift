import Foundation

/// A child's measurements on one day, in centimetres.
struct BodyMeasurement: Codable, Hashable, Sendable {
    var date = Date.now
    var height: Double
    var foot: Double?
}

enum MeasuringRhythm: String, Codable, CaseIterable, Identifiable, Sendable {
    case never, twoWeeks, month

    var id: String { rawValue }

    var name: String {
        switch self {
        case .never: "Ei muistuteta"
        case .twoWeeks: "Joka toinen viikko"
        case .month: "Kerran kuukaudessa"
        }
    }

    func date(_ count: Int, after start: Date, calendar: Calendar) -> Date? {
        switch self {
        case .never: nil
        case .twoWeeks: calendar.date(byAdding: .day, value: 14 * count, to: start)
        case .month: calendar.date(byAdding: .month, value: count, to: start)
        }
    }
}

extension Size {
    /// Size 104 is for a child up to 104 cm tall.
    static func body(height: Double) -> Int { bodySizes.first { Double($0) >= height } ?? bodySizes.last! }

    /// European sizes are two thirds of a centimetre apart, with about 1.2 cm of room for the toes.
    static func shoe(foot: Double) -> Int {
        min(max(Int(((foot + 1.2) * 1.5).rounded(.up)), shoeSizes.first!), shoeSizes.last!)
    }
}

extension Child {
    var latest: BodyMeasurement? { measurements.max { $0.date < $1.date } }

    /// Centimetres a day: from the measurements when they're at least four weeks apart, otherwise typical for the height.
    var growth: Double {
        guard let latest else { return 0 }
        let day = 86_400.0
        let earlier = measurements.filter { latest.date.timeIntervalSince($0.date) >= 28 * day && latest.date.timeIntervalSince($0.date) <= 400 * day }
        if let before = earlier.max(by: { $0.date < $1.date }) {
            return min(max((latest.height - before.height) / (latest.date.timeIntervalSince(before.date) / day), 0), 0.12)
        }
        return (latest.height < 75 ? 1.5 : latest.height < 90 ? 1 : 0.55) / 30
    }

    /// When the child is likely to be within a centimetre of outgrowing the size in use.
    var outgrows: Date? {
        guard let latest, growth > 0 else { return nil }
        let days = max(0, (Double(size) - 1 - latest.height) / growth)
        return latest.date.addingTimeInterval(days * 86_400)
    }

    func isMeasuringDue(_ now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let due = rhythm.date(1, after: latest?.date ?? added, calendar: calendar) else { return false }
        return due <= now
    }
}

extension Wardrobe {
    /// Clothes that fit now but won't in the next size.
    func gettingSmall(_ child: Child) -> [Garment] {
        garments.filter {
            $0.childID == child.id && $0.state.isAvailable && $0.type.sizing == .body && child.fit($0) == .fits && child.grown.fit($0) == .tooSmall
        }
    }
}

/// A notification for this iPhone to show later.
struct Reminder: Equatable, Sendable {
    let id: String
    let child: UUID
    let date: Date
    let title: String
    let body: String

    static let prefix = "mittaus-"

    /// The child a tapped notification is about.
    static func child(in id: String) -> UUID? {
        id.hasPrefix(prefix) ? UUID(uuidString: String(id.dropFirst(prefix.count).prefix(36))) : nil
    }

    /// Four measuring days ahead for each child, and one notification when the clothes are getting small.
    /// The plan is made again after every change, so an unanswered reminder comes back at the next turn.
    static func plan(_ wardrobe: Wardrobe, now: Date = .now, calendar: Calendar = .current) -> [Reminder] {
        func evening(_ date: Date) -> Date { calendar.date(bySettingHour: 18, minute: 0, second: 0, of: date) ?? date }

        return wardrobe.children.filter { $0.rhythm != .never }.flatMap { child in
            let start = child.latest?.date ?? child.added
            let days = (1...200).lazy.compactMap { child.rhythm.date($0, after: start, calendar: calendar).map(evening) }.filter { $0 > now }
            var plan = days.prefix(4).enumerated().map { index, date in
                Reminder(
                    id: "\(prefix)\(child.id.uuidString)-\(index)", child: child.id, date: date, title: "Mittauspäivä: \(child.name)",
                    body: "Mittaa pituus ja jalka, niin näet, mitkä vaatteet käyvät vielä ja mitä pitää ostaa.")
            }
            let small = wardrobe.gettingSmall(child).reduce(0) { $0 + $1.count }
            if small > 0, let date = child.outgrows.map(evening), date > now {
                plan.append(Reminder(
                    id: "\(prefix)\(child.id.uuidString)-pieni", child: child.id, date: date, title: "Vaatteet käyvät pian pieniksi: \(child.name)",
                    body: "\(small == 1 ? "1 vaate" : "\(small) vaatetta") on kokoa \(child.size) tai pienempi. Mittaa pituus ja katso, mitä tarvitaan koossa \(child.grown.size)."))
            }
            return plan
        }
    }
}
