import EventKitUI
import SwiftUI

/// Today's events from the calendars picked on this iPhone.
struct TodayCalendarSection: View {
    @Environment(NestStore.self) private var store
    @State private var feed = CalendarFeed.shared
    @State private var adding = false
    @State private var picking = false

    var body: some View {
        let members = [store.me, store.partner]
        let events = feed.today(members: members, sample: store.demo)
        VStack(alignment: .leading, spacing: 0) {
            LinkHeading(title: "Calendar", route: .calendar, identifier: "calendar.open", addLabel: "Add event") { adding = true }
            if !feed.isSetUp(sample: store.demo) {
                Button {
                    picking = true
                } label: {
                    Text("Choose calendars to see their events here")
                        .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                }.buttonStyle(.plain).accessibilityIdentifier("calendar.choose")
            } else if events.isEmpty {
                Text("No events today").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    .frame(minHeight: 36)
            } else {
                ForEach(events) { event in
                    NavigationLink(value: Route.event(event)) { EventRow(event: event) }.buttonStyle(.plain)
                }
            }
        }
        .sheet(isPresented: $adding) {
            EventEditor(calendar: feed.calendarForNewEvents).ignoresSafeArea()
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                CalendarPickerView().toolbar { Button("Done") { picking = false } }
            }
        }
    }
}

/// Start and end in a column, the calendar's colour, title and place, and who from the household goes.
struct EventRow: View {
    @Environment(NestStore.self) private var store
    let event: DayEvent

    var body: some View {
        let over = event.end < .now
        let comments = store.board.comments(on: event).count
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                if event.allDay {
                    Text("All day").font(.nest(14, .medium))
                } else {
                    Text(event.start, format: .dateTime.hour().minute()).font(.nest(15, .medium))
                    Text(event.end, format: .dateTime.hour().minute()).font(.nest(12, .regular)).foregroundStyle(Color.muted)
                }
            }
            .foregroundStyle(Color.ink).frame(width: 50, alignment: .leading)
            RoundedRectangle(cornerRadius: 1).fill(event.color).frame(width: 2).frame(maxHeight: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.nest(17, .regular)).foregroundStyle(Color.ink).lineLimit(2)
                if !event.location.isEmpty {
                    Text(event.location).font(.nest(13, .regular)).foregroundStyle(Color.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if comments > 0 {
                Label("\(comments)", systemImage: "bubble.left").labelStyle(.titleAndIcon)
                    .font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
            HStack(spacing: -6) {
                ForEach(event.members, id: \.self) { name in
                    NestAvatar(name: name, size: 24).overlay(Circle().stroke(Color.snow, lineWidth: 2))
                }
            }
        }
        .opacity(over ? 0.55 : 1)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [
                event.title, event.timeRange, event.location,
                comments == 0 ? "" : comments == 1 ? String(localized: "1 comment") : String(localized: "\(comments) comments"),
            ].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// One event: when, where, with whom, and a way back to the Calendar app.
struct EventDetailView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.openPage) private var openPage
    @State private var feed = CalendarFeed.shared
    @State private var editing: EKEvent?
    @FocusState private var commenting: Bool
    let event: DayEvent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(event.title).font(.page).tracking(-0.9).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.start.formatted(.dateTime.weekday(.wide).day().month(.wide)).sentenceCased).foregroundStyle(Color.ink)
                        Text(event.timeRange).foregroundStyle(Color.muted)
                    }.font(.nest(16, .regular))
                }
                VStack(spacing: 0) {
                    if !event.location.isEmpty { detail("Location", event.location, icon: "mappin") }
                    if !event.guests.isEmpty {
                        detail("With", ListFormatter.localizedString(byJoining: event.guests), icon: "person.2")
                    }
                    if let alert = event.alert { detail("Alert", Self.alertText(alert), icon: "bell") }
                    detail("Calendar", event.calendar, icon: "calendar")
                }
                if !event.notes.trimmed.isEmpty {
                    Text(event.notes).font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
                VStack(alignment: .leading, spacing: 8) {
                    CommentThread(
                        comments: store.board.comments(on: event), prompt: "Add a comment", focus: $commenting,
                        post: { store.board.eventComments.append(EventComment(event: event.commentKeys, comment: $0)) },
                        delete: { id in store.board.eventComments.removeAll { $0.id == id } })
                    Text("Only in Huushold, not in the calendar. \(store.partner) sees them on this event if it’s in their calendar too.")
                        .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ActionLink("Open in Apple Calendar", icon: "arrow.up.right.square") {
                        openURL(URL(string: "calshow:\(event.start.timeIntervalSinceReferenceDate)")!)
                    }
                    // Over a chat, that chat is the place to ask.
                    if openPage == nil {
                    ActionLink("Get ready with Huushold", icon: "sparkles") {
                        store.ask(
                            prompt:
                                String(localized: "Help us get ready for \(event.title) on \(event.start.formatted(.dateTime.weekday(.wide).day().month().hour().minute()))")
                        )
                    }
                    }
                }
            }.page()
        }
        .toolbar {
            if event.eventID != nil {
                Button("Edit") { editing = feed.ekEvent(for: event) }.tint(Color.violet)
            }
        }
        .sheet(item: $editing) { event in EventEditor(event: event).ignoresSafeArea() }
    }

    /// The icon says what the value is; VoiceOver reads its name.
    private func detail(_ title: LocalizedStringKey, _ value: String, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Color.muted).frame(width: 22)
                .accessibilityLabel(title)
            Text(value).font(.nest(16, .regular)).foregroundStyle(Color.ink)
            Spacer(minLength: 0)
        }.frame(minHeight: 46)
    }

    static func alertText(_ offset: TimeInterval) -> String {
        if offset == 0 { return String(localized: "At start") }
        let minutes = Int(-offset / 60)
        if minutes % 1440 == 0 { return minutes == 1440 ? String(localized: "1 day before") : String(localized: "\(minutes / 1440) days before") }
        if minutes % 60 == 0 { return String(localized: "\(minutes / 60) h before") }
        return String(localized: "\(minutes) min before")
    }
}

extension EKEvent: @retroactive Identifiable {
    public var id: ObjectIdentifier { ObjectIdentifier(self) }
}

extension CalendarFeed {
    /// The occurrence a row shows, for editing.
    func ekEvent(for event: DayEvent) -> EKEvent? {
        guard canRead, let eventID = event.eventID else { return nil }
        let predicate = store.predicateForEvents(
            withStart: event.start.addingTimeInterval(-1), end: event.end.addingTimeInterval(1), calendars: nil)
        return store.events(matching: predicate).first { $0.eventIdentifier == eventID && $0.startDate == event.start }
            ?? store.event(withIdentifier: eventID)
    }
}

/// Pick which calendars Home shows. The choice stays on this iPhone.
struct CalendarPickerView: View {
    @Environment(\.openURL) private var openURL
    @State private var feed = CalendarFeed.shared

    var body: some View {
        Form {
            if feed.canRead {
                ForEach(feed.calendars, id: \.source) { group in
                    Section(group.source) {
                        ForEach(group.calendars, id: \.calendarIdentifier) { calendar in
                            let on = feed.selected.contains(calendar.calendarIdentifier)
                            Button {
                                if on {
                                    feed.selected.remove(calendar.calendarIdentifier)
                                } else {
                                    feed.selected.insert(calendar.calendarIdentifier)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Circle().fill(Color(cgColor: calendar.cgColor)).frame(width: 12, height: 12)
                                    Text(calendar.title).foregroundStyle(Color.ink)
                                    Spacer()
                                    if on { Image(systemName: "checkmark").foregroundStyle(Color.violet) }
                                }
                            }
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            } else if feed.denied {
                Section {
                    Text("Huushold can’t read your calendars. Allow full access in Settings to show events on Home.")
                    Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                }
            } else {
                Section {
                    Text("Show events from the calendars you choose on Home. They stay on this iPhone and aren’t shared with the household.")
                    Button("Allow calendar access") { Task { await feed.requestAccess() } }
                        .accessibilityIdentifier("calendar.allow")
                }
            }
        }
        .navigationTitle("Calendars")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The system event editor: a new event in the chosen calendar, or changes to an existing one.
struct EventEditor: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    var event: EKEvent? = nil
    var calendar: EKCalendar? = nil
    /// The day a new event goes on: the next full hour today, 9:00 on another day.
    var day: Date? = nil

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        var close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            close()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let controller = EKEventEditViewController()
        let store = CalendarFeed.shared.store
        controller.eventStore = store
        if let event {
            controller.event = event
        } else {
            let new = EKEvent(eventStore: store)
            var hour = Calendar.current.dateInterval(of: .hour, for: .now)?.end ?? .now
            if let day, !Calendar.current.isDateInToday(day) {
                hour = Calendar.current.startOfDay(for: day).addingTimeInterval(9 * 3600)
            }
            new.startDate = hour
            new.endDate = hour.addingTimeInterval(3600)
            if let calendar { new.calendar = calendar }
            controller.event = new
        }
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}
}
