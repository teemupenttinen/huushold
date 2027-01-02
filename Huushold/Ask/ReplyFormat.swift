import SwiftUI

/// Links to things in Huushold inside a chat reply, written as `[Title](huushold://task/<id>)`.
/// An event carries its own details, since it lives in the calendar of the phone that asked.
enum ReplyLink: Equatable {
    case record(AgentLog.Link)
    case event(DayEvent)

    private static let day: String = "event"

    static func markdown(_ title: String, _ link: AgentLog.Link) -> String {
        "[\(escaped(title))](huushold://\(link.kind.rawValue)/\(link.id.uuidString))"
    }

    static func markdown(_ event: DayEvent) -> String {
        var parts = URLComponents()
        parts.scheme = "huushold"
        parts.host = day
        parts.queryItems = [
            URLQueryItem(name: "title", value: event.title),
            URLQueryItem(name: "start", value: String(Int(event.start.timeIntervalSince1970))),
            URLQueryItem(name: "end", value: String(Int(event.end.timeIntervalSince1970))),
            URLQueryItem(name: "allDay", value: event.allDay ? "1" : "0"),
            URLQueryItem(name: "place", value: event.location),
        ] + event.members.map { URLQueryItem(name: "who", value: $0) }
        // Parentheses would end the link early.
        let url = (parts.string ?? "").replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
        return "[\(escaped(event.title))](\(url))"
    }

    init?(_ url: URL) {
        // The kind and the ID make it one of ours. The scheme may differ in chats saved by an earlier version.
        guard let scheme = url.scheme, !["http", "https"].contains(scheme), let host = url.host() else { return nil }
        if host == Self.day {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
            guard let start = TimeInterval(value("start")), let end = TimeInterval(value("end")) else { return nil }
            self = .event(
                DayEvent(
                    id: url.absoluteString, title: value("title"), start: Date(timeIntervalSince1970: start),
                    end: Date(timeIntervalSince1970: end), allDay: value("allDay") == "1", location: value("place"),
                    members: items.filter { $0.name == "who" }.compactMap(\.value)))
        } else {
            guard let kind = AgentLog.Change.Kind(rawValue: host), let id = UUID(uuidString: url.lastPathComponent) else { return nil }
            self = .record(AgentLog.Link(kind: kind, id: id))
        }
    }

    static func escaped(_ title: String) -> String {
        title.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"([\\\[\]*_`~<])"#, with: #"\\$1"#, options: .regularExpression)
    }
}

/// A reply split into what the chat draws: rows for Huushold's own things, and simple text formatting.
enum ReplyBlock: Equatable {
    case text(String)
    case heading(String)
    case bullet(String, marker: String)
    case card(ReplyLink, title: String)
    case web(WebLink)
    case table([[String]])

    static func parse(_ reply: String) -> [ReplyBlock] {
        var blocks: [ReplyBlock] = []
        var plain: [String] = []
        var rows: [[String]] = []
        func flush() {
            if !plain.isEmpty { blocks.append(.text(plain.joined(separator: "\n"))) }
            if !rows.isEmpty { blocks.append(.table(rows)) }
            plain = []
            rows = []
        }
        for raw in reply.components(separatedBy: .newlines) {
            let line = raw.trimmed
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("|"), line.dropFirst().contains("|") {
                if !plain.isEmpty { flush() }
                let cells = line.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|").map(\.trimmed)
                // The line of dashes under a header only separates.
                if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { rows.append(cells) }
            } else if let match = line.wholeMatch(of: /#{1,6}\s+(.+)/) {
                flush()
                blocks.append(.heading(String(match.1).replacingOccurrences(of: "**", with: "")))
            } else {
                let item = line.wholeMatch(of: /([-*•]|\d{1,3}[.)])\s+(.+)/)
                let body = item.map { String($0.2) } ?? line
                if let card = card(body) {
                    flush()
                    blocks.append(card)
                } else if let link = WebLink(line: body) {
                    flush()
                    blocks.append(.web(link))
                } else if let item {
                    flush()
                    let marker = String(item.1)
                    blocks.append(.bullet(body, marker: marker.first!.isNumber ? marker : "•"))
                } else {
                    if !rows.isEmpty { flush() }
                    plain.append(line)
                }
            }
        }
        flush()
        return blocks
    }

    private static func card(_ line: String) -> ReplyBlock? {
        guard let match = line.wholeMatch(of: /\[((?:\\.|[^\]\\])+)\]\((\w+:\/\/[^)\s]+)\)[.,;]?/),
            let url = URL(string: String(match.2)), let link = ReplyLink(url)
        else { return nil }
        return .card(link, title: String(match.1).replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression))
    }
}

extension String {
    /// A reply as plain words, for previews and for the assistant's own context.
    var withoutReplyLinks: String {
        replacingOccurrences(of: #"\[((?:\\.|[^\]\\])+)\]\(\w+://[^)\s]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^#{1,6}\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
    }
}

extension String {
    /// For Copy: plain words, with the addresses of web pages kept.
    var copyableReply: String {
        components(separatedBy: "\n").map { line in
            guard let link = WebLink(line: line.trimmed) else {
                return line.replacingOccurrences(
                    of: #"\[((?:\\.|[^\]\\])+)\]\((https?://[^)\s]+)\)"#, with: "$1 ($2)", options: .regularExpression
                ).withoutReplyLinks
            }
            return [link.title, link.price, link.detail, link.note, link.id].filter { !$0.isEmpty }.joined(separator: "\n")
        }.joined(separator: "\n")
    }
}

/// Huushold's reply in the chat. Tasks, notes, events and the rest are rows you can open.
struct ReplyText: View {
    @Environment(NestStore.self) private var store
    let text: String
    /// The message it's from, for saving and turning down web cards.
    var line: ChatLine? = nil
    @Environment(\.openLink) private var openLink
    @State private var turnedDown: String?

    var body: some View {
        let blocks = ReplyBlock.parse(text)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case .text(let text): inline(text)
                case .heading(let text):
                    inline(text, .nest(14, .medium)).foregroundStyle(Color.muted).padding(.top, index == 0 ? 0 : 10)
                        .accessibilityAddTraits(.isHeader)
                case .bullet(let text, let marker):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(marker).font(.nest(16, .regular)).foregroundStyle(Color.muted)
                        inline(text)
                    }
                case .card(let link, let title):
                    // Under a heading such as a day, the row doesn't repeat the date.
                    let grouped = blocks[..<index].contains { if case .heading = $0 { true } else { false } }
                    ReplyCard(link: link, title: title, showsDay: !grouped)
                case .table(let rows): table(rows)
                case .web(let link): web(link)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(Color.violet)
        .environment(\.openURL, OpenURLAction { url in
            guard let link = ReplyLink(url) else { return .systemAction }
            openLink?(link)
            return .handled
        })
    }

    @ViewBuilder private func web(_ link: WebLink) -> some View {
        if line?.hidden?.contains(where: { $0.id == link.id }) != true {
            WebCard(link: link) {
                if let line, let chat = store.board.thread(of: line) {
                    SaveLinkButton(link: link, chat: chat)
                    Menu {
                        LinkMenuItems(link: link)
                        Button("Not this one", systemImage: "hand.thumbsdown", role: .destructive) {
                            withAnimation {
                                store.board.messages[id: line.id]?.hidden = (line.hidden ?? []) + [link]
                                turnedDown = link.id
                            }
                        }
                    } label: { CardIcon("ellipsis") }
                    .accessibilityLabel("Options for \(link.title)").accessibilityIdentifier("web.options")
                }
            }.padding(.vertical, 2)
        } else if turnedDown == link.id, let line {
            HStack {
                Text("Won’t suggest it again").foregroundStyle(Color.muted)
                Spacer()
                Button("Undo") {
                    withAnimation { store.board.messages[id: line.id]?.hidden?.removeAll { $0.id == link.id } }
                    turnedDown = nil
                }.foregroundStyle(Color.violet).accessibilityIdentifier("web.undo")
            }.font(.nest(14, .semibold)).frame(minHeight: 40)
        }
    }

    private func inline(_ text: String, _ font: Font = .nest(16, .regular)) -> some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: text, options: options)) ?? AttributedString(text))
            .font(font).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    private func table(_ rows: [[String]]) -> some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 9) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            inline(cell, .nest(14, index == 0 ? .medium : .regular))
                                .foregroundStyle(index == 0 ? Color.muted : Color.ink)
                        }
                    }
                    if index + 1 < rows.count { Divider().overlay(Color.hairline) }
                }
            }.padding(.vertical, 6)
        }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

/// One thing from Huushold in a reply, as it is now. Tapping opens it.
private struct ReplyCard: View {
    @Environment(NestStore.self) private var store
    @Environment(\.openLink) private var openLink
    let link: ReplyLink
    let title: String
    let showsDay: Bool

    var body: some View {
        switch link {
        case .event(let event):
            Button { openLink?(link) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if showsDay {
                        Text(event.start.formatted(.dateTime.weekday(.wide).day().month(.wide)).sentenceCased)
                            .font(.nest(13, .medium)).foregroundStyle(Color.muted).padding(.top, 4)
                    }
                    // A shared card can reach a partner who doesn't have the event on their calendar.
                    let local = store.board.eventComments.isEmpty ? nil : store.current(event)
                    EventRow(event: event, comments: local.map { store.board.comments(on: $0).count } ?? 0)
                }
            }.buttonStyle(.plain).accessibilityIdentifier("reply.event")
        case .record(let record):
            switch record.kind {
            case .task:
                if let task = store.board.tasks[id: record.id], !task.personal {
                    let done = task.completed != nil
                    HStack(spacing: 14) {
                        TickButton(done, label: done ? "Reopen \(task.title)" : "Complete \(task.title)") {
                            if done { store.reopen(task.id) } else { store.complete(task) }
                        }
                        open {
                            RowText(title: task.title, detail: detail(task), owner: task.doer, done: done)
                        }
                    }
                } else { gone }
            case .list:
                if let list = store.board.lists[id: record.id], !list.personal {
                    open {
                        LibraryRow(title: list.title, subtitle: list.listSubtitle, icon: list.kindIcon)
                    }
                } else { gone }
            case .routine:
                if let routine = store.board.routines[id: record.id] {
                    row(
                        "arrow.trianglehead.2.clockwise", routine.title,
                        "\(routine.room) · \(routine.minutes) min\(routine.due ? String(localized: " · due") : "")", routine.owner)
                } else { gone }
            case .area: gone
            case .memory:
                if let memory = store.board.memories[id: record.id], !memory.personal {
                    row("brain.head.profile", memory.text, memory.topic ?? "", nil)
                } else { gone }
            case .date:
                if let item = store.board.dates[id: record.id], !item.personal {
                    row(item.kind.icon, item.title, (item.next() ?? item.date).formatted(date: .abbreviated, time: .omitted), nil)
                } else { gone }
            case .duty:
                if let duty = store.board.duties[id: record.id] { row(duty.icon, duty.title, duty.about, duty.owner) } else { gone }
            case .letter:
                if let letter = store.board.letters[id: record.id] { row("bubble.left", letter.name, letter.to, nil) } else { gone }
            case .affair:
                if let affair = store.board.affairs[id: record.id] { row("doc.plaintext", affair.title, affair.company, affair.owner) } else { gone }
            case .person:
                if let person = store.board.people[id: record.id] { row("person.text.rectangle", person.name, String(localized: "The home’s details"), nil) } else { gone }
            case .weekNote:
                if let note = store.board.weekNotes[id: record.id] { row("heart", note.words, String(localized: "This week"), note.by) } else { gone }
            case .laundry:
                if let laundry = store.board.laundry { row("tshirt", String(localized: "Laundry"), "", laundry.owner) } else { gone }
            }
        }
    }

    private var gone: some View {
        Text(title).font(.nest(16, .regular)).strikethrough().foregroundStyle(Color.muted)
            .accessibilityLabel("\(title), deleted")
    }

    private func detail(_ task: NestTask) -> String {
        var due = ""
        if let date = task.due {
            due = TaskRow.day(date)
            if date != Calendar.current.startOfDay(for: date) { due += " " + date.formatted(.dateTime.hour().minute()) }
        }
        return due
    }

    private func row(_ icon: String, _ title: String, _ detail: String, _ owner: String?) -> some View {
        open {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Color.muted).frame(width: 22)
                RowText(title: title, detail: detail, owner: owner)
            }
        }
    }

    private func open<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        Button { openLink?(link) } label: { label() }.buttonStyle(.plain).accessibilityHint("Opens it")
            .accessibilityIdentifier("reply.row")
    }
}

/// Keeps a found page: on the chat's own task or note with one tap, elsewhere from a menu.
private struct SaveLinkButton: View {
    @Environment(NestStore.self) private var store
    let link: WebLink
    let chat: ChatThread

    private var home: (saved: Bool, toggle: () -> Void)? {
        if let id = chat.task, let task = store.board.tasks[id: id], !task.personal {
            let saved = task.links?.contains { $0.id == link.id } == true
            return (saved, { saved ? store.board.removeLink(link.id, task: id) : store.board.save(link, task: id) })
        }
        if let id = chat.list, let list = store.board.lists[id: id], !list.personal {
            let saved = list.items.contains { $0.link?.id == link.id }
            return (saved, {
                if saved {
                    store.board.lists[id: id]?.items.removeAll { $0.link?.id == link.id }
                } else {
                    store.board.save(link, list: id)
                }
            })
        }
        return nil
    }

    var body: some View {
        if let home {
            Button(action: home.toggle) { CardIcon(home.saved ? "bookmark.fill" : "bookmark") }
                .foregroundStyle(home.saved ? Color.violet : Color.muted).buttonStyle(.plain)
                .accessibilityLabel(home.saved ? "Saved. Remove \(link.title)" : "Save \(link.title)")
                .accessibilityIdentifier("web.save")
                .sensoryFeedback(.selection, trigger: home.saved)
        } else {
            Menu {
                Menu("Save to a task", systemImage: "checkmark.circle") {
                    ForEach(store.board.tasks.filter { $0.completed == nil && !$0.personal }) { task in
                        Button(task.title) { store.board.save(link, task: task.id) }
                    }
                }
                Menu("Save to a note", systemImage: "note.text") {
                    ForEach(store.board.openLists.filter { !$0.personal }) { list in
                        Button(list.title, systemImage: list.kindIcon) { store.board.save(link, list: list.id) }
                    }
                }
            } label: { CardIcon(savedAnywhere ? "bookmark.fill" : "bookmark") }
                .foregroundStyle(savedAnywhere ? Color.violet : Color.muted)
                .accessibilityLabel("Save \(link.title)").accessibilityIdentifier("web.save")
        }
    }

    private var savedAnywhere: Bool {
        store.board.tasks.contains { !$0.personal && $0.links?.contains { $0.id == link.id } == true }
            || store.board.lists.contains { !$0.personal && $0.items.contains { $0.link?.id == link.id } }
    }
}

extension Board {
    /// Saves a page once. Saving it again brings its price and details up to date.
    mutating func save(_ link: WebLink, task id: UUID) {
        guard tasks[id: id]?.personal == false else { return }
        var links = tasks[id: id]?.links ?? []
        if let index = links.firstIndex(where: { $0.id == link.id }) { links[index] = link } else { links.append(link) }
        tasks[id: id]?.links = links
    }

    mutating func save(_ link: WebLink, list id: UUID) {
        guard var list = lists[id: id], !list.personal else { return }
        if let index = list.items.firstIndex(where: { $0.link?.id == link.id }) {
            list.items[index].title = link.title
            list.items[index].link = link
        } else {
            list.items.append(.link(link, section: list.allHeadings.last ?? ""))
        }
        lists[id: id] = list
    }

    mutating func removeLink(_ link: String, task id: UUID) {
        guard tasks[id: id]?.personal == false else { return }
        tasks[id: id]?.links?.removeAll { $0.id == link }
        if tasks[id: id]?.links?.isEmpty == true { tasks[id: id]?.links = nil }
    }
}
