import SwiftUI

/// The chosen calendars by month or by week. Month puts a dot under each day
/// with events and lists the picked day below; week lists every day of the week.
struct CalendarMonthView: View {
    enum Mode: String { case month, week }

    @Environment(NestStore.self) private var store
    @State private var feed = CalendarFeed.shared
    /// Remembered between visits; kept in state so a launch-argument default doesn't pin it.
    @State private var mode = Mode(rawValue: UserDefaults.standard.string(forKey: "calendar.mode") ?? "") ?? .month
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var adding = false
    @State private var picking = false

    private var cal: Calendar { .current }
    private var month: Date { cal.dateInterval(of: .month, for: day)!.start }

    var body: some View {
        let days = mode == .month ? monthDays : weekDays
        let events = feed.events(
            from: days.first!, to: cal.date(byAdding: .day, value: 1, to: days.last!)!,
            members: [store.me, store.partner], sample: store.demo)
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    modePicker.padding(.top, 14)
                    weekdays.padding(.top, 18).padding(.bottom, 6)
                    grid(days, events: events, reader: reader)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 30).onEnded { drag in
                                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                                step(drag.translation.width < 0 ? 1 : -1)
                            })
                    Hairline().padding(.top, 10).padding(.bottom, 14)
                    if !feed.isSetUp(sample: store.demo) {
                        choose
                    } else if mode == .month {
                        agenda(for: day, on(day, events))
                    } else {
                        ForEach(days, id: \.self) { date in
                            let events = on(date, events)
                            agenda(for: date, events).padding(.bottom, events.isEmpty ? 2 : 12).id(date)
                        }
                    }
                }.page()
            }
        }
        .scrollIndicators(.hidden)
        .onChange(of: mode) { UserDefaults.standard.set(mode.rawValue, forKey: "calendar.mode") }
        .sheet(isPresented: $adding) {
            EventEditor(calendar: feed.calendarForNewEvents, day: day).ignoresSafeArea()
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                CalendarPickerView().toolbar { Button("Done") { picking = false } }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(month, format: .dateTime.month(.wide).year())
                .font(.display(34)).tracking(-0.8).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 20) {
                if !cal.isDateInToday(day) {
                    Button("Today") { day = cal.startOfDay(for: .now) }.font(.nest(15, .medium))
                }
                Button { step(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel(mode == .month ? "Previous month" : "Previous week")
                Button { step(1) } label: { Image(systemName: "chevron.right") }
                    .accessibilityLabel(mode == .month ? "Next month" : "Next week")
            }
            .font(.system(size: 17, weight: .medium)).foregroundStyle(Color.violet).buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    /// Month or Week, as a pair of capsules.
    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach([Mode.month, .week], id: \.self) { option in
                let on = mode == option
                Button {
                    withAnimation(.snappy(duration: 0.25)) { mode = option }
                } label: {
                    Text(option == .month ? "Month" : "Week")
                        .font(.nest(14, .medium)).foregroundStyle(on ? Color.ink : Color.muted)
                        .padding(.horizontal, 16).frame(height: 32)
                        .background(Capsule().fill(on ? Color.raised : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.field))
    }

    private var weekdays: some View {
        let symbols = cal.shortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        let ordered = Array(symbols[first...] + symbols[..<first])
        return HStack(spacing: 0) {
            ForEach(ordered, id: \.self) { symbol in
                Text(symbol.uppercased()).font(.nest(11, .medium)).tracking(0.6).foregroundStyle(Color.muted)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func grid(_ days: [Date], events: [DayEvent], reader: ScrollViewProxy) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            ForEach(days, id: \.self) { date in
                DayCell(
                    date: date, events: on(date, events),
                    inMonth: mode == .week || cal.isDate(date, equalTo: month, toGranularity: .month),
                    selected: cal.isDate(date, inSameDayAs: day), today: cal.isDateInToday(date)
                ) {
                    day = date
                    if mode == .week { withAnimation { reader.scrollTo(date, anchor: .top) } }
                }
            }
        }
    }

    private var choose: some View {
        Button {
            picking = true
        } label: {
            Text("Choose calendars to see their events here")
                .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        }.buttonStyle(.plain)
    }

    /// A day's heading with its events. In the week each heading adds on its own
    /// day, and a day without events is one quiet line.
    @ViewBuilder private func agenda(for date: Date, _ events: [DayEvent]) -> some View {
        let name = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        if mode == .week && events.isEmpty {
            HStack(spacing: 8) {
                Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.nest(15, .medium))
                    .foregroundStyle(cal.isDateInToday(date) ? Color.violet : Color.muted)
                Text("· No events").font(.nest(15, .regular)).foregroundStyle(Color.ring)
                Spacer()
                Button {
                    day = date
                    adding = true
                } label: {
                    Image(systemName: "plus").font(.nest(15, .medium)).foregroundStyle(Color.violet)
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add event on \(name)")
                .padding(.trailing, -10)
            }
            .frame(minHeight: 36)
            .accessibilityElement(children: .contain)
        } else {
            daySection(for: date, name: name, events)
        }
    }

    @ViewBuilder private func daySection(for date: Date, name: String, _ events: [DayEvent]) -> some View {
        NestHeading(name) {
            Button {
                day = date
                adding = true
            } label: {
                if mode == .month {
                    Label("Add event", systemImage: "plus")
                } else {
                    Image(systemName: "plus").accessibilityLabel("Add event on \(name)")
                }
            }
        }
        .foregroundStyle(mode == .week && cal.isDateInToday(date) ? Color.violet : Color.ink)
        if events.isEmpty {
            Text("No events").font(.nest(15, .regular)).foregroundStyle(Color.muted).frame(minHeight: 36)
        } else {
            ForEach(events) { event in
                NavigationLink(value: Route.event(event)) { EventRow(event: event) }.buttonStyle(.plain)
            }
        }
    }

    /// Whole weeks covering the month, starting on the locale's first weekday.
    private var monthDays: [Date] {
        let interval = cal.dateInterval(of: .month, for: day)!
        let start = cal.dateInterval(of: .weekOfYear, for: interval.start)!.start
        let lastDay = cal.date(byAdding: .day, value: -1, to: interval.end)!
        return days(from: start, to: cal.dateInterval(of: .weekOfYear, for: lastDay)!.end)
    }

    /// The week of the picked day.
    private var weekDays: [Date] {
        let week = cal.dateInterval(of: .weekOfYear, for: day)!
        return days(from: week.start, to: week.end)
    }

    private func days(from start: Date, to end: Date) -> [Date] {
        var days: [Date] = []
        var date = start
        while date < end {
            days.append(date)
            date = cal.date(byAdding: .day, value: 1, to: date)!
        }
        return days
    }

    /// Events that touch a day, all-day ones first.
    private func on(_ date: Date, _ events: [DayEvent]) -> [DayEvent] {
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        return events.filter { $0.start < end && $0.end > start }
    }

    /// The next or previous month or week. Lands on today when it's in view,
    /// otherwise on the first day.
    private func step(_ offset: Int) {
        let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
        let next = cal.dateInterval(of: unit, for: cal.date(byAdding: unit, value: offset, to: day)!)!
        withAnimation(.snappy(duration: 0.25)) {
            day = next.contains(.now) ? cal.startOfDay(for: .now) : next.start
        }
    }
}

/// One day in the grid: its number, ringed for today and filled when picked,
/// with a dot per event in the calendar's colour (up to three).
private struct DayCell: View {
    let date: Date
    let events: [DayEvent]
    let inMonth: Bool
    let selected: Bool
    let today: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(date, format: .dateTime.day())
                    .font(.nest(16, selected || today ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.snow : today ? Color.violet : inMonth ? Color.ink : Color.ring)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(selected ? (today ? Color.violet : Color.ink) : .clear))
                HStack(spacing: 3) {
                    ForEach(events.prefix(3)) { event in
                        Circle().fill(event.color).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
                .opacity(inMonth ? 1 : 0.5)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var label: String {
        let name = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let count = events.isEmpty ? "no events" : events.count == 1 ? "1 event" : "\(events.count) events"
        return "\(name), \(count)"
    }
}
