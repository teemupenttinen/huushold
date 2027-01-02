import CryptoKit
import EventKit
import SwiftUI

/// An event from one of the calendars chosen on this iPhone, as Home shows it.
struct DayEvent: Identifiable, Hashable {
    /// The event and its start, since every occurrence of a repeating event shares one identifier.
    var id: String
    var eventID: String?
    var title: String
    var start: Date
    var end: Date
    var allDay = false
    var location = ""
    /// Everyone invited, by name.
    var guests: [String] = []
    /// The household members among them.
    var members: [String] = []
    var calendar = ""
    var color = Color.violet
    var alert: TimeInterval?
    var notes = ""
    /// The calendar's own name for the event, the same on every phone that has it. A repeating event's
    /// occurrences each have their own.
    var uid: String?

    /// What Huushold's comments on this event are filed under. The title and start are a second way to
    /// find it, for calendars that name the same event differently on each phone.
    var commentKeys: [String] {
        [uid, "\(title.trimmed.lowercased())|\(Int(start.timeIntervalSince1970))"].compactMap { $0 }.map { text in
            SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        }
    }

    var timeRange: String {
        allDay ? String(localized: "All day") : String(localized: "\(start.formatted(.dateTime.hour().minute())) – \(end.formatted(.dateTime.hour().minute()))")
    }
}

/// Reads events from the calendars the person picked. The choice stays on this
/// iPhone: calendars belong to the person, not the shared household.
@MainActor @Observable
final class CalendarFeed {
    static let shared = CalendarFeed()

    let store = EKEventStore()
    private(set) var status = EKEventStore.authorizationStatus(for: .event)
    /// Bumped when the calendar database changes, so views read events again.
    private(set) var revision = 0
    var selected: Set<String> {
        didSet { UserDefaults.standard.set(Array(selected), forKey: "calendar.selected") }
    }

    var canRead: Bool { status == .fullAccess }
    var denied: Bool { status == .denied || status == .restricted || status == .writeOnly }

    private init() {
        selected = Set(UserDefaults.standard.stringArray(forKey: "calendar.selected") ?? [])
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { CalendarFeed.shared.revision += 1 }
        }
    }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        status = EKEventStore.authorizationStatus(for: .event)
        store.reset()
        revision += 1
    }

    /// The calendars that can be picked, grouped by account.
    var calendars: [(source: String, calendars: [EKCalendar])] {
        _ = revision
        guard canRead else { return [] }
        let all = store.calendars(for: .event)
        return Dictionary(grouping: all) { $0.source.title }
            .map { ($0.key, $0.value.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    /// The first chosen calendar that takes new events, for Add event.
    var calendarForNewEvents: EKCalendar? {
        guard canRead else { return nil }
        return store.calendars(for: .event).first { selected.contains($0.calendarIdentifier) && $0.allowsContentModifications }
    }

    /// Whether Home should show events: real ones once a calendar is picked,
    /// or the sample household's own.
    func isSetUp(sample: Bool) -> Bool { sample && selected.isEmpty || canRead && !selected.isEmpty }

    func events(from start: Date, to end: Date, members: [String], sample: Bool) -> [DayEvent] {
        _ = revision
        if sample && selected.isEmpty { return Self.samples.filter { $0.end > start && $0.start < end } }
        guard canRead else { return [] }
        let chosen = store.calendars(for: .event).filter { selected.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: chosen)
        return store.events(matching: predicate)
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .map { Self.event($0, members: members) }
    }

    func today(members: [String], sample: Bool) -> [DayEvent] {
        let day = Calendar.current.startOfDay(for: .now)
        return events(from: day, to: Calendar.current.date(byAdding: .day, value: 1, to: day)!, members: members, sample: sample)
    }

    /// Only a local occurrence can open its discussion. Reply links carry the start to the
    /// same whole second as the fallback comment key, but no local calendar identifier.
    func occurrence(matching event: DayEvent, members: [String], sample: Bool) -> DayEvent? {
        guard event.start > .distantPast, event.start < .distantFuture else { return nil }
        let start = event.start.timeIntervalSince1970.rounded(.towardZero)
        let matches = events(
            from: event.start.addingTimeInterval(-1), to: event.start.addingTimeInterval(1),
            members: members, sample: sample)
        return matches.first { candidate in
            guard candidate.start.timeIntervalSince1970.rounded(.towardZero) == start else { return false }
            if let id = event.eventID { return candidate.eventID == id }
            return candidate.allDay == event.allDay && candidate.title.trimmed.lowercased() == event.title.trimmed.lowercased()
        }
    }

    /// Event discussions stay in Huushold. Ask can only read the calendar details here.
    func notes(members: [String], sample: Bool, ref: (DayEvent) -> String) -> String? {
        guard isSetUp(sample: sample) else { return nil }
        let day = Calendar.current.startOfDay(for: .now)
        let week = events(from: day, to: Calendar.current.date(byAdding: .day, value: 7, to: day)!, members: members, sample: sample)
        var lines = ["Calendar for the next 7 days (create_event adds new ones; you can't change or delete these):"]
        if week.isEmpty { lines.append("(no events)") }
        for event in week.prefix(80) {
            var line = "\(ref(event)) \(event.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) \(event.timeRange) \(event.title)"
            if !event.location.isEmpty { line += " · at \(event.location)" }
            if !event.guests.isEmpty { line += " · with \(event.guests.joined(separator: ", "))" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    private static func event(_ event: EKEvent, members: [String]) -> DayEvent {
        let guests = (event.attendees ?? []).compactMap(\.name).filter { !$0.trimmed.isEmpty }
        let matched = members.filter { member in
            guests.contains { $0.localizedCaseInsensitiveContains(member) }
        }
        let repeats = event.hasRecurrenceRules || event.isDetached
        let uid = event.calendarItemExternalIdentifier.map { name in
            // The original date stays when one occurrence is moved.
            repeats ? "\(name)|\(Int((event.occurrenceDate ?? event.startDate).timeIntervalSince1970))" : name
        }
        return DayEvent(
            id: "\(event.eventIdentifier ?? UUID().uuidString)|\(event.startDate.timeIntervalSinceReferenceDate)",
            eventID: event.eventIdentifier, title: event.title ?? "Event", start: event.startDate, end: event.endDate,
            allDay: event.isAllDay, location: event.location ?? "", guests: guests, members: matched,
            calendar: event.calendar.title, color: Color(cgColor: event.calendar.cgColor),
            alert: event.alarms?.first?.relativeOffset, notes: event.notes ?? "", uid: uid)
    }

    /// The sample household's day, until a real calendar is picked.
    static var samples: [DayEvent] {
        let day = Calendar.current.startOfDay(for: .now)
        func at(_ hour: Int, _ minute: Int, in days: Int = 0) -> Date {
            Calendar.current.date(byAdding: .day, value: days, to: day)!.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
        }
        return [
            DayEvent(
                id: "sample-swimming", title: String(localized: "Ella’s swimming lesson"), start: at(17, 30, in: -2), end: at(18, 15, in: -2),
                location: String(localized: "Yrjönkatu swimming hall"), guests: ["Mikko"], members: ["Mikko"], calendar: "Huushold"),
            DayEvent(
                id: "sample-dinner", title: String(localized: "Dinner at Liisa’s"), start: at(18, 30, in: 2), end: at(21, 0, in: 2),
                location: String(localized: "Kallio"), guests: ["Anna", "Mikko"], members: ["Anna", "Mikko"], calendar: "Huushold"),
            DayEvent(
                id: "sample-cottage", title: String(localized: "Cottage weekend"), start: at(0, 0, in: 4), end: at(0, 0, in: 6), allDay: true,
                location: String(localized: "Sysmä"), guests: ["Anna", "Mikko"], members: ["Anna", "Mikko"], calendar: "Huushold"),
            DayEvent(
                id: "sample-parents", title: String(localized: "Parents’ evening"), start: at(18, 0, in: 9), end: at(19, 0, in: 9),
                location: String(localized: "Daycare"), guests: ["Anna"], members: ["Anna"], calendar: "Huushold"),
            DayEvent(
                id: "sample-dentist", title: String(localized: "Dentist"), start: at(10, 30), end: at(11, 0), location: String(localized: "Töölö dental clinic"),
                guests: ["Anna"], members: ["Anna"], calendar: "Huushold", alert: -3600),
            DayEvent(
                id: "sample-concert", title: String(localized: "Ella’s winter concert"), start: at(17, 0), end: at(18, 0),
                location: String(localized: "School hall"), guests: ["Anna", "Mikko"], members: ["Anna", "Mikko"], calendar: "Huushold",
                alert: -1800, notes: String(localized: "Bring: indoor shoes")),
        ]
    }
}
