import EventKit
import Foundation

/// A calendar event the person asked Huushold to add.
struct EventDraft: Equatable {
    enum Repeat: String, CaseIterable {
        case none, daily, weekly, monthly, yearly

        fileprivate var frequency: EKRecurrenceFrequency? {
            switch self {
            case .none: nil
            case .daily: .daily
            case .weekly: .weekly
            case .monthly: .monthly
            case .yearly: .yearly
            }
        }
        fileprivate func words(every: Int) -> String {
            switch self {
            case .none: ""
            case .daily: every > 1 ? String(localized: ", every \(every) days") : String(localized: ", every day")
            case .weekly: every > 1 ? String(localized: ", every \(every) weeks") : String(localized: ", every week")
            case .monthly: every > 1 ? String(localized: ", every \(every) months") : String(localized: ", every month")
            case .yearly: every > 1 ? String(localized: ", every \(every) years") : String(localized: ", every year")
            }
        }
    }

    var title: String
    var start: Date
    var end: Date
    var allDay = false
    var location = ""
    var notes = ""
    var repeats = Repeat.none
    /// Every how many days, weeks, months or years.
    var every = 1
    /// The last day it repeats, or nil to go on.
    var until: Date? = nil
    var alertMinutes: Int? = nil
    /// The calendar's name, or nil for the usual one.
    var calendar: String? = nil

    func fill(_ event: EKEvent) {
        event.title = title
        event.startDate = start
        event.endDate = end
        event.isAllDay = allDay
        event.location = location.isEmpty ? nil : location
        event.notes = notes.isEmpty ? nil : notes
        if let frequency = repeats.frequency {
            event.addRecurrenceRule(
                EKRecurrenceRule(recurrenceWith: frequency, interval: max(1, every), end: until.map { EKRecurrenceEnd(end: $0) }))
        }
        if let alertMinutes { event.addAlarm(EKAlarm(relativeOffset: TimeInterval(-alertMinutes * 60))) }
    }

    /// "Fri 1 Jan at 17:00, every week", for the line in the chat.
    var summary: String {
        var text = start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        if !allDay { text = String(localized: "\(text) at \(start.formatted(.dateTime.hour().minute()))") }
        text += repeats.words(every: every)
        if repeats != .none, let until { text += String(localized: " until \(until.formatted(.dateTime.day().month(.abbreviated).year()))") }
        return text
    }
}

extension CalendarFeed {
    struct Problem: LocalizedError {
        var text: String
        var errorDescription: String? { text }
    }

    /// Calendars Huushold may add to: the chosen ones that take new events, the usual one first.
    /// With none chosen, the iPhone's default calendar.
    private var writable: [EKCalendar] {
        guard canRead else { return [] }
        let chosen = store.calendars(for: .event)
            .filter { selected.contains($0.calendarIdentifier) && $0.allowsContentModifications }
        return chosen.isEmpty ? [store.defaultCalendarForNewEvents].compactMap { $0 } : chosen
    }

    var writableNames: [String] { writable.map(\.title) }

    /// Saves the event and returns what Undo needs and the calendar it went to.
    func add(_ draft: EventDraft) throws -> (id: String, calendar: String) {
        guard canRead else {
            throw Problem(
                text: "Huushold isn’t allowed to use the calendar on this iPhone. The user can allow it in Household settings → Calendars on Home, then ask again.")
        }
        let options = writable
        guard !options.isEmpty else {
            throw Problem(text: "None of the chosen calendars takes new events. The user can choose another in Household settings → Calendars on Home.")
        }
        var target = options[0]
        if let name = draft.calendar {
            guard let match = options.first(where: { $0.title.lowercased() == name.lowercased() }) else {
                throw Problem(text: "There is no calendar “\(name)” to add to. Use one of: \(options.map(\.title).joined(separator: ", ")).")
            }
            target = match
        }
        let event = EKEvent(eventStore: store)
        draft.fill(event)
        event.calendar = target
        try store.save(event, span: .futureEvents, commit: true)
        guard let id = event.eventIdentifier else { throw Problem(text: "The calendar didn’t save the event.") }
        return (id, target.title)
    }

    /// Removes an event Huushold added, with all its repeats. False when it isn't on this iPhone.
    func remove(eventID: String) -> Bool {
        guard canRead, let event = store.event(withIdentifier: eventID) else { return false }
        return (try? store.remove(event, span: .futureEvents, commit: true)) != nil
    }
}
