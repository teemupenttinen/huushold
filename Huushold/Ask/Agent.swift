import Foundation

/// What one AI reply changed: readable lines for the chat, and each touched
/// record before and after so the whole reply can be undone.
struct AgentLog: Codable, Hashable {
    struct Change: Codable, Hashable {
        /// `area` is only in replies from earlier versions. Without it their chats couldn't be read.
        enum Kind: String, Codable {
            case task, list, memory, routine, area, date, duty, letter, affair, person, laundry
            case weekNote = "week"
        }
        var kind: Kind
        var id: UUID
        var index: Int
        var before: Data?
        var after: Data?
    }
    /// What each line is about, so the chat can open it. Same order as `lines`.
    struct Link: Codable, Hashable {
        var kind: Change.Kind
        var id: UUID
    }
    var lines: [String]
    var changes: [Change]
    var undone: Bool? = nil
    var links: [Link?]? = nil
    /// Calendar events this reply added, for Undo. They live in the calendar of the phone that asked.
    var events: [String]? = nil

    func link(at index: Int) -> Link? {
        guard let links, links.indices.contains(index) else { return nil }
        return links[index]
    }

    /// A home has one laundry, which has no id of its own.
    static let laundryID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

    /// Put one record back unless someone changed it again since.
    static func revert(_ change: Change, in board: inout Board) -> Bool {
        switch change.kind {
        case .task: revert(change, in: &board.tasks)
        case .list: revert(change, in: &board.lists)
        case .memory: revert(change, in: &board.memories)
        case .routine: revert(change, in: &board.routines)
        case .area: true
        case .date: revert(change, in: &board.dates)
        case .duty: revert(change, in: &board.duties)
        case .letter: revert(change, in: &board.letters)
        case .affair: revert(change, in: &board.affairs)
        case .person: revert(change, in: &board.people)
        case .weekNote: revert(change, in: &board.weekNotes)
        case .laundry: revertLaundry(change, in: &board)
        }
    }

    private static func revertLaundry(_ change: Change, in board: inout Board) -> Bool {
        guard encode(board.laundry) == change.after else { return false }
        guard let data = change.before else {
            board.laundry = nil
            return true
        }
        guard let old = try? JSONDecoder().decode(Laundry.self, from: data) else { return false }
        board.laundry = old
        return true
    }

    private static func revert<T: Codable & Identifiable>(_ change: Change, in array: inout [T]) -> Bool
    where T.ID == UUID {
        guard encode(array[id: change.id]) == change.after else { return false }
        if let data = change.before {
            guard let old = try? JSONDecoder().decode(T.self, from: data) else { return false }
            if array[id: change.id] != nil {
                array[id: change.id] = old
            } else {
                array.insert(old, at: min(max(change.index, 0), array.count))
            }
        } else {
            array[id: change.id] = nil
        }
        return true
    }

    static func encode<T: Encodable>(_ value: T?) -> Data? {
        guard let value else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(value)
    }
}

/// One AI turn that works on the board through tools. Records get short
/// references (t1, l2, l2.3, m1, o4) instead of UUIDs. Only what this chat may see
/// is listed or changeable: a household chat never sees private items.
@MainActor
final class AgentRun {
    private let store: NestStore
    private let session: ChatDrafts
    private(set) var lines: [String] = []
    /// Only the open task can receive a suggestion.
    private var proposalTarget: NestTask?
    private(set) var proposal: Suggestion?
    var canProposeTaskChange: Bool { proposalTarget != nil && proposal == nil }
    private var links: [AgentLog.Link?] = []
    /// The first record a tool call touches: what its line in the chat opens.
    private var subject: AgentLog.Link?
    private var tasks: [String: UUID] = [:]
    private var lists: [String: UUID] = [:]
    private var items: [String: (list: UUID, item: UUID)] = [:]
    private var steps: [String: (task: UUID, step: UUID)] = [:]
    private var memories: [String: UUID] = [:]
    private var routines: [String: UUID] = [:]
    private var dates: [String: UUID] = [:]
    private var duties: [String: UUID] = [:]
    private var letters: [String: UUID] = [:]
    private var affairs: [String: UUID] = [:]
    private var touched: [String: AgentLog.Change] = [:]
    private var order: [String] = []
    private var counter = 0
    private var events: [String] = []
    private var shown: [String: DayEvent] = [:]
    private var pages: [String: WebLink] = [:]
    /// Pages turned down in this chat.
    private var unwanted: [WebLink] = []
    private var searches = 0
    /// What is being looked up right now, to show while waiting.
    private(set) var searching: String?
    /// Tori and Vinted can't be read by the search, so in Finland their own search is offered as a card.
    var inFinland = Locale.current.region?.identifier == "FI" || TimeZone.current.identifier == "Europe/Helsinki"
    /// Saves a calendar event. Replaced in tests.
    var addEvent: (EventDraft) throws -> (id: String, calendar: String) = { try CalendarFeed.shared.add($0) }

    init(store: NestStore) {
        self.store = store
        session = store.chatDrafts
    }

    private var board: Board {
        get { store.board }
        set { store.board = newValue }
    }

    private var me: String { store.me }
    private var partner: String { store.partner }

    // MARK: Context

    func context(question: String, attachedList: UUID?, attachedTask: UUID?, topic: UUID? = nil) -> String {
        let discussion = attachedTask.flatMap { board.tasks[id: $0] }.flatMap { task in
            attachedList == nil && topic == nil && !task.personal ? task : nil
        }
        proposalTarget = discussion?.completed == nil ? discussion : nil
        var out: [String] = []
        let now = Date()
        out.append("Now: \(Self.stamp(now)) (\(now.formatted(.dateTime.weekday(.wide)))).")
        out.append("You act for \(me). Partner: \(partner).")
        out.append("Both household members see this chat and any changes you make.")
        if let id = attachedTask, let ref = tasks.first(where: { $0.value == id })?.key ?? ref(task: id) {
            out.append("The user opened this chat from task \(ref).")
        }
        if let id = attachedList, let ref = lists.first(where: { $0.value == id })?.key ?? ref(list: id) {
            out.append("The user opened this chat from note \(ref).")
        }

        out += weekLines(now)
        if !board.duties.isEmpty {
            out.append("\nResponsibilities, each kept in mind by one of the two:")
            for duty in board.duties.prefix(60) { out.append(describe(duty)) }
        }

        out.append("\nOpen tasks:")
        let open = board.tasks.filter { !$0.personal && $0.completed == nil }
        if open.isEmpty { out.append("(none)") }
        for task in open.prefix(150) { out.append(describe(task, includeComments: task.id != discussion?.id)) }
        let weekAgo = now.addingTimeInterval(-14 * 86_400)
        let recent = board.tasks.filter { !$0.personal && ($0.completed ?? .distantPast) > weekAgo }
        if !recent.isEmpty {
            out.append("\nRecently completed:")
            for task in recent.prefix(30) { out.append(describe(task, includeComments: task.id != discussion?.id)) }
        }

        out.append("\nNotes (the tools call them lists):")
        let shown = board.lists.filter { !$0.personal && ($0.archived == nil || $0.id == attachedList) }
        if shown.isEmpty { out.append("(none)") }
        var budget = 1500
        for list in shown {
            let ref = ref(list: list.id)!
            out.append(
                "\(ref) “\(list.title)” \(list.kind.rawValue)\(list.pinned ? " pinned" : "")\(list.archived == nil ? "" : " archived"), \(list.remaining) open of \(list.checks.count)"
            )
            if let named = list.sections, !named.isEmpty {
                out.append("  sections in order: \(named.joined(separator: ", "))")
            }
            for item in list.items {
                guard budget > 0 else { break }
                budget -= 1
                let itemRef = self.ref(item: item.id, in: list.id)
                var line = "  \(itemRef) [\(item.checked ? "x" : " ")] \(item.title)"
                if let table = item.table {
                    line = "  \(itemRef) table" + table.texts.map { "\n    | " + $0.joined(separator: " | ") + " |" }.joined()
                    budget -= table.rows.count
                } else if item.style == .text {
                    line = "  \(itemRef) text: \(item.title.prefix(2000))"
                } else if let link = item.link {
                    line = "  \(itemRef) saved page \(describe(link))"
                }
                if !item.section.isEmpty { line += " · section: \(item.section)" }
                if !item.detail.isEmpty, item.link == nil { line += " · detail: \(item.detail)" }
                out.append(line)
            }
        }

        out.append("\nCleaning routines:")
        if board.routines.isEmpty { out.append("(none)") }
        for routine in board.routines {
            var line =
                "\(ref(routine: routine.id)) “\(routine.title)” room \(routine.room) · \(Self.rhythm(of: routine)) · \(routine.minutes) min · next turn \(routine.owner)"
            if routine.alternating { line += " · alternates" }
            line += routine.lastDone.map { " · last done \(Self.stamp($0))" } ?? " · never done"
            if let helping = routine.helping { line += " · taken this once from \(helping)" }
            if routine.refill == true { line += " · runs out and is refilled" }
            if routine.isHeavy(at: now) { line += " · heavy this week" }
            if routine.guide != nil { line += " · has a guide" }
            if routine.paused { line += " · paused" } else if routine.due { line += " · due now" }
            out.append(line)
        }

        if let laundry = board.laundry { out.append("\nLaundry: " + describe(laundry)) }
        let letters = board.letters.filter { $0.sent == nil || $0.waiting }
        if !letters.isEmpty {
            out.append("\nMessages to people outside the home, written together:")
            for letter in letters.prefix(20) { out.append(describe(letter)) }
        }
        out += detailLines()

        if let calendar = CalendarFeed.shared.notes(members: [me, partner], sample: store.demo, ref: ref(event:)) {
            out.append("\n" + calendar)
        }
        let calendars = CalendarFeed.shared.writableNames
        if !calendars.isEmpty {
            out.append("Calendars create_event can add to, the usual one first: \(calendars.joined(separator: ", ")).")
        }

        // The end day of insurance or a contract is listed with it.
        let kept = board.dates.filter { item in !item.personal && board.affairs[id: item.id] == nil }
        if !kept.isEmpty {
            out.append("\nDates to remember (Huushold brings each up in time):")
            for item in kept.prefix(150) {
                let next = item.next(from: now)
                var line = "\(ref(date: item.id)) “\(item.title)” \(item.kind.rawValue) · \(next.map { "next \(Day.text($0))" } ?? "passed \(item.day)")"
                if let next, let age = item.turns(on: next) { line += " · turns \(age)" }
                line += item.years > 0 ? " · every \(item.years) years" : " · once"
                line += " · brought up \(item.lead) days before"
                if !item.notes.isEmpty { line += " · notes: \(item.notes.prefix(300))" }
                out.append(line)
            }
        }

        let remembered = board.memories.filter { !$0.personal }
        if !remembered.isEmpty {
            out.append("\nHousehold memory:")
            for memory in remembered.prefix(200) {
                let topic = memory.topic.map { "[\($0)] " } ?? ""
                out.append("\(ref(memory: memory.id)) \(topic)\(memory.text)")
            }
        }

        let past = archive(about: question, leaving: attachedList)
        if !past.isEmpty {
            out.append("\nArchived notes, put away but kept as history. Learn from them what was used and what was left undone:")
            out += past
        }

        // The notes and the chat each have their own room, so a big household never pushes out what was just said.
        out = [String(out.joined(separator: "\n").prefix(60_000))]
        let chat = board.messages(in: ChatThread(list: attachedList, task: attachedTask, topic: topic)).suffix(8)
        // Keep the existing limits for each source and put comments between the right exchanges.
        let comments = (discussion?.thread ?? []).suffix(5)
        if !chat.isEmpty || !comments.isEmpty {
            var said: [(line: ChatLine, words: String, cards: [String])] = []
            out.append("\nEarlier in this chat:")
            for line in chat {
                unwanted += line.hidden ?? []
                let gone = Set((line.hidden ?? []).map(\.id))
                var cards: [String] = []
                // Cards keep their refs, so "save the second one" works.
                let words = line.text.components(separatedBy: "\n").filter { text in
                    guard line.assistant, let link = WebLink(line: text.trimmed) else { return true }
                    if !gone.contains(link.id) { cards.append("  " + describe(link)) }
                    return false
                }.joined(separator: "\n")
                said.append((line, words.withoutReplyLinks, cards))
            }
            var history = comments.map { ($0.created, describe($0)) }
            for (entry, room) in zip(said, Self.room(for: said.map(\.words.count))) {
                let text = "\(entry.line.author): \(entry.words.prefix(room))" + (entry.words.count > room ? "… (shortened)" : "")
                history.append((entry.line.created, ([text] + entry.cards).joined(separator: "\n")))
            }
            if !comments.isEmpty { history.sort { $0.0 < $1.0 } }
            out += history.map { $0.1 }
            if !unwanted.isEmpty {
                out.append("Pages turned down, don't suggest again: " + unwanted.map { "\($0.title) (\($0.site))" }.joined(separator: "; "))
            }
        }
        return out.joined(separator: "\n")
    }

    /// How much of each earlier message is sent. The latest four are whole, so "add the rest" works on a long list, and older ones are shortened.
    static func room(for lengths: [Int], total: Int = 60_000) -> [Int] {
        var left = total
        return lengths.enumerated().reversed().map { index, length in
            guard lengths.count - index <= 4 else { return 400 }
            let room = max(400, min(length, left))
            left -= min(length, room)
            return room
        }.reversed()
    }

    /// The archived notes in brief: those the question is about first, then the latest. When the room runs out, only names.
    private func archive(about question: String, leaving attached: UUID?, room: Int = 8_000) -> [String] {
        guard board.useSuggestions else { return [] }
        let words = Set(question.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 3 }.map(String.init))
        func fits(_ list: NestList) -> Bool {
            words.contains { word in list.title.localizedCaseInsensitiveContains(word) || list.items.contains { $0.contains(word) } }
        }
        let notes = board.archivedLists.filter { !$0.personal && $0.useForSuggestions && $0.id != attached }
        let about = notes.filter(fits)
        var room = room
        var lines: [String] = []
        for list in (about + notes.filter { note in !about.contains { $0.id == note.id } }).prefix(100) {
            var line = "\(ref(list: list.id)!) “\(list.title)” \(list.kind.rawValue)"
            line += " · started \(Day.text(list.created)) · archived \(Day.text(list.archived!))"
            func names(_ items: [ListItem]) -> String {
                items.prefix(60).map { String($0.title.prefix(80)) }.joined(separator: ", ")
            }
            let (done, left) = (list.checks.filter(\.checked), list.checks.filter { !$0.checked })
            var more = done.isEmpty ? "" : " · ticked: \(names(done))"
            if !left.isEmpty { more += " · \(done.isEmpty ? "had" : "left undone"): \(names(left))" }
            let words = list.items.filter { $0.style == .text && $0.table == nil }.map(\.title).joined(separator: " ")
            if !words.trimmed.isEmpty { more += " · text: \(words.prefix(400))" }
            for table in list.items.compactMap(\.table) { more += " · table: " + table.texts.prefix(12).map { $0.joined(separator: " | ") }.joined(separator: " / ").prefix(400) }
            if line.count + more.count <= room { line += more }
            guard line.count <= room else { break }
            room -= line.count
            lines.append(line)
        }
        return lines
    }

    private func describe(_ comment: TaskComment) -> String {
        "comment by \(comment.author) \(Self.stamp(comment.created)): \(comment.text.prefix(300))"
    }

    private func describe(_ task: NestTask, includeComments: Bool) -> String {
        let ref = ref(task: task.id)!
        var line = "\(ref) “\(task.title)” owner \(task.owner)"
        if let due = task.due { line += " · due \(Self.stamp(due))" }
        if let done = task.completed { line += " · done \(Self.stamp(done))" + (task.completedBy.map { " by \($0)" } ?? "") }
        switch task.repeats {
        case .never: break
        case .days(let days): line += " · repeats every \(days) days"
        case .months(let months): line += " · repeats every \(months) months"
        }
        if let duty = board.duty(of: task) { line += " · responsibility \(self.ref(duty: duty.id))" }
        if task.completed == nil {
            if let helping = task.helping { line += " · taken from \(helping)" }
            if let help = task.help, help != .show { line += " · help \(help.rawValue)" }
            if let waiting = task.waiting { line += " · waiting for a reply since \(Day.text(waiting))" }
            if task.doing == true { line += " · in progress" }
            if let why = task.why, !why.isEmpty { line += " · why: \(why.prefix(200))" }
        }
        if !task.notes.isEmpty { line += " · notes: \(task.notes.prefix(300))" }
        for (key, step) in register(steps: task) {
            line += "\n  \(key) [\(step.done ? "x" : " ")] \(step.title) (\(step.owner))"
        }
        for link in task.links ?? [] { line += "\n  saved page \(describe(link))" }
        if includeComments {
            for comment in task.thread.suffix(5) { line += "\n  " + describe(comment) }
        }
        return line
    }

    /// Whether the home lets the AI read prices, companies and people's facts.
    private var detailsAllowed: Bool { board.setup?.detailsToAI == true }

    private func describe(_ duty: Duty) -> String {
        var line = "\(ref(duty: duty.id)) “\(duty.title)” owner \(duty.owner)"
        if duty.heavy { line += " · heavy now" }
        if duty.own { line += " · needs no help" }
        if !duty.about.isEmpty { line += " · includes: \(duty.about.prefix(200))" }
        if !duty.pieces.isEmpty { line += " · would help: \(duty.pieces.joined(separator: "; ").prefix(300))" }
        // Contacts, sizes and habits are details too.
        if detailsAllowed, !duty.know.isEmpty { line += " · good to know: \(duty.know.prefix(300))" }
        return line
    }

    private func describe(_ letter: Letter) -> String {
        var line = "\(ref(letter: letter.id)) “\(letter.name)”"
        if !letter.to.isEmpty { line += " to \(letter.to)" }
        if let duty = letter.duty, board.duties[id: duty] != nil { line += " · responsibility \(ref(duty: duty))" }
        if let sent = letter.sent {
            return line + " · sent \(Day.text(sent))" + (letter.sentBy.map { " by \($0)" } ?? "") + ", waiting for a reply"
        }
        line += " · not sent"
        if let look = letter.look { line += " · \(look) is asked to read it" }
        if let ok = letter.ok { line += " · \(ok) says it’s fine" }
        if !letter.ideas.isEmpty { line += " · ideas: " + String(letter.ideas.map { "\($0.who): \($0.text)" }.joined(separator: "; ").prefix(600)) }
        if !letter.text.isEmpty { line += "\n  text: \(letter.text.prefix(1500))" }
        return line
    }

    private func describe(_ laundry: Laundry) -> String {
        var line = "looked after by \(laundry.owner)"
        if !laundry.days.isEmpty { line += " · days \(Self.names(ofDays: laundry.days))" }
        switch laundry.stage {
        case .none: line += " · nothing in the machine"
        case .washing: line += " · machine on" + (laundry.ready.map { ", done \(Self.stamp($0))" } ?? "")
        case .drying: line += " · drying" + (laundry.hung.map { " since \(Self.stamp($0))" } ?? "")
        }
        let steps = laundry.steps.map { (step: Laundry.Step) -> String in
            let who = step.by.map { "by \($0)" } ?? (step.welcome ? "help welcome" : "\(laundry.owner) does it")
            return "\(step.id.rawValue) \(who)"
        }
        return line + " · " + steps.joined(separator: ", ")
    }

    /// What the two have said about this week.
    private func weekLines(_ now: Date) -> [String] {
        let monday = Self.monday(of: now)
        let said = [me, partner].compactMap { board.weekNote(by: $0) }.filter { $0.at >= monday && !$0.words.trimmed.isEmpty }
        return said.isEmpty ? [] : ["\nThis week in their own words:"] + said.map { "\($0.by): \($0.words.prefix(400))" }
    }

    /// Only names and end days, unless the home has allowed the rest.
    private func detailLines() -> [String] {
        var out: [String] = []
        if !board.affairs.isEmpty {
            out.append("\nInsurance, bills and contracts" + (detailsAllowed ? ":" : ". Companies, prices and notes aren’t shared with you:"))
            for affair in board.affairs.prefix(100) {
                var line = "\(ref(affair: affair.id)) “\(affair.title)”"
                if let due = affair.due { line += " · ends or renews \(due)" }
                if detailsAllowed {
                    line += " · \(affair.group.rawValue) · looked after by \(affair.owner)"
                    if !affair.company.isEmpty { line += " · \(affair.company)" }
                    if let price = affair.price { line += " · \(price.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never))) € a \(affair.yearly ? "year" : "month")" }
                    if affair.auto { line += " · paid automatically" }
                    if !affair.notes.isEmpty { line += " · notes: \(affair.notes.prefix(300))" }
                }
                out.append(line)
            }
        }
        if detailsAllowed {
            let known = board.people.filter { person in person.facts.contains { !$0.value.isEmpty } }
            out.append("\nFacts about people:")
            if known.isEmpty { out.append("(none)") }
            for person in known.prefix(20) {
                let facts = person.facts.filter { !$0.value.isEmpty }.map { "\($0.name) \($0.value)" }.joined(separator: "; ")
                out.append("\(person.name): \(facts.prefix(600))")
            }
        }
        return out
    }

    private static let weekdayKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    private static func names(ofDays days: [Int]) -> String {
        Set(days).sorted().compactMap { weekdayKeys.indices.contains($0) ? weekdayKeys[$0] : nil }.joined(separator: ", ")
    }

    /// "every 7 days" or "on mon, thu, reminder 18:00", for the model.
    private static func rhythm(of routine: Routine) -> String {
        let rhythm = routine.weekdays.map { "on \(names(ofDays: $0))" } ?? "every \(routine.interval) days"
        return rhythm + (routine.remind.map { String(format: ", reminder %02d:%02d", $0 / 60, $0 % 60) } ?? "")
    }

    private static func monday(of date: Date) -> Date {
        let today = Day.calendar.startOfDay(for: date)
        return Day.calendar.date(byAdding: .day, value: -Routine.weekday(of: date), to: today) ?? today
    }

    private func describe(_ link: WebLink) -> String {
        "\(ref(page: link)) " + [link.title, link.price, link.detail, link.note, link.site].filter { !$0.isEmpty }.joined(separator: " | ")
    }

    private func ref(page: WebLink) -> String {
        if let key = pages.first(where: { $0.value.id == page.id })?.key { return key }
        counter += 1
        pages["w\(counter)"] = page
        return "w\(counter)"
    }

    /// Gives the task's steps refs like t3.1 in their current order.
    @discardableResult private func register(steps task: NestTask) -> [(String, WorkStep)] {
        guard let base = tasks.first(where: { $0.value == task.id })?.key else { return [] }
        for key in steps.keys where key.hasPrefix(base + ".") { steps[key] = nil }
        return task.steps.enumerated().map { index, step in
            let key = "\(base).\(index + 1)"
            steps[key] = (task.id, step.id)
            return (key, step)
        }
    }

    private func stepList(_ task: NestTask) -> String {
        let refs = register(steps: task)
        return refs.isEmpty ? "" : " Steps: " + refs.map { "\($0.0) \($0.1.title)" }.joined(separator: "; ") + "."
    }

    // MARK: References

    @discardableResult private func ref(task id: UUID) -> String? {
        guard let task = board.tasks[id: id], !task.personal else { return nil }
        if let key = tasks.first(where: { $0.value == id })?.key { return key }
        counter += 1
        tasks["t\(counter)"] = id
        return "t\(counter)"
    }

    @discardableResult private func ref(list id: UUID) -> String? {
        guard let list = board.lists[id: id], !list.personal else { return nil }
        if let key = lists.first(where: { $0.value == id })?.key { return key }
        counter += 1
        lists["l\(counter)"] = id
        return "l\(counter)"
    }

    func ref(item id: UUID, in list: UUID) -> String {
        guard let listRef = ref(list: list) else { return "l?" }
        if let key = items.first(where: { $0.value.item == id })?.key { return key }
        let count = items.keys.filter { $0.hasPrefix(listRef + ".") }.count
        let key = "\(listRef).\(count + 1)"
        items[key] = (list, id)
        return key
    }

    private func ref(routine id: UUID) -> String {
        if let key = routines.first(where: { $0.value == id })?.key { return key }
        counter += 1
        routines["r\(counter)"] = id
        return "r\(counter)"
    }

    private func ref(memory id: UUID) -> String {
        if let key = memories.first(where: { $0.value == id })?.key { return key }
        counter += 1
        memories["m\(counter)"] = id
        return "m\(counter)"
    }

    private func ref(date id: UUID) -> String {
        if let key = dates.first(where: { $0.value == id })?.key { return key }
        counter += 1
        dates["d\(counter)"] = id
        return "d\(counter)"
    }

    private func ref(duty id: UUID) -> String {
        if let key = duties.first(where: { $0.value == id })?.key { return key }
        counter += 1
        duties["o\(counter)"] = id
        return "o\(counter)"
    }

    private func ref(letter id: UUID) -> String {
        if let key = letters.first(where: { $0.value == id })?.key { return key }
        counter += 1
        letters["q\(counter)"] = id
        return "q\(counter)"
    }

    private func ref(affair id: UUID) -> String {
        if let key = affairs.first(where: { $0.value == id })?.key { return key }
        counter += 1
        affairs["a\(counter)"] = id
        return "a\(counter)"
    }

    /// The ref of a record this chat may see.
    func ref(for link: AgentLog.Link) -> String? {
        guard title(of: link) != nil else { return nil }
        switch link.kind {
        case .task: return ref(task: link.id)
        case .list: return ref(list: link.id)
        case .routine: return ref(routine: link.id)
        case .area: return nil
        case .memory: return board.memories[id: link.id].flatMap { !$0.personal ? ref(memory: link.id) : nil }
        case .date: return board.dates[id: link.id].flatMap { !$0.personal ? ref(date: link.id) : nil }
        case .duty: return ref(duty: link.id)
        case .letter: return ref(letter: link.id)
        case .affair: return ref(affair: link.id)
        case .person, .laundry, .weekNote: return nil
        }
    }

    func event(for ref: String) -> DayEvent? { shown[ref] }

    func ref(event: DayEvent) -> String {
        if let key = shown.first(where: { $0.value == event })?.key { return key }
        counter += 1
        shown["e\(counter)"] = event
        return "e\(counter)"
    }

    /// Turns the refs in a reply, like [[t3]], into links that last. Refs only mean something during this run.
    func linked(_ reply: String) -> String {
        var result = ""
        // Alone on its line, a page brings its price and details along.
        let reply = reply.components(separatedBy: "\n").map { line in
            guard let match = line.wholeMatch(of: /\s*(?:[-*•]|\d{1,3}[.)])?\s*\[\[\s*(w\d+)\s*\]\][.,;:]?\s*/) else { return line }
            return pages[String(match.1)]?.markdown ?? ""
        }.joined(separator: "\n")
        var rest = Substring(reply)
        while let match = rest.firstMatch(of: /\[\[\s*([a-z]\d+(?:\.\d+)?)\s*\]\]/) {
            result += rest[..<match.range.lowerBound]
            let key = String(match.1)
            if let event = shown[key] {
                result += ReplyLink.markdown(event)
            } else if let page = pages[key] {
                result += "[\(ReplyLink.escaped(page.title))](\(page.id))"
            } else if let link = link(for: key), let title = title(of: link) {
                // An entry or a step opens its note or task, under its own name.
                let part = items[key].flatMap { board.lists[id: $0.list]?.items[id: $0.item]?.label }
                    ?? steps[key].flatMap { board.tasks[id: $0.task]?.steps[id: $0.step]?.title }
                result += part.map { "\($0) (\(ReplyLink.markdown(title, link)))" } ?? ReplyLink.markdown(title, link)
            }
            rest = rest[match.range.upperBound...]
        }
        return (result + rest).trimmed
    }

    func title(of link: AgentLog.Link) -> String? {
        switch link.kind {
        case .task: board.tasks[id: link.id].flatMap { $0.personal ? nil : $0.title }
        case .list: board.lists[id: link.id].flatMap { $0.personal ? nil : $0.title }
        case .memory: board.memories[id: link.id].flatMap { $0.personal ? nil : $0.text }
        case .routine: board.routines[id: link.id]?.title
        case .area: nil
        case .date: board.dates[id: link.id].flatMap { $0.personal ? nil : $0.title }
        case .duty: board.duties[id: link.id]?.title
        case .letter: board.letters[id: link.id]?.name
        case .affair: board.affairs[id: link.id]?.title
        case .person: board.people[id: link.id]?.name
        case .laundry: board.laundry == nil ? nil : String(localized: "Laundry")
        case .weekNote: board.weekNotes[id: link.id]?.words
        }
    }

    /// What a ref from the notes points at. Items and steps link to their list or task.
    func link(for ref: String) -> AgentLog.Link? {
        let key = ref.trimmed
        if let id = tasks[key] { return AgentLog.Link(kind: .task, id: id) }
        if let id = lists[key] { return AgentLog.Link(kind: .list, id: id) }
        if let id = routines[key] { return AgentLog.Link(kind: .routine, id: id) }
        if let id = memories[key] { return AgentLog.Link(kind: .memory, id: id) }
        if let id = dates[key] { return AgentLog.Link(kind: .date, id: id) }
        if let id = duties[key] { return AgentLog.Link(kind: .duty, id: id) }
        if let id = letters[key] { return AgentLog.Link(kind: .letter, id: id) }
        if let id = affairs[key] { return AgentLog.Link(kind: .affair, id: id) }
        if let item = items[key] { return AgentLog.Link(kind: .list, id: item.list) }
        if let step = steps[key] { return AgentLog.Link(kind: .task, id: step.task) }
        return nil
    }

    // MARK: Undo record

    private func touch(task id: UUID) { touch(.task, id, board.tasks) }
    private func touch(list id: UUID) { touch(.list, id, board.lists) }
    private func touch(memory id: UUID) { touch(.memory, id, board.memories) }
    private func touch(routine id: UUID) { touch(.routine, id, board.routines) }
    private func touch(date id: UUID) { touch(.date, id, board.dates) }
    private func touch(duty id: UUID) { touch(.duty, id, board.duties) }
    private func touch(letter id: UUID) { touch(.letter, id, board.letters) }
    private func touch(affair id: UUID) { touch(.affair, id, board.affairs) }
    private func touch(person id: UUID) { touch(.person, id, board.people) }
    private func touch(week id: UUID) { touch(.weekNote, id, board.weekNotes) }
    private func touchLaundry() {
        let (kind, id) = (AgentLog.Change.Kind.laundry, AgentLog.laundryID)
        if subject == nil { subject = AgentLog.Link(kind: kind, id: id) }
        let key = "\(kind.rawValue):\(id)"
        guard touched[key] == nil else { return }
        touched[key] = AgentLog.Change(kind: kind, id: id, index: 0, before: AgentLog.encode(board.laundry))
        order.append(key)
    }

    private func touch<T: Codable & Identifiable>(_ kind: AgentLog.Change.Kind, _ id: UUID, _ array: [T])
    where T.ID == UUID {
        if subject == nil { subject = AgentLog.Link(kind: kind, id: id) }
        let key = "\(kind.rawValue):\(id)"
        guard touched[key] == nil else { return }
        let index = array.firstIndex { $0.id == id } ?? 0
        touched[key] = AgentLog.Change(kind: kind, id: id, index: index, before: AgentLog.encode(array[id: id]))
        order.append(key)
    }

    /// The log for this reply, or nil when nothing changed.
    func log() -> AgentLog? {
        var changes: [AgentLog.Change] = []
        for key in order {
            guard var change = touched[key] else { continue }
            switch change.kind {
            case .task: change.after = AgentLog.encode(board.tasks[id: change.id])
            case .list: change.after = AgentLog.encode(board.lists[id: change.id])
            case .memory: change.after = AgentLog.encode(board.memories[id: change.id])
            case .routine: change.after = AgentLog.encode(board.routines[id: change.id])
            case .area: break
            case .date: change.after = AgentLog.encode(board.dates[id: change.id])
            case .duty: change.after = AgentLog.encode(board.duties[id: change.id])
            case .letter: change.after = AgentLog.encode(board.letters[id: change.id])
            case .affair: change.after = AgentLog.encode(board.affairs[id: change.id])
            case .person: change.after = AgentLog.encode(board.people[id: change.id])
            case .weekNote: change.after = AgentLog.encode(board.weekNotes[id: change.id])
            case .laundry: change.after = AgentLog.encode(board.laundry)
            }
            if change.after != change.before { changes.append(change) }
        }
        guard !changes.isEmpty || !events.isEmpty else { return nil }
        return AgentLog(lines: lines, changes: changes, links: links, events: events.isEmpty ? nil : events)
    }

    // MARK: Tools

    private static func tool(_ name: String, _ about: String, _ properties: [String: Any], _ required: [String]) -> [String: Any] {
        [
            "type": "function", "name": name, "description": about,
            "parameters": [
                "type": "object", "properties": properties, "required": required, "additionalProperties": false,
            ],
        ]
    }

    static let proposalTool = tool(
        "propose_task_change",
        "Offer new steps OR a future due date for the attached task. This displays one review card and changes nothing until accepted.",
        [
            "task": ["type": "string", "description": "Ref of the task this discussion is about."],
            "steps": ["type": "array", "items": ["type": "string"], "description": "New steps only. Empty for a due date."] as [String: Any],
            "due": ["type": "string", "description": "Local YYYY-MM-DD or YYYY-MM-DD HH:MM. Empty for steps."],
        ], ["task"])

    static let tools = recordTools + homeTools

    private static let recordTools: [[String: Any]] = {
        let text: [String: Any] = ["type": "string"]
        let texts: [String: Any] = ["type": "array", "items": text]
        let flag: [String: Any] = ["type": "boolean"]
        let date: [String: Any] = [
            "type": "string",
            "description": "Local date YYYY-MM-DD, or YYYY-MM-DD HH:MM. The owner’s iPhone alerts them at that time (09:00 without one), so a reminder is a task with a due time. Empty string removes the date.",
        ]
        let owner: [String: Any] = ["type": "string", "description": "One of the two household members, by name."]
        let months: [String: Any] = [
            "type": "integer", "description": "Instead of repeat_days, for the same day of the month, such as a bill. 12 is yearly.",
        ]
        let duty: [String: Any] = [
            "type": "string", "description": "Ref of the responsibility it belongs to, like o2. Empty string for none.",
        ]
        let help: [String: Any] = [
            "type": "string", "enum": ["show", "ask", "own"],
            "description": "How much the other one is asked in. ask: help is wanted. own: the owner does it alone. show: neither, the usual.",
        ]
        let waiting: [String: Any] = ["type": "boolean", "description": "It waits for somebody’s reply."]
        let doing: [String: Any] = ["type": "boolean", "description": "Its owner is on it right now."]
        let why: [String: Any] = ["type": "string", "description": "Why it matters now, in the user’s own words. Only when they said so."]
        let weekdays: [String: Any] = [
            "type": "array", "items": ["type": "string", "enum": ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]] as [String: Any],
            "description": "The weekdays it’s done on, in place of interval_days.",
        ]
        let remind: [String: Any] = [
            "type": "string", "description": "HH:MM. Whoever’s turn it is gets a reminder then on the days it’s due. Empty string for none.",
        ]
        let refill: [String: Any] = [
            "type": "boolean", "description": "Something that runs out and is refilled or changed, such as dishwasher salt or a filter.",
        ]
        let step: [String: Any] = [
            "type": "object",
            "properties": [
                "title": text, "how": ["type": "string", "description": "How it’s done, in a sentence."],
                "quick": ["type": "boolean", "description": "Also done when there are only five minutes."],
            ] as [String: Any],
            "required": ["title"], "additionalProperties": false,
        ]
        let guide: [String: Any] = [
            "type": "object", "description": "With what and how it’s done. Only the parts given change.",
            "properties": [
                "take": ["type": "array", "items": text, "description": "What to take out first."] as [String: Any],
                "steps": ["type": "array", "items": step, "description": "All the steps, in order."] as [String: Any],
                "kid": ["type": "string", "description": "What a small child can do. Never anything with cleaning agents."],
            ] as [String: Any],
            "additionalProperties": false,
        ]
        let table: [String: Any] = [
            "type": "array", "items": texts,
            "description": "Makes this a table: its rows, each an array of cell texts, all the same length. The title is then ignored.",
        ]
        let newItem: [String: Any] = [
            "type": "object",
            "properties": [
                "title": text, "section": text, "detail": text,
                "style": ["type": "string", "enum": ["check", "text"], "description": "check (default) has a tick. text is free text, with line breaks if needed."],
                "table": table,
            ],
            "required": ["title"], "additionalProperties": false,
        ]
        return [
            tool(
                "create_task", "Create a task. Owner defaults to the person you act for.",
                [
                    "title": text, "owner": owner, "due": date, "notes": text, "steps": texts,
                    "repeat_days": ["type": "integer", "description": "0 for no repeat."], "repeat_months": months,
                    "responsibility": duty, "help": help, "waiting": waiting, "doing": doing, "why": why,
                ], ["title"]),
            tool(
                "update_task", "Change fields of a task. Only the fields given change.",
                [
                    "task": text, "title": text, "owner": owner, "due": date, "notes": text,
                    "repeat_days": ["type": "integer", "description": "0 for no repeat."], "repeat_months": months,
                    "responsibility": duty, "help": help, "waiting": waiting, "doing": doing, "why": why,
                ], ["task"]),
            tool(
                "complete_task", "Mark a task done, or reopen it with done false.",
                [
                    "task": text, "done": flag,
                    "by": ["type": "string", "description": "Who did it, by name, when it wasn’t the person you act for."],
                ], ["task", "done"]),
            tool("delete_task", "Delete a task.", ["task": text], ["task"]),
            tool(
                "edit_steps", "Add, tick, untick or remove steps of a task. Step refs look like t3.2.",
                [
                    "task": text, "add": texts, "add_owner": owner, "tick": texts, "untick": texts, "remove": texts,
                ], ["task"]),
            tool(
                "create_list", "Create a note. It can mix checklist items, free text and tables, in order. Kind checklist is an ordinary note.",
                [
                    "title": text,
                    "kind": ["type": "string", "enum": ListKind.allCases.map(\.rawValue)],
                    "items": ["type": "array", "items": newItem], "pinned": flag,
                ], ["title"]),
            tool(
                "update_list", "Rename, pin or unpin a note, or archive it. Archived false moves it back among the notes in use.",
                ["list": text, "title": text, "pinned": flag, "archived": flag], ["list"]),
            tool("delete_list", "Delete a note and everything in it.", ["list": text], ["list"]),
            tool("add_items", "Add checklist items, text or tables to an existing note.", ["list": text, "items": ["type": "array", "items": newItem]], ["list", "items"]),
            tool(
                "update_items", "Check, uncheck or edit what is in a note. Item refs look like l2.5. For a table, give all its rows again.",
                [
                    "changes": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "item": text, "title": text, "checked": flag, "section": text, "detail": text, "table": table,
                            ],
                            "required": ["item"], "additionalProperties": false,
                        ] as [String: Any],
                    ]
                ], ["changes"]),
            tool("remove_items", "Remove items, text, tables or saved pages from notes.", ["items": texts], ["items"]),
            tool(
                "search_web",
                "Search the internet: products in any shop or marketplace, prices, opening hours, recipes, how-tos. Takes up to a minute. At most 3 per request.",
                [
                    "request": ["type": "string", "description": "What to find, complete on its own: thing, size, new or used, budget, area. In the user's language. No names, addresses, codes or other private facts about the household."],
                    "marketplace_words": ["type": "string", "description": "When second-hand could do: two to four words to type into a marketplace's own search, such as talvikengät 27. In Finnish in Finland."],
                ], ["request"]),
            tool(
                "save_links", "Save web pages to a task or a note as cards. Pages are refs like w3, or full addresses the user gave.",
                ["to": ["type": "string", "description": "A task or note ref."], "pages": texts], ["to", "pages"]),
            tool("remove_links", "Remove saved pages from a task.", ["task": text, "pages": texts], ["task", "pages"]),
            tool(
                "create_routine", "Create a recurring chore. It’s first due one interval from today, or on the next of its weekdays.",
                [
                    "title": text, "room": text, "owner": owner,
                    "interval_days": ["type": "integer", "description": "1 to 365."],
                    "minutes": ["type": "integer", "description": "5 to 240."], "alternating": flag,
                    "weekdays": weekdays, "remind": remind, "refill": refill, "guide": guide,
                ], ["title", "room"]),
            tool(
                "update_routine", "Change a routine. Owner is whose turn is next. Only the fields given change.",
                [
                    "routine": text, "title": text, "room": text, "owner": owner,
                    "interval_days": ["type": "integer"], "minutes": ["type": "integer"], "alternating": flag,
                    "paused": flag, "weekdays": weekdays, "remind": remind, "refill": refill, "guide": guide,
                    "heavy": ["type": "boolean", "description": "Its owner says it weighs on them this week."],
                ], ["routine"]),
            tool("finish_routine", "Mark a routine done today. Alternating routines pass the turn on.", ["routine": text], ["routine"]),
            tool("delete_routine", "Delete a routine.", ["routine": text], ["routine"]),
            tool(
                "remember", "Save a fact to the household memory under a short topic.", ["text": text, "topic": text],
                ["text"]),
            tool(
                "update_memory", "Correct or extend a memory, or change its topic.",
                ["memory": text, "text": text, "topic": text], ["memory"]),
            tool("forget", "Remove a memory.", ["memory": text], ["memory"]),
            tool(
                "save_date",
                "Save a day that needs something done before it, such as a birthday, car inspection, passport expiry or school holiday, or change one by giving its ref. Huushold brings it up in time.",
                [
                    "date": ["type": "string", "description": "The ref of a saved date to change, like d3. Leave out for a new one."],
                    "title": text, "kind": ["type": "string", "enum": KeyDate.Kind.allCases.map(\.rawValue)],
                    "day": ["type": "string", "description": "YYYY-MM-DD. For a birthday, the day of birth when the year is known."],
                    "every_years": ["type": "integer", "description": "How often it comes round, in years. 0 is once."],
                    "days_before": ["type": "integer", "description": "How many days before to bring it up."],
                    "notes": text,
                ], []),
            tool("delete_date", "Delete a saved date.", ["date": text], ["date"]),
            tool(
                "create_event",
                "Add an event to the user’s calendar, once or repeating. Existing events can’t be changed or deleted.",
                [
                    "title": text,
                    "start": [
                        "type": "string",
                        "description": "Local YYYY-MM-DD HH:MM, or YYYY-MM-DD with all_day. For a repeating event, the first time. Ask the user if they gave no time.",
                    ],
                    "end": ["type": "string", "description": "Same format. One hour after the start when left out. For all_day, the last day."],
                    "all_day": flag, "location": text, "notes": text,
                    "repeat": ["type": "string", "enum": EventDraft.Repeat.allCases.map(\.rawValue)],
                    "repeat_every": ["type": "integer", "description": "2 with weekly means every other week. Default 1."],
                    "repeat_until": ["type": "string", "description": "Last day YYYY-MM-DD. Leave out when it goes on."],
                    "alert_minutes": ["type": "integer", "description": "Minutes before the start. Only when asked for."],
                    "calendar": ["type": "string", "description": "A calendar name from the household notes. Leave out for the usual one."],
                ], ["title", "start"]),
        ]
    }()

    /// What the home keeps besides its tasks, notes and routines.
    private static let homeTools: [[String: Any]] = {
        let text: [String: Any] = ["type": "string"]
        let owner: [String: Any] = ["type": "string", "description": "One of the two household members, by name."]
        let duty: [String: Any] = ["type": "string", "description": "Ref of a responsibility, like o2. Empty string for none."]
        let icon: [String: Any] = ["type": "string", "enum": ["person", "house", "tshirt", "backpack", "bag", "gift", "heart", "car"]]
        let parts: [String: Any] = ["type": "string", "enum": ["wash", "hang", "fold", "away"]]
        let weekdays: [String: Any] = [
            "type": "array", "items": ["type": "string", "enum": ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]] as [String: Any],
            "description": "All the laundry days.",
        ]
        return [
            tool(
                "save_responsibility",
                "Add something one of the two keeps in mind as a whole, such as the child’s clothes, or change one by giving its ref. Only the fields given change.",
                [
                    "responsibility": ["type": "string", "description": "The ref of one to change, like o2. Leave out for a new one."],
                    "title": text, "owner": owner, "icon": icon,
                    "about": ["type": "string", "description": "What it includes."],
                    "pieces": ["type": "array", "items": text, "description": "All the small things the other one could take."] as [String: Any],
                    "know": ["type": "string", "description": "Contacts, sizes and habits worth knowing."],
                    "heavy": ["type": "boolean", "description": "It weighs on its owner now."],
                    "own": ["type": "boolean", "description": "Its owner needs no help with it."],
                ], []),
            tool(
                "save_message",
                "Start a message to somebody outside the home that the two write together, or change one by giving its ref. It’s never sent from here: one of them copies and sends it.",
                [
                    "message": ["type": "string", "description": "The ref of one to change, like q2. Leave out for a new one."],
                    "to": ["type": "string", "description": "Who it’s for, such as the daycare."],
                    "about": ["type": "string", "description": "Its subject in a few words."],
                    "responsibility": duty,
                    "ideas": ["type": "array", "items": text, "description": "New things it should say, added to those already there."] as [String: Any],
                    "text": ["type": "string", "description": "The whole message, ready to send, replacing the earlier text."],
                ], []),
            tool(
                "update_laundry",
                "Change the home’s laundry: who looks after it, its days, how far this load is, and who takes a part of it. Only the fields given change.",
                [
                    "owner": owner, "days": weekdays,
                    "stage": ["type": "string", "enum": ["none", "washing", "drying"], "description": "none: all put away."] as [String: Any],
                    "ready": ["type": "string", "description": "When the machine is done, HH:MM."],
                    "parts": ["type": "array", "items": parts, "description": "The parts that by or help is about."] as [String: Any],
                    "by": ["type": "string", "description": "Who takes those parts this time, by name. Empty string for nobody yet."],
                    "help": ["type": "boolean", "description": "Whether help is welcome with those parts."],
                ], []),
            tool(
                "say_week",
                "Save how this week feels to the person you act for, and what weighs on them. Only the fields given change.",
                [
                    "words": ["type": "string", "description": "In their own words, short. Replaces what they said before. Empty string removes it."],
                    "heavy": ["type": "array", "items": text, "description": "Refs of responsibilities and routines that weigh now."] as [String: Any],
                    "lighter": ["type": "array", "items": text, "description": "Refs of those that don’t weigh any more."] as [String: Any],
                ], []),
            tool(
                "save_affair",
                "Save insurance, a bill or a contract, or change one by giving its ref. Only the fields given change. With an end day, Huushold brings it up a month before.",
                [
                    "affair": ["type": "string", "description": "The ref of one to change, like a2. Leave out for a new one."],
                    "group": ["type": "string", "enum": ["insurance", "bill", "contract"]] as [String: Any],
                    "title": text, "company": text, "owner": owner,
                    "price": ["type": "number", "description": "In euros."],
                    "yearly": ["type": "boolean", "description": "The price is for a year, not for a month."],
                    "due": ["type": "string", "description": "YYYY-MM-DD when it ends or renews. Empty string for none."],
                    "auto": ["type": "boolean", "description": "Paid automatically."],
                    "notes": ["type": "string", "description": "No passwords or card numbers."],
                ], []),
            tool(
                "save_person_fact", "Save a fact about one person in the home, such as a size or an allergy, in place of the earlier one.",
                [
                    "person": ["type": "string", "description": "Their name, also a child’s."],
                    "name": ["type": "string", "description": "What it is, such as Shoe size. Use the name already there."],
                    "value": ["type": "string", "description": "Empty string removes it."],
                ], ["person", "name", "value"]),
            tool(
                "delete_record", "Delete a responsibility, a message, or insurance, a bill or a contract. Tasks of a responsibility stay.",
                ["ref": ["type": "string", "description": "Like o2, q3 or a4."]], ["ref"]),
        ]
    }()

    /// Runs one tool call and returns the result for the model.
    func perform(_ name: String, arguments: String) -> String {
        guard session === store.chatDrafts else { return "Error: the household changed." }
        guard let args = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any] else {
            return "Error: the arguments weren’t valid JSON."
        }
        // History shows these changes as made by the AI for this person.
        store.actor = String(localized: "Huushold AI for \(me)")
        subject = nil
        defer { store.actor = nil }
        do {
            return try run(name, Args(args))
        } catch let error as AgentError {
            return "Error: \(error.text)"
        } catch {
            return "Error: \(error.localizedDescription)"
        }
    }

    /// Looks something up on the web and gives the finds refs, for cards in the reply.
    func search(
        _ arguments: String, started: () -> Void = {},
        using find: (_ request: String, _ unwanted: [String]) async throws -> WebFinds
    ) async throws -> String {
        let values = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any]) ?? [:]
        guard let request = Args(values).text("request"), !request.isEmpty else { return "Error: request is required." }
        guard searches < 3 else { return "Error: that was enough searching. Answer with what you have." }
        searches += 1
        searching = request
        started()
        defer { searching = nil }
        var out: [String] = []
        do {
            let found = try await find(request, unwanted.map(\.title))
            out.append(found.answer)
            var seen = Set(unwanted.map(\.id))
            for item in found.finds.prefix(6) {
                let detail = item.details + (item.checked || item.price.isEmpty ? "" : (item.details.isEmpty ? "" : " · ") + "price not checked")
                guard let link = WebLink(item.url, title: item.title, price: item.price, detail: detail, note: item.note),
                    seen.insert(link.id).inserted
                else { continue }
                out.append(describe(link))
            }
            if out.count == 1 { out.append("No pages to show.") }
        } catch {
            try Task.checkCancellation()
            out.append("The search failed: \(error.localizedDescription)")
        }
        if inFinland, let words = Args(values).text("marketplace_words"), !words.isEmpty {
            out.append("Second-hand marketplaces the search can't see into. Show these after the finds; they open the marketplace's own current results:")
            for (name, address, key) in [
                ("Tori", "https://www.tori.fi/recommerce/forsale/search", "q"), ("Vinted", "https://www.vinted.fi/catalog", "search_text"),
            ] {
                var parts = URLComponents(string: address)
                parts?.queryItems = [URLQueryItem(name: key, value: String(words.prefix(80)))]
                if let link = WebLink(parts?.string ?? "", title: "\(name): \(words)", detail: String(localized: "Second-hand, current listings")) {
                    out.append(describe(link))
                }
            }
        }
        return out.joined(separator: "\n")
    }

    private struct AgentError: Error { let text: String }

    private struct Args {
        let values: [String: Any]
        init(_ values: [String: Any]) { self.values = values }
        func text(_ key: String) -> String? { (values[key] as? String)?.trimmed }
        func texts(_ key: String) -> [String] { (values[key] as? [Any] ?? []).compactMap { ($0 as? String)?.trimmed } }
        func flag(_ key: String) -> Bool? { values[key] as? Bool }
        func has(_ key: String) -> Bool { values[key] != nil && !(values[key] is NSNull) }
        func number(_ key: String) -> Double? { (values[key] as? NSNumber)?.doubleValue }
        func object(_ key: String) -> Args? { (values[key] as? [String: Any]).map(Args.init) }
        func int(_ key: String) -> Int? { (values[key] as? NSNumber)?.intValue }
        func objects(_ key: String) -> [Args] { (values[key] as? [Any] ?? []).compactMap { ($0 as? [String: Any]).map(Args.init) } }
        func rows(_ key: String) -> [[String]]? {
            (values[key] as? [Any])?.map { row in
                (row as? [Any] ?? []).map { ($0 as? String)?.trimmed ?? ($0 as? NSNumber)?.stringValue ?? "" }
            }
        }
        func required(_ key: String) throws -> String {
            guard let value = text(key), !value.isEmpty else { throw AgentError(text: "\(key) is required.") }
            return value
        }
    }

    private func findTask(_ args: Args) throws -> NestTask {
        let key = try args.required("task")
        guard let id = tasks[key], let task = board.tasks[id: id], !task.personal else {
            throw AgentError(text: "No task \(key). It may have been deleted.")
        }
        return task
    }

    private func findList(_ key: String) throws -> NestList {
        guard let id = lists[key], let list = board.lists[id: id], !list.personal else {
            throw AgentError(text: "No note \(key). It may have been deleted.")
        }
        return list
    }

    private func findRoutine(_ args: Args) throws -> Routine {
        let key = try args.required("routine")
        guard let id = routines[key], let routine = board.routines[id: id] else {
            throw AgentError(text: "No routine \(key). It may have been deleted.")
        }
        return routine
    }

    /// Reuses an existing topic's spelling, so "kids" files with "Kids".
    private func topicName(_ text: String?) -> String? {
        guard let text = text?.trimmed, !text.isEmpty else { return nil }
        let known = board.memories.filter { !$0.personal }.compactMap(\.topic)
        return known.first { $0.lowercased() == text.lowercased() } ?? text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func clamp(_ value: Int?, _ range: ClosedRange<Int>) -> Int? {
        value.map { min(max($0, range.lowerBound), range.upperBound) }
    }

    private func person(_ name: String?) throws -> String? {
        guard let name, !name.isEmpty else { return nil }
        for member in [me, partner] where member.lowercased() == name.lowercased() { return member }
        if ["me", "i", "myself"].contains(name.lowercased()) { return me }
        throw AgentError(text: "\(name) isn’t in this household. Use \(me) or \(partner).")
    }

    private func date(_ text: String?) throws -> Date?? {
        guard let text else { return nil }
        if text.isEmpty { return .some(nil) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                return format == "yyyy-MM-dd" ? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: date) : date
            }
        }
        throw AgentError(text: "Use YYYY-MM-DD for dates.")
    }

    /// Monday 0 to Sunday 6. Nil when they weren't given.
    private func weekdays(_ args: Args, _ key: String) throws -> [Int]? {
        guard args.has(key) else { return nil }
        let days = try args.texts(key).map { name -> Int in
            guard let day = Self.weekdayKeys.firstIndex(of: String(name.lowercased().prefix(3))) else {
                throw AgentError(text: "Unknown weekday \(name).")
            }
            return day
        }
        return Set(days).sorted()
    }

    /// Minutes from midnight. An empty text removes the time.
    private func clock(_ text: String?) throws -> Int?? {
        guard let text else { return nil }
        if text.isEmpty { return .some(nil) }
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == "." }).map { Int($0) }
        guard parts.count == 2, let hour = parts[0], let minute = parts[1], (0..<24).contains(hour), (0..<60).contains(minute) else {
            throw AgentError(text: "Use HH:MM for a time of day.")
        }
        return .some(hour * 60 + minute)
    }

    /// The ref of a responsibility. An empty text is for none.
    private func dutyID(_ text: String?) throws -> UUID?? {
        guard let text else { return nil }
        if text.isEmpty { return .some(nil) }
        guard let id = duties[text], board.duties[id: id] != nil else {
            throw AgentError(text: "No responsibility \(text). It may have been deleted.")
        }
        return .some(id)
    }

    private func helpWish(_ args: Args) throws -> HelpWish? {
        guard let text = args.text("help"), !text.isEmpty else { return nil }
        guard let help = HelpWish(rawValue: text) else { throw AgentError(text: "Unknown help \(text).") }
        return help
    }

    private static func guide(_ args: Args, from old: Guide?) -> Guide? {
        guard let given = args.object("guide") else { return old }
        var guide = old ?? Guide()
        if given.has("take") { guide.take = given.texts("take").filter { !$0.isEmpty } }
        if given.has("steps") {
            guide.steps = given.objects("steps").compactMap { step -> GuideStep? in
                guard let title = step.text("title"), !title.isEmpty else { return nil }
                var next = old?.steps.first { $0.title.lowercased() == title.lowercased() } ?? GuideStep(title: title)
                next.title = title
                if let how = step.text("how") { next.how = how }
                if let quick = step.flag("quick") { next.quick = quick }
                return next
            }
        }
        if let kid = given.text("kid") { guide.kid = kid }
        return guide.take.isEmpty && guide.steps.isEmpty && guide.kid.isEmpty && guide.own.isEmpty ? nil : guide
    }

    /// "lauantai ja sunnuntai", for a line in the chat.
    private static func spoken(days: [Int]) -> String {
        let names = Calendar.current.standaloneWeekdaySymbols
        return days.map { names[($0 + 1) % 7] }.formatted(.list(type: .and))
    }
    private static func spoken(time minutes: Int) -> String {
        Notice.moment(minutes, on: .now)?.formatted(.dateTime.hour().minute()) ?? ""
    }
    private static func partName(_ part: Laundry.Step.Part) -> String {
        switch part {
        case .wash: String(localized: "washing")
        case .hang: String(localized: "hanging up")
        case .fold: String(localized: "folding")
        case .away: String(localized: "putting away")
        }
    }

    /// The day an affair ends is a date to remember with the same id, so it comes up on Home a month before.
    /// Core/HomeDetails.swift keeps the same rule. Keep only one of them when they meet.
    private func keepAffairDate(_ affair: Affair) {
        touch(date: affair.id)
        guard let due = affair.due else {
            board.dates[id: affair.id] = nil
            return
        }
        let kind: KeyDate.Kind = affair.group == .insurance ? .insurance : .other
        var item = board.dates[id: affair.id] ?? KeyDate(id: affair.id, title: affair.title, kind: kind, day: due, years: 1, lead: 30)
        (item.title, item.kind, item.day) = (affair.title, kind, due)
        board.dates[id: affair.id] = item
    }

    private func event(_ args: Args) throws -> EventDraft {
        let allDay = args.flag("all_day") ?? false
        func moment(_ key: String) throws -> Date? {
            guard let text = args.text(key), !text.isEmpty, let date = try date(text) ?? nil else { return nil }
            if allDay { return Calendar.current.startOfDay(for: date) }
            guard text.contains(":") else {
                throw AgentError(text: "\(key) needs a time, or set all_day. Ask the user what time it is if they didn’t say.")
            }
            return date
        }
        let title = try args.required("title")
        guard let start = try moment("start") else { throw AgentError(text: "start is required.") }
        let end = try moment("end") ?? (allDay ? start : start.addingTimeInterval(3600))
        guard end >= start, allDay || end > start else { throw AgentError(text: "The event must end after it starts.") }
        var draft = EventDraft(title: String(title.prefix(500)), start: start, end: end, allDay: allDay)
        draft.location = args.text("location") ?? ""
        draft.notes = args.text("notes") ?? ""
        if let text = args.text("repeat"), !text.isEmpty {
            guard let repeats = EventDraft.Repeat(rawValue: text) else { throw AgentError(text: "Unknown repeat \(text).") }
            draft.repeats = repeats
        }
        draft.every = Self.clamp(args.int("repeat_every"), 1...99) ?? 1
        if let until = try date(args.text("repeat_until")) ?? nil {
            // The whole last day counts.
            let last = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: until) ?? until
            guard last > start else { throw AgentError(text: "repeat_until is before the event starts.") }
            draft.until = last
        }
        draft.alertMinutes = Self.clamp(args.int("alert_minutes"), 0...40_320)
        if let calendar = args.text("calendar"), !calendar.isEmpty { draft.calendar = calendar }
        return draft
    }

    /// Nil when neither was given. Months win, as 0 days often comes along with them.
    private static func rhythm(_ args: Args) -> TaskRhythm? {
        let (days, months) = (args.int("repeat_days"), args.int("repeat_months"))
        if let months, months > 0 { return .months(min(months, 120)) }
        if let days, days > 0 { return .days(min(days, 3650)) }
        return days == nil && months == nil ? nil : .never
    }

    private func say(_ line: String) {
        lines.append(line)
        links.append(subject)
    }

    private func run(_ name: String, _ args: Args) throws -> String {
        switch name {
        case "propose_task_change":
            let task = try findTask(args)
            guard canProposeTaskChange, let target = proposalTarget, task.id == target.id,
                !task.personal, task.completed == nil, task.title == target.title
            else { throw AgentError(text: "Only one proposal for the task open in this discussion is allowed.") }
            let additions = args.texts("steps")
            let due = args.text("due") ?? ""
            guard additions.isEmpty != due.isEmpty else { throw AgentError(text: "Provide either steps or a due date.") }
            if !additions.isEmpty {
                guard task.owner == target.owner, additions.count <= 100, additions.allSatisfy({ (1...500).contains($0.count) }),
                    let card = task.stepSuggestion(additions)
                else { throw AgentError(text: "Offer only new, short steps for the same owner.") }
                proposal = card
            } else {
                guard let proposed = try date(due) ?? nil, proposed > .now, task.due == target.due, task.due != proposed
                else { throw AgentError(text: "Offer a new future date for an unchanged task.") }
                proposal = task.dueSuggestion(proposed)
            }
            return "Ready for review. Nothing has been applied. Do not apply this proposal yourself."

        case "create_task":
            let title = try args.required("title")
            var task = NestTask(title: title, owner: try person(args.text("owner")) ?? me)
            if let due = try date(args.text("due")) { task.due = due }
            task.notes = args.text("notes") ?? ""
            task.repeats = Self.rhythm(args) ?? .never
            if let duty = try dutyID(args.text("responsibility")) { task.duty = duty }
            task.help = try helpWish(args)
            if args.flag("waiting") == true { task.waiting = .now }
            if args.flag("doing") == true { task.doing = true }
            if let why = args.text("why"), !why.isEmpty { task.why = why }
            task.steps = args.texts("steps").filter { !$0.isEmpty }.map { WorkStep(title: $0, owner: task.owner) }
            touch(task: task.id)
            board.tasks.insert(task, at: 0)
            let ref = ref(task: task.id)!
            say(
                (task.owner == me ? String(localized: "Added task “\(title)”") : String(localized: "Added task “\(title)” for \(task.owner)"))
                    + (task.due.map { String(localized: ", due \(Self.day($0))") } ?? ""))
            return "Created \(ref)." + stepList(task)

        case "update_task":
            var task = try findTask(args)
            var changed: [String] = []
            if let title = args.text("title"), !title.isEmpty, title != task.title {
                task.title = title
                changed.append(String(localized: "renamed"))
            }
            if let owner = try person(args.text("owner")), owner != task.owner {
                task.owner = owner
                // Given for good, so it isn't help any more, and the new owner hasn't started.
                (task.helping, task.doing) = (nil, nil)
                changed.append(String(localized: "gave it to \(owner)"))
            }
            if let due = try date(args.text("due")), due != task.due {
                task.due = due
                changed.append(due.map { String(localized: "due \(Self.day($0))") } ?? String(localized: "removed the date"))
            }
            if let notes = args.text("notes"), notes != task.notes {
                task.notes = notes
                changed.append(String(localized: "notes"))
            }
            if let rhythm = Self.rhythm(args), rhythm != task.repeats {
                task.repeats = rhythm
                switch rhythm {
                case .never: changed.append(String(localized: "no repeat"))
                case .days(let days): changed.append(String(localized: "repeats every \(days) days"))
                case .months(1): changed.append(String(localized: "repeats every month"))
                case .months(let months): changed.append(String(localized: "repeats every \(months) months"))
                }
            }
            if let duty = try dutyID(args.text("responsibility")), duty != task.duty {
                task.duty = duty
                let title = duty.flatMap { board.duties[id: $0]?.title }
                changed.append(title.map { String(localized: "responsibility \($0)") } ?? String(localized: "no responsibility"))
            }
            if let help = try helpWish(args), help != task.help ?? .show {
                task.help = help
                switch help {
                case .show: changed.append(String(localized: "no help needed"))
                case .ask: changed.append(String(localized: "help is welcome"))
                case .own: changed.append(String(localized: "\(task.owner) does it alone"))
                }
            }
            if let waiting = args.flag("waiting"), waiting != (task.waiting != nil) {
                task.waiting = waiting ? .now : nil
                changed.append(waiting ? String(localized: "waiting for a reply") : String(localized: "not waiting any more"))
            }
            if let doing = args.flag("doing"), doing != (task.doing == true) {
                task.doing = doing ? true : nil
                changed.append(doing ? String(localized: "in progress") : String(localized: "not in progress"))
            }
            if let why = args.text("why"), why != task.why ?? "" {
                task.why = why.isEmpty ? nil : why
                changed.append(String(localized: "why it matters"))
            }
            guard !changed.isEmpty else { return "Nothing to change." }
            touch(task: task.id)
            board.tasks[id: task.id] = task
            say(String(localized: "Changed “\(task.title)”: \(changed.joined(separator: ", "))"))
            return "Updated."

        case "complete_task":
            let task = try findTask(args)
            let done = args.flag("done") ?? true
            guard (task.completed != nil) != done else { return done ? "Already done." : "Already open." }
            let doer = try person(args.text("by")) ?? me
            touch(task: task.id)
            // The next round of a repeating task comes or goes with it, and Undo takes that back too.
            if task.repeats != .never { touch(task: task.nextID) }
            if done {
                store.complete(task, by: doer, quietly: true)
                say(doer == me ? String(localized: "Completed “\(task.title)”") : String(localized: "Completed “\(task.title)”, done by \(doer)"))
                if task.repeats != .never, let next = board.tasks[id: task.nextID], let due = next.due {
                    return "Done. It repeats, so the next one is \(ref(task: next.id) ?? "") due \(Self.day(due))."
                }
            } else {
                store.reopen(task.id)
                say(String(localized: "Reopened “\(task.title)”"))
            }
            return "Done."

        case "delete_task":
            let task = try findTask(args)
            touch(task: task.id)
            board.tasks[id: task.id] = nil
            say(String(localized: "Deleted task “\(task.title)”"))
            return "Deleted."

        case "edit_steps":
            var task = try findTask(args)
            let owner = try person(args.text("add_owner")) ?? task.owner
            func step(_ key: String) throws -> Int {
                guard let found = steps[key], found.task == task.id,
                    let index = task.steps.firstIndex(where: { $0.id == found.step })
                else { throw AgentError(text: "No step \(key) in this task.") }
                return index
            }
            var notes: [String] = []
            for key in args.texts("tick") { task.steps[try step(key)].tick(true, by: me) }
            for key in args.texts("untick") { task.steps[try step(key)].tick(false, by: me) }
            let removing = try args.texts("remove").map { try step($0) }
            for index in removing.sorted(by: >) { task.steps.remove(at: index) }
            let added = args.texts("add").filter { !$0.isEmpty }
            task.steps += added.map { WorkStep(title: $0, owner: owner) }
            if !added.isEmpty { notes.append(added.count == 1 ? String(localized: "added 1 step") : String(localized: "added \(added.count) steps")) }
            if !args.texts("tick").isEmpty { notes.append(String(localized: "ticked \(args.texts("tick").count)")) }
            if !args.texts("untick").isEmpty { notes.append(String(localized: "unticked \(args.texts("untick").count)")) }
            if !removing.isEmpty { notes.append(String(localized: "removed \(removing.count)")) }
            guard !notes.isEmpty else { return "Nothing to change." }
            touch(task: task.id)
            board.tasks[id: task.id] = task
            say(String(localized: "Steps of “\(task.title)”: \(notes.joined(separator: ", "))"))
            return "Updated." + stepList(task)

        case "create_list":
            let title = try args.required("title")
            let kind = args.text("kind").flatMap(ListKind.init(rawValue:))
                ?? (title.lowercased().contains("pack") ? .packing : .checklist)
            let entries = args.objects("items").compactMap(Self.item)
            guard entries.count <= 300 else { throw AgentError(text: "At most 300 items.") }
            let list = NestList(
                title: title, kind: kind, pinned: args.flag("pinned") ?? false, items: entries)
            touch(list: list.id)
            board.lists.insert(list, at: 0)
            let ref = ref(list: list.id)!
            let count = list.checks.count
            say(
                count == 0 ? String(localized: "Created note “\(title)”")
                    : count == 1 ? String(localized: "Created note “\(title)” with 1 item")
                    : String(localized: "Created note “\(title)” with \(count) items"))
            return "Created \(ref)."

        case "update_list":
            var list = try findList(try args.required("list"))
            let old = list
            if let title = args.text("title"), !title.isEmpty { list.title = title }
            if let pinned = args.flag("pinned") { list.pinned = pinned }
            if let archived = args.flag("archived"), archived != (list.archived != nil) { list.archived = archived ? .now : nil }
            guard list != board.lists[id: list.id] else { return "Nothing to change." }
            touch(list: list.id)
            board.lists[id: list.id] = list
            if old.title != list.title { say(String(localized: "Renamed “\(old.title)” to “\(list.title)”")) }
            if old.pinned != list.pinned { say(list.pinned ? String(localized: "Pinned “\(list.title)”") : String(localized: "Unpinned “\(list.title)”")) }
            if old.archived != list.archived { say(list.archived == nil ? String(localized: "Moved “\(list.title)” back to Notes") : String(localized: "Archived “\(list.title)”")) }
            return "Updated."

        case "delete_list":
            let list = try findList(try args.required("list"))
            touch(list: list.id)
            board.lists[id: list.id] = nil
            say(String(localized: "Deleted note “\(list.title)”"))
            return "Deleted."

        case "add_items":
            var list = try findList(try args.required("list"))
            guard list.archived == nil else {
                throw AgentError(text: "“\(list.title)” is archived. Make a new note, or move it back first with update_list and archived false.")
            }
            let entries = args.objects("items").compactMap(Self.item)
            guard !entries.isEmpty else { throw AgentError(text: "Give at least one item.") }
            guard list.items.count + entries.count <= 500 else { throw AgentError(text: "The note would be too long.") }
            touch(list: list.id)
            list.items += entries
            board.lists[id: list.id] = list
            let refs = entries.map { ref(item: $0.id, in: list.id) }
            say(String(localized: "Added \(Self.names(entries.map(Self.name))) to “\(list.title)”"))
            return "Added \(refs.joined(separator: ", "))."

        case "update_items":
            var summary: [String] = []
            for change in args.objects("changes") {
                let key = try change.required("item")
                guard let found = items[key], var list = board.lists[id: found.list], !list.personal,
                    var item = list.items[id: found.item]
                else { throw AgentError(text: "No item \(key). It may have been removed.") }
                let before = item
                if let title = change.text("title"), !title.isEmpty { item.title = title }
                if item.isCheck, let checked = change.flag("checked") { item.checked = checked }
                if item.table != nil, let rows = change.rows("table") { item.table?.replace(with: rows) }
                if let section = change.text("section") { item.section = section }
                if let detail = change.text("detail") { item.detail = detail }
                guard item != before else { continue }
                touch(list: list.id)
                list.items[id: item.id] = item
                board.lists[id: list.id] = list
                if item.checked != before.checked {
                    summary.append(
                        item.checked
                            ? String(localized: "checked \(item.title) in “\(list.title)”")
                            : String(localized: "unchecked \(item.title) in “\(list.title)”"))
                } else {
                    summary.append(String(localized: "edited \(Self.name(item)) in “\(list.title)”"))
                }
            }
            guard !summary.isEmpty else { return "Nothing to change." }
            say(Self.compact(summary).capitalizedFirst)
            return "Updated \(summary.count)."

        case "remove_items":
            var removed: [String: [String]] = [:]
            for key in args.texts("items") {
                guard let found = items[key], var list = board.lists[id: found.list], !list.personal,
                    let item = list.items[id: found.item]
                else { throw AgentError(text: "No item \(key). It may have been removed already.") }
                touch(list: list.id)
                list.items[id: item.id] = nil
                board.lists[id: list.id] = list
                removed[list.title, default: []].append(Self.name(item))
            }
            guard !removed.isEmpty else { return "Nothing to remove." }
            for (title, names) in removed.sorted(by: { $0.key < $1.key }) {
                say(String(localized: "Removed \(Self.names(names)) from “\(title)”"))
            }
            return "Removed."

        case "create_routine":
            let title = try args.required("title")
            var routine = Routine(title: title, room: try args.required("room"), owner: try person(args.text("owner")) ?? me)
            routine.interval = Self.clamp(args.int("interval_days"), 1...365) ?? 7
            routine.minutes = Self.clamp(args.int("minutes"), 5...240) ?? 10
            routine.alternating = args.flag("alternating") ?? false
            routine.started = .now
            if let days = try weekdays(args, "weekdays"), !days.isEmpty { routine.days = days }
            if let remind = try clock(args.text("remind")) { routine.remind = remind }
            if args.flag("refill") == true { routine.refill = true }
            routine.guide = Self.guide(args, from: nil)
            touch(routine: routine.id)
            board.routines.append(routine)
            if let days = routine.weekdays {
                say(String(localized: "Added routine “\(title)”: \(Self.spoken(days: days))") + (routine.remind.map { String(localized: " at \(Self.spoken(time: $0))") } ?? ""))
                return "Created \(ref(routine: routine.id))."
            }
            say(routine.interval == 1 ? String(localized: "Added routine “\(title)” every day") : String(localized: "Added routine “\(title)” every \(routine.interval) days"))
            return "Created \(ref(routine: routine.id))."

        case "update_routine":
            var routine = try findRoutine(args)
            let before = routine
            if let title = args.text("title"), !title.isEmpty { routine.title = title }
            if let room = args.text("room"), !room.isEmpty { routine.room = room }
            if let owner = try person(args.text("owner")), owner != routine.owner { (routine.owner, routine.helping) = (owner, nil) }
            if let days = Self.clamp(args.int("interval_days"), 1...365), args.texts("weekdays").isEmpty { (routine.interval, routine.days) = (days, nil) }
            if let days = try weekdays(args, "weekdays"), !days.isEmpty || !args.has("interval_days"), days != before.weekdays ?? [] {
                routine.days = days.isEmpty ? nil : days
            }
            if let remind = try clock(args.text("remind")) { routine.remind = remind }
            if let refill = args.flag("refill"), refill != (routine.refill == true) { routine.refill = refill ? true : nil }
            if let heavy = args.flag("heavy"), heavy != routine.isHeavy() { routine.heavy = heavy ? .now : nil }
            routine.guide = Self.guide(args, from: routine.guide)
            if let minutes = Self.clamp(args.int("minutes"), 5...240) { routine.minutes = minutes }
            if let alternating = args.flag("alternating") { routine.alternating = alternating }
            if let paused = args.flag("paused") { routine.pause(paused) }
            guard routine != before else { return "Nothing to change." }
            var changed: [String] = []
            if routine.title != before.title { changed.append(String(localized: "renamed")) }
            if routine.room != before.room { changed.append(String(localized: "room \(routine.room)")) }
            if routine.owner != before.owner { changed.append(String(localized: "\(routine.owner)’s turn next")) }
            if let days = routine.weekdays {
                if days != before.weekdays { changed.append(Self.spoken(days: days)) }
            } else if routine.interval != before.interval || before.weekdays != nil {
                changed.append(String(localized: "every \(routine.interval) days"))
            }
            if routine.remind != before.remind {
                changed.append(routine.remind.map { String(localized: "reminder at \(Self.spoken(time: $0))") } ?? String(localized: "no reminder"))
            }
            if routine.refill != before.refill { changed.append(routine.refill == true ? String(localized: "something that runs out") : String(localized: "an ordinary routine")) }
            if routine.heavy != before.heavy { changed.append(routine.heavy != nil ? String(localized: "heavy this week") : String(localized: "not heavy any more")) }
            if routine.guide != before.guide { changed.append(String(localized: "how it’s done")) }
            if routine.minutes != before.minutes { changed.append(String(localized: "\(routine.minutes) min")) }
            if routine.alternating != before.alternating { changed.append(routine.alternating ? String(localized: "alternates") : String(localized: "no alternating")) }
            if routine.paused != before.paused { changed.append(routine.paused ? String(localized: "paused") : String(localized: "resumed")) }
            touch(routine: routine.id)
            board.routines[id: routine.id] = routine
            say(String(localized: "Changed routine “\(routine.title)”: \(changed.joined(separator: ", "))"))
            return "Updated."

        case "finish_routine":
            let routine = try findRoutine(args)
            touch(routine: routine.id)
            store.finishRoutine(routine)
            let next = board.routines[id: routine.id]?.owner ?? routine.owner
            say(routine.alternating ? String(localized: "Marked “\(routine.title)” done, \(next)’s turn next") : String(localized: "Marked “\(routine.title)” done"))
            return "Done."

        case "delete_routine":
            let routine = try findRoutine(args)
            touch(routine: routine.id)
            board.routines[id: routine.id] = nil
            say(String(localized: "Deleted routine “\(routine.title)”"))
            return "Deleted."

        case "remember":
            let text = try args.required("text")
            var memory = Memory(text: text, source: "Ask Huushold · \(me)")
            memory.topic = topicName(args.text("topic"))
            memory.added = .now
            touch(memory: memory.id)
            board.memories.append(memory)
            say(String(localized: "Remembered: \(text)"))
            return "Saved as \(ref(memory: memory.id))."

        case "update_memory":
            let key = try args.required("memory")
            guard let id = memories[key], var memory = board.memories[id: id], !memory.personal else {
                throw AgentError(text: "No memory \(key).")
            }
            let before = memory
            if let text = args.text("text"), !text.isEmpty { memory.text = text }
            if let topic = topicName(args.text("topic")) { memory.topic = topic }
            guard memory != before else { return "Nothing to change." }
            touch(memory: id)
            board.memories[id: id] = memory
            say(memory.text != before.text ? String(localized: "Updated memory: \(memory.text)") : String(localized: "Filed “\(memory.text)” under \(memory.topic ?? "")"))
            return "Updated."

        case "forget":
            let key = try args.required("memory")
            guard let id = memories[key], let memory = board.memories[id: id], !memory.personal else {
                throw AgentError(text: "No memory \(key).")
            }
            touch(memory: id)
            board.memories[id: id] = nil
            say(String(localized: "Forgot: \(memory.text)"))
            return "Removed."

        case "save_date":
            let key = args.text("date") ?? ""
            let known = dates[key].flatMap { board.dates[id: $0] }.flatMap { $0.personal ? nil : $0 }
            if !key.isEmpty, known == nil { throw AgentError(text: "No date \(key).") }
            var item = known ?? KeyDate(title: "", day: "")
            let kind = args.text("kind").flatMap(KeyDate.Kind.init(rawValue:))
            if let kind, kind != item.kind || known == nil { (item.kind, item.lead, item.years) = (kind, kind.lead, kind.years) }
            if let title = args.text("title"), !title.isEmpty { item.title = title }
            if let day = args.text("day"), !day.isEmpty {
                guard Day.date(day) != nil else { throw AgentError(text: "Use YYYY-MM-DD for the day.") }
                item.day = day
            }
            if let years = args.int("every_years") { item.years = min(max(years, 0), 20) }
            if let days = args.int("days_before") { item.lead = min(max(days, 1), 365) }
            if let notes = args.text("notes") { item.notes = notes }
            guard !item.title.isEmpty, !item.day.isEmpty else { throw AgentError(text: "Give a title and a day.") }
            guard item != known else { return "Nothing to change." }
            touch(date: item.id)
            if known == nil { board.dates.append(item) } else { board.dates[id: item.id] = item }
            say(known == nil ? String(localized: "Saved the date “\(item.title)”") : String(localized: "Changed the date “\(item.title)”"))
            return "Saved as \(ref(date: item.id))."

        case "delete_date":
            let key = try args.required("date")
            guard let id = dates[key], let item = board.dates[id: id], !item.personal else { throw AgentError(text: "No date \(key).") }
            touch(date: id)
            board.dates[id: id] = nil
            say(String(localized: "Deleted the date “\(item.title)”"))
            return "Removed."

        case "save_links":
            let target = try args.required("to")
            let found = try args.texts("pages").map { key -> WebLink in
                if let page = pages[key] { return page }
                guard let link = WebLink(key) else { throw AgentError(text: "No page \(key).") }
                return link
            }
            guard !found.isEmpty else { throw AgentError(text: "Give at least one page.") }
            let title: String
            if let id = tasks[target], let task = board.tasks[id: id], !task.personal {
                touch(task: id)
                for link in found { board.save(link, task: id) }
                title = task.title
            } else {
                let list = try findList(target)
                touch(list: list.id)
                for link in found { board.save(link, list: list.id) }
                title = list.title
            }
            say(String(localized: "Saved \(Self.links(found)) to “\(title)”"))
            return "Saved."

        case "remove_links":
            let task = try findTask(args)
            let gone = args.texts("pages").compactMap { pages[$0] }.filter { task.links?.contains($0) == true }
            guard !gone.isEmpty else { throw AgentError(text: "None of those are saved on \(task.title).") }
            touch(task: task.id)
            for link in gone { board.removeLink(link.id, task: task.id) }
            say(String(localized: "Removed \(Self.links(gone)) from “\(task.title)”"))
            return "Removed."

        case "create_event":
            let draft = try event(args)
            let saved = try addEvent(draft)
            events.append(saved.id)
            say(String(localized: "Added “\(draft.title)” to the calendar \(saved.calendar): \(draft.summary)"))
            let added = DayEvent(
                id: saved.id, title: draft.title, start: draft.start, end: draft.end, allDay: draft.allDay,
                location: draft.location, calendar: saved.calendar)
            return "Added \(ref(event: added)) to the calendar “\(saved.calendar)”: \(draft.summary)."

        default:
            return try runHome(name, args)
        }
    }

    /// The tools for what the home keeps besides its tasks, notes and routines.
    private func runHome(_ name: String, _ args: Args) throws -> String {
        switch name {
        case "save_responsibility": return try saveDuty(args)
        case "save_message": return try saveLetter(args)
        case "update_laundry": return try updateLaundry(args)
        case "say_week": return try sayWeek(args)
        case "save_affair": return try saveAffair(args)
        case "save_person_fact": return try saveFact(args)
        case "delete_record": return try deleteRecord(args)
        default: throw AgentError(text: "Unknown tool \(name).")
        }
    }

    private func saveDuty(_ args: Args) throws -> String {
        let given: UUID?? = try dutyID(args.text("responsibility"))
        let known = given.flatMap { $0 }.flatMap { board.duties[id: $0] }
        if known == nil { _ = try args.required("title") }
        var next = known ?? Duty(title: "", owner: me)
        if let title = args.text("title"), !title.isEmpty { next.title = title }
        if let owner = try person(args.text("owner")) { next.owner = owner }
        if let icon = args.text("icon"), Self.dutyIcons.contains(icon) { next.icon = icon }
        if let about = args.text("about") { next.about = about }
        if args.has("pieces") { next.pieces = args.texts("pieces").filter { !$0.isEmpty } }
        if let know = args.text("know") { next.know = know }
        if let heavy = args.flag("heavy") { next.heavy = heavy }
        if let own = args.flag("own") { next.own = own }
        guard next != known else { return "Nothing to change." }
        touch(duty: next.id)
        board.duties[id: next.id] = next
        if known != nil {
            say(String(localized: "Changed the responsibility “\(next.title)”"))
        } else {
            say(next.owner == me ? String(localized: "Added the responsibility “\(next.title)”") : String(localized: "Added the responsibility “\(next.title)” for \(next.owner)"))
        }
        return "Saved as \(ref(duty: next.id))."
    }
    private static let dutyIcons: Set<String> = ["person", "house", "tshirt", "backpack", "bag", "gift", "heart", "car"]

    private func saveLetter(_ args: Args) throws -> String {
        let key = args.text("message") ?? ""
        let known = letters[key].flatMap { board.letters[id: $0] }
        if !key.isEmpty, known == nil { throw AgentError(text: "No message \(key). It may have been deleted.") }
        if known?.sent != nil { throw AgentError(text: "That message has been sent. Start a new one.") }
        var letter = known ?? Letter(by: me)
        if let to = args.text("to") { letter.to = to }
        if let about = args.text("about") { letter.about = about }
        if let duty = try dutyID(args.text("responsibility")) { letter.duty = duty }
        let said = Set(letter.ideas.map { $0.text.lowercased() })
        letter.ideas += args.texts("ideas").filter { !$0.isEmpty && !said.contains($0.lowercased()) }.map { Letter.Idea(who: me, text: $0) }
        if let text = args.text("text"), text != letter.text {
            if !letter.text.isEmpty {
                letter.old.append(Letter.Version(text: letter.text, who: letter.editedBy ?? letter.by, at: letter.editedAt ?? letter.created))
            }
            // A new text hasn't been read by the other one yet.
            (letter.text, letter.editedBy, letter.editedAt, letter.ok) = (text, me, Date(), nil)
        }
        if known == nil, letter.to.isEmpty, letter.about.isEmpty, letter.text.isEmpty, letter.ideas.isEmpty {
            throw AgentError(text: "Tell who it’s for or what it says.")
        }
        guard letter != known else { return "Nothing to change." }
        touch(letter: letter.id)
        if known == nil { board.letters.insert(letter, at: 0) } else { board.letters[id: letter.id] = letter }
        say(known == nil ? String(localized: "Started the message “\(letter.name)”") : String(localized: "Edited the message “\(letter.name)”"))
        return "Saved as \(ref(letter: letter.id)). It hasn’t been sent."
    }

    private func updateLaundry(_ args: Args) throws -> String {
        let owner = try person(args.text("owner"))
        let known = board.laundry
        guard var laundry = known ?? owner.map({ Laundry(owner: $0) }) else {
            throw AgentError(text: "The home’s laundry isn’t set up. Use a task for one turn, or give the owner who looks after the laundry from now on.")
        }
        var changed: [String] = []
        if let owner, known == nil || owner != laundry.owner {
            laundry.owner = owner
            changed.append(String(localized: "\(owner) looks after it"))
        }
        if let days = try weekdays(args, "days"), days != laundry.days {
            laundry.days = days
            changed.append(days.isEmpty ? String(localized: "no set days") : Self.spoken(days: days))
        }
        var stage: Laundry.Stage?
        if let text = args.text("stage"), !text.isEmpty {
            guard let found = Laundry.Stage(rawValue: text) else { throw AgentError(text: "Unknown stage \(text).") }
            stage = found
        }
        let ready = try clock(args.text("ready")).flatMap { $0 }
        if ready != nil, stage == nil { stage = .washing }
        if let stage, stage != laundry.stage || ready != nil {
            laundry.stage = stage
            switch stage {
            case .washing:
                laundry.ready = ready.flatMap { Self.next(time: $0) } ?? Date().addingTimeInterval(Double(laundry.minutes) * 60)
                laundry.hung = nil
                changed.append(String(localized: "machine done at \((laundry.ready ?? .now).formatted(.dateTime.hour().minute()))"))
            case .drying:
                (laundry.ready, laundry.hung) = (nil, Date())
                changed.append(String(localized: "drying"))
            case .none:
                (laundry.ready, laundry.hung) = (nil, nil)
                for index in laundry.steps.indices { laundry.steps[index].by = nil }
                changed.append(String(localized: "all put away"))
            }
        }
        let parts = try args.texts("parts").map { text -> Laundry.Step.Part in
            guard let part = Laundry.Step.Part(rawValue: text) else { throw AgentError(text: "Unknown part \(text).") }
            return part
        }
        let by = try person(args.text("by"))
        if parts.isEmpty, args.has("by") || args.has("help") { throw AgentError(text: "Give the parts it’s about.") }
        for part in parts {
            guard let index = laundry.steps.firstIndex(where: { $0.id == part }) else { continue }
            if args.has("by"), laundry.steps[index].by != by {
                laundry.steps[index].by = by
                changed.append("\(Self.partName(part)): \(by ?? String(localized: "nobody yet"))")
            }
            if let help = args.flag("help"), laundry.steps[index].welcome != help {
                laundry.steps[index].welcome = help
                changed.append(help ? String(localized: "help welcome: \(Self.partName(part))") : String(localized: "without help: \(Self.partName(part))"))
            }
        }
        guard !changed.isEmpty else { return "Nothing to change." }
        touchLaundry()
        board.laundry = laundry
        say(String(localized: "Laundry: \(changed.joined(separator: ", "))"))
        return "Updated. Laundry: " + describe(laundry)
    }

    /// The next time the clock shows this.
    private static func next(time minutes: Int) -> Date? {
        guard let today = Notice.moment(minutes, on: .now) else { return nil }
        return today > .now ? today : Notice.moment(minutes, on: .now, after: 1)
    }

    private func sayWeek(_ args: Args) throws -> String {
        // Every ref is checked first, so a wrong one changes nothing.
        func found(_ key: String) throws -> [AgentLog.Link] {
            var links: [AgentLog.Link] = []
            for ref in args.texts(key) {
                guard let record = link(for: ref), record.kind == .duty || record.kind == .routine, title(of: record) != nil else {
                    throw AgentError(text: "\(ref) isn’t a responsibility or a routine.")
                }
                links.append(record)
            }
            return links
        }
        let heavy = try found("heavy")
        let lighter = try found("lighter")
        var changed = false
        if let words = args.text("words") {
            let old = board.weekNote(by: me)
            var note = old ?? WeekNote(by: me)
            if words.isEmpty {
                if let old {
                    touch(week: old.id)
                    board.weekNotes[id: old.id] = nil
                    say(String(localized: "Removed what you said about this week"))
                    changed = true
                }
            } else if words != old?.words || note.at < Self.monday(of: .now) {
                touch(week: note.id)
                (note.words, note.at) = (words, .now)
                board.weekNotes[id: note.id] = note
                say(String(localized: "This week for \(me): \(words)"))
                changed = true
            }
        }
        for (link, on) in heavy.map({ ($0, true) }) + lighter.map({ ($0, false) }) {
            subject = nil
            if link.kind == .duty {
                guard let duty = board.duties[id: link.id], duty.heavy != on else { continue }
                touch(duty: link.id)
                board.duties[id: link.id]?.heavy = on
            } else {
                guard let routine = board.routines[id: link.id], routine.isHeavy() != on else { continue }
                touch(routine: link.id)
                board.routines[id: link.id]?.heavy = on ? .now : nil
            }
            let name = title(of: link) ?? ""
            say(on ? String(localized: "“\(name)” is heavy this week") : String(localized: "“\(name)” isn’t heavy any more"))
            changed = true
        }
        return changed ? "Saved." : "Nothing to change."
    }

    private func saveAffair(_ args: Args) throws -> String {
        let key = args.text("affair") ?? ""
        let known = affairs[key].flatMap { board.affairs[id: $0] }
        if !key.isEmpty, known == nil { throw AgentError(text: "No insurance, bill or contract \(key). It may have been deleted.") }
        let group = args.text("group").flatMap(Affair.Group.init(rawValue:))
        guard var affair = known ?? group.map({ Affair(group: $0, title: "", owner: me) }) else {
            throw AgentError(text: "Give the group: insurance, bill or contract.")
        }
        if let group { affair.group = group }
        if let title = args.text("title"), !title.isEmpty { affair.title = title }
        guard !affair.title.isEmpty else { throw AgentError(text: "title is required.") }
        if let owner = try person(args.text("owner")) { affair.owner = owner }
        if let company = args.text("company") { affair.company = company }
        if let price = args.number("price") { affair.price = price > 0 ? price : nil }
        if let yearly = args.flag("yearly") { affair.yearly = yearly }
        if let due = args.text("due") {
            guard due.isEmpty || Day.date(due) != nil else { throw AgentError(text: "Use YYYY-MM-DD for the day.") }
            affair.due = due.isEmpty ? nil : due
        }
        if let auto = args.flag("auto") { affair.auto = auto }
        if let notes = args.text("notes") { affair.notes = notes }
        guard affair != known else { return "Nothing to change." }
        touch(affair: affair.id)
        board.affairs[id: affair.id] = affair
        keepAffairDate(affair)
        say(known == nil ? String(localized: "Saved the details of “\(affair.title)”") : String(localized: "Changed the details of “\(affair.title)”"))
        return "Saved as \(ref(affair: affair.id))."
    }

    private func saveFact(_ args: Args) throws -> String {
        guard detailsAllowed else {
            let place = "Household › \(String(localized: "The home’s details"))", choice = String(localized: "The AI may use these")
            throw AgentError(text: "The home hasn’t allowed the AI to use people’s facts. Save it with remember instead, and tell the user it can be allowed in \(place) with “\(choice)”.")
        }
        let name = try args.required("person")
        let fact = try args.required("name")
        guard let value = args.text("value") else { throw AgentError(text: "value is required.") }
        let known = board.people.first { $0.name.lowercased() == name.lowercased() }
        var person = known ?? Person(name: name)
        let index = person.facts.firstIndex { $0.name.lowercased() == fact.lowercased() }
        if value.isEmpty {
            guard let index else { return "Nothing to change." }
            person.facts.remove(at: index)
        } else if let index {
            guard person.facts[index].value != value else { return "Nothing to change." }
            person.facts[index].value = value
        } else {
            person.facts.append(Person.Fact(name: fact, value: value))
        }
        touch(person: person.id)
        board.people[id: person.id] = person
        let shown = index.map { known?.facts[$0].name ?? fact } ?? fact
        say(value.isEmpty ? String(localized: "Removed from \(person.name)’s details: \(shown)") : String(localized: "Saved for \(person.name): \(shown) \(value)"))
        return "Saved."
    }

    private func deleteRecord(_ args: Args) throws -> String {
        let key = try args.required("ref")
        if let id = duties[key], let duty = board.duties[id: id] {
            touch(duty: id)
            board.duties[id: id] = nil
            say(String(localized: "Deleted the responsibility “\(duty.title)”"))
        } else if let id = letters[key], let letter = board.letters[id: id] {
            touch(letter: id)
            board.letters[id: id] = nil
            say(String(localized: "Deleted the message “\(letter.name)”"))
        } else if let id = affairs[key], let affair = board.affairs[id: id] {
            touch(affair: id)
            touch(date: id)
            board.affairs[id: id] = nil
            board.dates[id: id] = nil
            say(String(localized: "Deleted the details of “\(affair.title)”"))
        } else {
            throw AgentError(text: "No \(key) that can be deleted with this.")
        }
        return "Deleted."
    }

    // MARK: Formatting

    private static func item(_ args: Args) -> ListItem? {
        if let rows = args.rows("table"), !rows.isEmpty { return .table(NestTable(rows), section: args.text("section") ?? "") }
        guard let title = args.text("title"), !title.isEmpty else { return nil }
        if args.text("style") == "text" { return .text(String(title.prefix(20_000)), section: args.text("section") ?? "") }
        return ListItem(title: String(title.prefix(500)), section: args.text("section") ?? "", detail: args.text("detail") ?? "")
    }

    nonisolated static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }

    /// Short enough for one line in the chat.
    private static func name(_ item: ListItem) -> String {
        if item.table != nil { return String(localized: "a table") }
        return item.style == .text ? String(localized: "text") : item.title
    }

    private static func names(_ titles: [String]) -> String {
        if titles.count > 4 { return String(localized: "\(titles.count) items") }
        return titles.formatted(.list(type: .and))
    }

    private static func links(_ links: [WebLink]) -> String {
        links.count > 2 ? String(localized: "\(links.count) links") : names(links.map(\.title))
    }

    private static func compact(_ parts: [String]) -> String {
        parts.count > 4 ? String(localized: "\(parts.count) note items changed") : parts.formatted(.list(type: .and))
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
