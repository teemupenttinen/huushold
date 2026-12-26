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
                    Segments(options: [(.month, "Month"), (.week, "Week")], selected: mode) { mode = $0 }
                    weekdays.padding(.top, 10).padding(.bottom, 6)
                    grid(days, events: events, reader: reader)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 30).onEnded { drag in
                                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                                step(drag.translation.width < 0 ? 1 : -1)
                            })
                    Color.clear.frame(height: 18)
                    if !feed.isSetUp(sample: store.demo) {
                        choose
                    } else if mode == .month {
                        agenda(for: day, on(day, events))
                    } else {
                        ForEach(days, id: \.self) { date in
                            let events = on(date, events)
                            agenda(for: date, events).padding(.bottom, events.isEmpty ? 0 : 12).id(date)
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
            Text(month.formatted(.dateTime.month(.wide).year()).sentenceCased)
                .font(.page).tracking(-0.9).lineLimit(1).minimumScaleFactor(0.7)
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
            .font(.system(size: 16, weight: .medium)).foregroundStyle(Color.muted).buttonStyle(.plain)
        }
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

    /// A day's heading with its events. In the week, a day without events is one quiet line.
    private func agenda(for date: Date, _ events: [DayEvent]) -> some View {
        let name = date.formatted(.dateTime.weekday(.wide).day().month(.wide)).sentenceCased
        let quiet = mode == .week && events.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(name).font(.nest(15, .medium))
                    .foregroundStyle(cal.isDateInToday(date) ? Color.violet : quiet ? .muted : .ink)
                if quiet { Text("No events").font(.nest(15, .regular)).foregroundStyle(Color.faint) }
                Spacer()
                Button {
                    day = date
                    adding = true
                } label: {
                    Image(systemName: "plus").font(.system(size: 16)).foregroundStyle(Color.muted)
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Add event on \(name)")
            }
            ForEach(events) { event in
                NavigationLink(value: Route.event(event)) { EventRow(event: event) }.buttonStyle(.plain)
            }
            if events.isEmpty && !quiet {
                Text("No events").font(.nest(15, .regular)).foregroundStyle(Color.muted).frame(minHeight: 36)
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
        let name = date.formatted(.dateTime.weekday(.wide).day().month(.wide)).sentenceCased
        let count = events.isEmpty ? String(localized: "no events") : events.count == 1 ? String(localized: "1 event") : String(localized: "\(events.count) events")
        return "\(name), \(count)"
    }
}
