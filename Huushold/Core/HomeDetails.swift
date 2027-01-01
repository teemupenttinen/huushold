import Foundation

// Insurance, bills and contracts, and facts about the home's people.

// MARK: Prices

enum Euros {
    /// "264", "264,50" and "1 200,00 €" as people and papers write them. Nil when it isn't a price.
    static func read(_ text: String) -> Double? {
        var rest = text.lowercased()
        for word in ["euroa", "euros", "euro", "eur", "€"] { rest = rest.replacingOccurrences(of: word, with: "") }
        rest = String(rest.filter { !$0.isWhitespace })
        for end in [",-", ".-"] where rest.hasSuffix(end) { rest = String(rest.dropLast(2)) }
        guard let first = rest.first, "0123456789".contains(first), rest.allSatisfy({ "0123456789.,".contains($0) }) else { return nil }
        let marks = rest.filter { ".,".contains($0) }
        var fraction = ""
        if let last = rest.lastIndex(where: { ".,".contains($0) }) {
            let after = String(rest[rest.index(after: last)...])
            let mixed = Set(marks).count > 1
            // "1.200" and "1,200" are thousands, as is a mark that comes up again.
            let thousands = mixed ? marks.filter { $0 == rest[last] }.count > 1 : marks.count > 1 || (after.count == 3 && first != "0")
            if !thousands {
                fraction = after
                rest = String(rest[..<last])
            }
        }
        let whole = rest.filter { !".,".contains($0) }
        guard let value = Double(fraction.isEmpty ? whole : "\(whole).\(fraction)"), value < 10_000_000 else { return nil }
        return value
    }

    /// With cents only when there are some.
    static func text(_ value: Double) -> String {
        value.formatted(.currency(code: "EUR").precision(.fractionLength(isWhole(value) ? 0 : 2)))
    }
    /// For a sum, where cents only get in the way.
    static func rounded(_ value: Double) -> String { text(value.rounded()) }
    /// For a field.
    static func plain(_ value: Double?) -> String {
        guard let value else { return "" }
        return value.formatted(.number.grouping(.never).precision(.fractionLength(isWhole(value) ? 0 : 2)))
    }
    private static func isWhole(_ value: Double) -> Bool { (value * 100).rounded().truncatingRemainder(dividingBy: 100) == 0 }
}

// MARK: Insurance, bills and contracts

extension Affair.Group {
    var name: String {
        switch self {
        case .insurance: String(localized: "Insurance policies")
        case .bill: String(localized: "Bills")
        case .contract: String(localized: "Contracts and subscriptions")
        }
    }
    var icon: String {
        switch self {
        case .insurance: "umbrella"
        case .bill: "doc.plaintext"
        case .contract: "repeat"
        }
    }
    var example: String {
        switch self {
        case .insurance: String(localized: "Home insurance")
        case .bill: String(localized: "Electricity")
        case .contract: String(localized: "Phone plan")
        }
    }
}

extension Affair {
    var monthly: Double { yearly ? (price ?? 0) / 12 : price ?? 0 }

    /// The day it ends or renews next. It comes round every year, like its date to remember.
    func next(from now: Date = .now) -> Date? { due.flatMap { KeyDate(title: title, day: $0, years: 1).next(from: now) } }

    /// "Insurance company · €264/year · ends Wed 27 Jan"
    func summary(now: Date = .now) -> String {
        var parts = [company]
        if let price, price > 0 {
            parts.append(yearly ? String(localized: "\(Euros.text(price))/year") : String(localized: "\(Euros.text(price))/month"))
        }
        if let next = next(from: now) {
            let style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            let soon = Day.between(now, next) < 300
            parts.append(String(localized: "ends \(next.formatted(soon ? style : style.year()))"))
        } else if auto {
            parts.append(String(localized: "paid automatically"))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Ends in 18 days"
    static func ends(in days: Int) -> String {
        switch days {
        case ...0: String(localized: "Ends today")
        case 1: String(localized: "Ends tomorrow")
        default: String(localized: "Ends in \(days) days")
        }
    }

    /// Worth a look for this many days before it ends.
    static let soon = 45

    /// Asks for offers two weeks before it ends. It has the ID of the task Home would suggest for the same day, so there's only ever one.
    func offerTask(now: Date = .now) -> NestTask? {
        guard let end = next(from: now) else { return nil }
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        let planned = calendar.date(byAdding: .day, value: -14, to: end) ?? end
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let day = min(max(planned, tomorrow), end)
        return NestTask(
            id: AheadSuggestion.taskID("date|\(id)|\(Day.text(end))"), title: String(localized: "Get offers: \(title)"), owner: owner,
            due: calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day)
    }

    /// What a paper didn't tell, for the one checking it.
    var missing: [String] {
        var names: [String] = []
        if (price ?? 0) <= 0 { names.append(String(localized: "price")) }
        if company.isEmpty { names.append(String(localized: "company")) }
        if due == nil, group != .bill { names.append(String(localized: "end day")) }
        return names
    }
}

extension Board {
    /// What everything costs in a month.
    var monthlyCosts: Double { affairs.reduce(0) { $0 + $1.monthly } }

    /// Those ending soon, the next one first.
    func affairsEndingSoon(now: Date = .now) -> [Affair] {
        affairs.compactMap { affair in affair.next(from: now).map { (affair, $0) } }
            .filter { Day.between(now, $0.1) <= Affair.soon }
            .sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Saves a new one, or only the fields edited since `original`, so the other one's changes stay. Its date to remember moves along.
    mutating func save(_ edited: Affair, from original: Affair? = nil) {
        var result = edited
        if let original {
            // Deleted elsewhere while editing: don't bring it back.
            guard var current = affairs[id: edited.id] else { return }
            func apply<T: Equatable>(_ path: WritableKeyPath<Affair, T>) {
                if edited[keyPath: path] != original[keyPath: path] { current[keyPath: path] = edited[keyPath: path] }
            }
            apply(\.group)
            apply(\.title)
            apply(\.company)
            apply(\.price)
            apply(\.yearly)
            apply(\.due)
            apply(\.owner)
            apply(\.auto)
            apply(\.notes)
            result = current
        }
        affairs[id: result.id] = result

        guard let due = result.due, Day.date(due) != nil else {
            dates[id: result.id] = nil
            return
        }
        let kind: KeyDate.Kind = result.group == .insurance ? .insurance : .other
        guard var date = dates[id: result.id] else {
            dates.append(KeyDate(id: result.id, title: result.title, kind: kind, day: due, years: 1, lead: 30))
            return
        }
        // Only what changed here. Someone may have given the date itself another lead time or notes.
        if original?.title != edited.title { date.title = result.title }
        if original?.group != edited.group { date.kind = kind }
        if original?.due != edited.due {
            date.day = due
            date.skipped = nil
        }
        dates[id: result.id] = date
    }

    mutating func removeAffair(_ id: UUID) {
        affairs[id: id] = nil
        dates[id: id] = nil
    }

    /// Whether the AI may read prices, companies and people's facts.
    var sharesDetails: Bool {
        get { setup?.detailsToAI ?? false }
        set {
            guard newValue != sharesDetails else { return }
            if setup == nil { setup = HomeSetup() }
            setup?.detailsToAI = newValue
        }
    }
}

// MARK: People

extension Person {
    /// What's usually asked about a child, or about an adult.
    static func new(_ name: String, child: Bool) -> Person {
        let facts = child
            ? [String(localized: "Born"), String(localized: "School or daycare"), String(localized: "Allergies"), String(localized: "Size")]
            : [String(localized: "Passport expires")]
        return Person(name: name, facts: facts.map { Fact(name: $0) })
    }
}

extension Board {
    /// The two who live here, when there's nothing about them yet.
    var membersWithoutFacts: [String] {
        [household.first, household.second].filter { name in
            !name.trimmed.isEmpty && !people.contains { $0.name.trimmed.lowercased() == name.trimmed.lowercased() }
        }
    }
}

// MARK: Reading a paper

/// Identity codes and account numbers, which Huushold never keeps or sends on.
enum PrivateNumbers {
    /// A Finnish personal identity code, also when its parts were read apart.
    private static let identity =
        #"(?<![0-9])(?:0[1-9]|[12][0-9]|3[01])(?:0[1-9]|1[0-2])[0-9]{2}[ \t\u00A0]?[-–+A-FU-Ya-fu-y][ \t\u00A0]?[0-9]{3}[0-9A-Za-z](?![0-9A-Za-z])"#
    /// A Finnish IBAN however it's spaced, or any other in groups of four.
    private static let account =
        #"(?<![0-9A-Za-z])(?:[Ff][IiLl1][ \t\u00A0]?[0-9]{2}(?:[ \t\u00A0]?[0-9]){14}|[A-Z]{2}[0-9]{2}(?:[ \t\u00A0]?[A-Z0-9]{4}){2,7}(?:[ \t\u00A0]?[A-Z0-9]{1,3})?)(?![0-9A-Za-z])"#

    static func found(in text: String) -> Bool {
        [identity, account].contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    static func drop(from text: String) -> String {
        guard found(in: text) else { return text }
        return [identity, account].reduce(text) { $0.replacingOccurrences(of: $1, with: " ", options: .regularExpression) }
            .replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
    }
}

/// What the text of a bill, a policy or a contract evidently tells, found on this iPhone. The rest is left for people to fill in.
enum AffairFinder {
    private static let kinds: [(Affair.Group, String)] = [
        (.insurance, "vakuutu|insurance|försäkring"),
        (.contract, #"sopimus(?!num|nro|ehdo)|contract|agreement|subscription|liittymä|tilaus"#),
        (.bill, "lasku(?!tus)|invoice|bill(?!ing)|faktura"),
    ]
    private static let number = #"(?:[0-9]{1,3}(?:[ .\u00A0][0-9]{3})+(?:,[0-9]{1,2})?|[0-9]+(?:[.,][0-9]{1,2})?)"#
    /// Not the price of a unit, such as a kilowatt-hour.
    private static let amount =
        #"(?:(?:€|eur)[ \u00A0]?("# + number + #")|(?<![0-9.,])("# + number + #")[ \u00A0]?(?:€|euroa|eur(?![a-z])))(?![0-9]|[ ]?/[ ]?(?:[km]?wh|m3|m³|gb|min|kpl))"#
    private static let day = #"(?<![0-9.])(?:([0-9]{1,2})\.[ ]?([0-9]{1,2})\.[ ]?([0-9]{4})|([0-9]{4})-([0-9]{2})-([0-9]{2}))(?![0-9])"#

    /// Nil when there's nothing to go by.
    static func affair(in raw: String, owner: String, now: Date = .now) -> Affair? {
        let lines = PrivateNumbers.drop(from: raw).components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        let group = lines.lazy.compactMap { line in kinds.first { has($0.1, line) }?.0 }.first
        let price = total(in: lines)
        let end = lastDay(in: lines, now: now)
        guard group != nil || price != nil || end != nil else { return nil }

        var affair = Affair(group: group ?? .contract, title: "", owner: owner)
        affair.company = lines.first { $0.count <= 60 && has(#"(?<![a-zåäö])(?:oy|oyj|ab|ky|ltd|inc|gmbh|osuuskunta)(?![a-zåäö])|yhtiö(?![a-zåäö])"#, $0) } ?? ""
        let pattern = kinds.first { $0.0 == affair.group }?.1 ?? ""
        let short = lines.filter { $0.count <= 60 && $0 != affair.company }
        affair.title = title(short.first { has(pattern, $0) } ?? short.first { $0.filter(\.isLetter).count > 3 } ?? "")
        affair.price = price
        affair.yearly = price != nil && lines.contains { has(#"vuosimaksu|vuosihinta|vuodessa|/[ ]?(?:vuosi|year|v(?![a-zåäö]))|(?:per|a) year|annual|yearly"#, $0) }
        affair.due = end
        affair.auto = lines.contains { has("suoramaksu|suoraveloitus|direct debit|paid automatically", $0) }
        affair.notes = lines.filter { $0.count <= 160 && has("irtisanomisaika|määräaikainen|notice|fixed[- ]term|fixed price", $0) }.prefix(2).joined(separator: "\n")
        return affair
    }

    private static func has(_ pattern: String, _ line: String) -> Bool {
        line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func groups(_ pattern: String, in line: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let source = line as NSString
        return regex.matches(in: line, range: NSRange(location: 0, length: source.length)).map { match in
            (1..<match.numberOfRanges).compactMap { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : source.substring(with: range)
            }
        }
    }

    private static func amounts(in line: String) -> [Double] { groups(amount, in: line).compactMap { $0.first.flatMap(Euros.read) }.filter { $0 > 0 } }

    /// The total, or the only sum on the paper. With several to choose from, a person knows better.
    private static func total(in lines: [String]) -> Double? {
        for (index, line) in lines.enumerated() where has("yhteensä|maksettava|kuukausimaksu|vuosimaksu|kuukausihinta|vuosihinta|total|amount due|monthly|annual", line) {
            if let found = amounts(in: line).last { return found }
            // The sum is often read as a line of its own.
            if index + 1 < lines.count, let found = amounts(in: lines[index + 1]).first { return found }
        }
        let all = Set(lines.flatMap(amounts))
        return all.count == 1 ? all.first : nil
    }

    /// The day it ends, from a period such as 1.3.2026 – 28.2.2027 or from words such as "voimassa". The day to pay a bill isn't one.
    private static func lastDay(in lines: [String], now: Date) -> String? {
        let today = Day.text(now)
        var found: [String] = []
        for line in lines where !has("eräpäivä|maksupäivä|due date|pay by", line) {
            let days = groups(day, in: line).compactMap(date)
            let period = days.count > 1 && days[0] < days[days.count - 1]
            if period || has("päätty|voimassa|saakka|asti|uusiutu|ends|until|valid|renew|expire", line), let last = days.last { found.append(last) }
        }
        return found.filter { $0 >= today }.max()
    }

    private static func date(_ parts: [String]) -> String? {
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        let (year, month, day) = parts[0].count == 4 ? (numbers[0], numbers[1], numbers[2]) : (numbers[2], numbers[1], numbers[0])
        let text = String(format: "%04d-%02d-%02d", year, month, day)
        return Day.date(text) == nil ? nil : text
    }

    private static func title(_ line: String) -> String {
        var text = line
        for pattern in [amount, day] { text = text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive]) }
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,:;–-/|"))
        // Papers like to shout.
        return (text == text.uppercased() ? text.lowercased() : text).sentenceCased
    }
}
