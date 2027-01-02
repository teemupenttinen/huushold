import Foundation

/// What the AI, or this iPhone without one, does to a message.
enum LetterWork: String, CaseIterable {
    /// From the ideas.
    case write
    case warmer, shorter

    /// Without an AI. It joins the ideas, and adds or takes away the kind words, without touching what was written by hand.
    func local(_ letter: Letter, names: [String]) -> String {
        switch self {
        case .write: Self.joined(letter.ideas.map(\.text), names: names)
        case .warmer: Self.warmed(Self.plain(letter.text))
        case .shorter: Self.plain(letter.text)
        }
    }

    private static func joined(_ ideas: [String], names: [String]) -> String {
        let said = ideas.map(sentence).filter { !$0.isEmpty }.joined(separator: " ")
        let first = names.first ?? "", second = names.last ?? ""
        let signed = String(localized: "Best regards,\n\(first) and \(second)")
        return [String(localized: "Hi!"), said, signed].joined(separator: "\n\n")
    }

    private static func sentence(_ text: String) -> String {
        let text = text.trimmed.sentenceCased
        guard let last = text.last, !".!?".contains(last) else { return text }
        return text + "."
    }

    private static var opening: String { String(localized: "We hope your week has gone well.") }
    private static var closing: String { String(localized: "Thank you in advance!") }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: opening + " ", with: "").replacingOccurrences(of: "\n\n" + closing, with: "")
    }

    private static func warmed(_ text: String) -> String {
        var parts = text.components(separatedBy: "\n\n")
        guard parts.count > 1 else { return opening + " " + text + "\n\n" + closing }
        parts[1] = opening + " " + parts[1]
        // Before the names, when there are any.
        parts.insert(closing, at: parts.count > 2 ? parts.count - 1 : parts.count)
        return parts.joined(separator: "\n\n")
    }
}

/// A field being typed in, and what it was when last saved. One nobody has touched takes the other one’s changes
/// and is never saved over them.
struct TypedText: Equatable {
    var now: String
    private(set) var saved: String

    init(_ text: String) {
        now = text
        saved = text
    }

    var changed: Bool { now.trimmed != saved.trimmed }

    mutating func follow(_ text: String) {
        if !changed { self = TypedText(text) }
    }

    /// The new text, or nil when there is nothing to save.
    mutating func save() -> String? {
        guard changed else { return nil }
        saved = now
        return now.trimmed
    }
}

extension Letter {
    /// Nothing is in it yet, so it isn’t kept or listed.
    var isBlank: Bool { ideas.isEmpty && [to, about, text].allSatisfy { $0.trimmed.isEmpty } }

    /// Earlier texts beyond these are only in the history.
    static let keptVersions = 20

    /// `last` is what the same typing saved before, so one go at the text leaves one earlier version.
    /// When the other one has changed it meanwhile, theirs is kept too.
    mutating func edit(_ new: String, by name: String, at date: Date = .now, continuing last: String? = nil) {
        guard new != text else { return }
        if !text.trimmed.isEmpty, text != last {
            old.append(Version(text: text, who: editedBy ?? by, at: editedAt ?? created))
            old = Array(old.suffix(Self.keptVersions))
        }
        text = new
        editedBy = name
        editedAt = date
        // It was said of the text as it was.
        ok = nil
    }

    mutating func takeBack() {
        guard let last = old.popLast() else { return }
        text = last.text
        editedBy = last.who
        editedAt = last.at
        ok = nil
    }

    mutating func ask(_ name: String) {
        look = name
        ok = nil
    }

    mutating func approve(by name: String) {
        look = nil
        ok = name
    }

    mutating func markSent(by name: String, at date: Date = .now) {
        sent = date
        sentBy = name
        waiting = true
        look = nil
    }

    /// How it stands, for the list.
    func standing(me: String, partner: String, now: Date = .now) -> String {
        if let sent {
            guard waiting else { return String(localized: "Sent") }
            let days = Day.between(sent, now)
            if days < 1 { return String(localized: "Waiting for a reply") }
            return days == 1 ? String(localized: "Waiting for a reply, 1 day") : String(localized: "Waiting for a reply, \(days) days")
        }
        if let look { return look == me ? String(localized: "\(partner) asks you to look") : String(localized: "\(look) will look") }
        return text.trimmed.isEmpty ? String(localized: "Ideas") : String(localized: "Draft")
    }
}

extension NestStore {
    /// Also one just started, which isn’t on the board yet.
    func letter(_ id: UUID) -> Letter? { board.letters[id: id] ?? (newLetter?.id == id ? newLetter : nil) }

    /// Starts a message and opens its page. Without ideas it joins the board with the first thing written in it.
    func startLetter(to: String = "", about: String = "", duty: UUID? = nil, ideas: [String] = []) {
        path.append(.letter(makeLetter(to: to, about: about, duty: duty, ideas: ideas)))
    }

    /// For a page that isn’t under a tab, which opens it itself.
    func makeLetter(to: String = "", about: String = "", duty: UUID? = nil, ideas: [String] = []) -> UUID {
        var letter = Letter(to: to, about: about, duty: duty, by: me)
        letter.ideas = ideas.map(\.trimmed).filter { !$0.isEmpty }.map { Letter.Idea(who: me, text: $0) }
        if letter.ideas.isEmpty { newLetter = letter } else { board.letters.insert(letter, at: 0) }
        return letter.id
    }

    /// The message about this task that hasn’t gone yet, or a new one.
    func letter(about task: NestTask) -> UUID {
        let open = board.letters.first { $0.sent == nil && $0.duty == task.duty && $0.about == task.title }
        return open?.id ?? makeLetter(about: task.title, duty: task.duty)
    }

    /// Changes the message as it is now, so what the other one changed elsewhere in it stays.
    func changeLetter(_ id: UUID, _ change: (inout Letter) -> Void) {
        if var letter = board.letters[id: id] {
            change(&letter)
            if letter != board.letters[id: id] { board.letters[id: id] = letter }
        } else if var letter = newLetter, letter.id == id {
            let before = letter
            change(&letter)
            guard letter != before else { return }
            if letter.isBlank {
                newLetter = letter
            } else {
                board.letters.insert(letter, at: 0)
                newLetter = nil
            }
        }
    }

    /// One left with nothing in it isn’t kept.
    func leaveLetter(_ id: UUID) {
        if board.letters[id: id]?.isBlank == true { board.letters[id: id] = nil }
    }

    func deleteLetter(_ id: UUID) {
        board.letters[id: id] = nil
        if newLetter?.id == id { newLetter = nil }
    }
}
