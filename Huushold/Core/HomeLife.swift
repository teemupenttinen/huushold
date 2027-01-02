import Foundation

// What a home keeps besides its tasks, notes and routines. Each kind syncs as its own record (see `BoardCodec.Piece`).
// A field added later must be optional, so records saved before it still load.

/// How much the other one is asked in on a task.
enum HelpWish: String, Codable, CaseIterable { case show, ask, own }

/// A responsibility one of the two keeps, such as the child's clothes. The other one sees what's open in it.
struct Duty: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    /// An SF Symbol.
    var icon = "person"
    var owner: String
    /// What it includes.
    var about = ""
    /// What would help, as small things to take.
    var pieces: [String] = []
    /// Contacts, sizes, habits.
    var know = ""
    var heavy = false
    /// Its owner needs no help with it.
    var own = false
    var created = Date()
}

/// What one of the two said about this week. Each has one of their own.
struct WeekNote: Identifiable, Codable, Hashable {
    var id = UUID()
    var by: String
    var words = ""
    var at = Date()
}

/// With what and how a routine is done.
struct Guide: Codable, Hashable {
    /// What to take out first.
    var take: [String] = []
    var steps: [GuideStep] = []
    /// What a child can do.
    var kid = ""
    var own = ""
}
struct GuideStep: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var how = ""
    /// Also done when there are only five minutes.
    var quick = false
}

/// A message to somebody outside the home, written together.
struct Letter: Identifiable, Codable, Hashable {
    struct Idea: Identifiable, Codable, Hashable {
        var id = UUID()
        var who: String
        var text: String
    }
    struct Version: Identifiable, Codable, Hashable {
        var id = UUID()
        var text: String
        var who: String
        var at: Date
    }
    var id = UUID()
    var to = ""
    var about = ""
    var duty: UUID? = nil
    var by: String
    var ideas: [Idea] = []
    var text = ""
    var editedBy: String? = nil
    var editedAt: Date? = nil
    /// Who is asked to read it before it goes.
    var look: String? = nil
    /// Who read it and said it's fine.
    var ok: String? = nil
    var sent: Date? = nil
    var sentBy: String? = nil
    /// Sent, and a reply is expected.
    var waiting = false
    /// Earlier texts, oldest first.
    var old: [Version] = []
    var created = Date()
}

/// One looks after the laundry, and the other is asked in at the right moment. A home has one of these.
struct Laundry: Codable, Hashable {
    enum Stage: String, Codable { case none, washing, drying }
    struct Step: Identifiable, Codable, Hashable {
        enum Part: String, Codable, CaseIterable { case wash, hang, fold, away }
        var id: Part
        var welcome = true
        /// Who takes it this time.
        var by: String? = nil
    }
    var owner: String
    /// Monday 0 to Sunday 6.
    var days: [Int] = []
    var stage = Stage.none
    /// When the machine is done.
    var ready: Date? = nil
    /// How long a wash takes, in minutes, for the next one.
    var minutes = 120
    /// When it was hung up.
    var hung: Date? = nil
    /// How long it dries, in hours.
    var dries = 24
    var steps = Step.Part.allCases.map { Step(id: $0, welcome: $0 != .wash) }
}

/// Insurance, a bill or a contract. When it ends or renews, a `KeyDate` with the same id brings it up in time.
struct Affair: Identifiable, Codable, Hashable {
    enum Group: String, Codable, CaseIterable, Identifiable {
        case insurance, bill, contract
        var id: String { rawValue }
    }
    var id = UUID()
    var group: Group
    var title: String
    var company = ""
    var price: Double? = nil
    /// The price is for a year, not for a month.
    var yearly = false
    /// "2027-03-01", like `KeyDate.day`.
    var due: String? = nil
    var owner: String
    /// Paid automatically.
    var auto = false
    var notes = ""
    var added = Date()
}

/// Facts about one of the home's people, such as sizes and allergies.
struct Person: Identifiable, Codable, Hashable {
    struct Fact: Identifiable, Codable, Hashable {
        var id = UUID()
        var name: String
        var value = ""
    }
    var id = UUID()
    var name: String
    var facts: [Fact] = []
    var added = Date()
}

/// What's kept of a week once it's over. The week itself is counted from what was done.
struct WeekRecord: Identifiable, Codable, Hashable {
    /// Its Monday, as in `Day.text`, so both phones write the same record.
    var id: String
    /// The days something got done, Monday 0 to Sunday 6.
    var lit: [Int] = []
    /// What the two chose to remember of it.
    var moment = ""
    /// Ids of done things somebody was thanked for.
    var thanks: [String] = []
}

/// Choices for the whole home that aren't about a person. A home has one of these. It's left out of the history.
struct HomeSetup: Codable, Hashable {
    /// The phone on the wall. It's nobody: it can't be given tasks, and a tick on it asks who did it.
    struct Display: Codable, Hashable {
        enum Stage: String, Codable { case invited, on }
        var stage = Stage.invited
        /// Shown on it.
        var events = true
        var doing = true
        var waiting = true
        var cleaning = true
        /// Responsibilities that aren't shown on it.
        var hidden: [UUID] = []
        /// Darker at night.
        var dim = true
    }
    /// The computer at home where Claude answers.
    struct Bridge: Codable, Hashable {
        var name: String
        /// "http://huushold.local:8787/v1"
        var address: String
        /// What the computer asks for, so only this home's devices can use it.
        var token: String
        var added = Date()
    }
    /// The AI may read prices, companies and people's facts.
    var detailsToAI = false
    var display: Display? = nil
    var bridge: Bridge? = nil
}

extension Letter {
    /// What it's called where only a short text fits.
    var name: String { [about, to].map(\.trimmed).first { !$0.isEmpty } ?? String(localized: "New message") }
}

extension Board {
    /// The one for this person's own words, if they've said any.
    func weekNote(by name: String) -> WeekNote? { weekNotes.filter { $0.by == name }.max { $0.at < $1.at } }
    func duty(of task: NestTask) -> Duty? { task.duty.flatMap { duties[id: $0] } }
}
