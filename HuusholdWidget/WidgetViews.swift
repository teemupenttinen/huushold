import AppIntents
import SwiftUI
import WidgetKit

struct TodoView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoardEntry

    var body: some View {
        let rows = entry.board?.todo(at: entry.date) ?? []
        let open = rows.filter { $0.doneAt == nil }
        let due = entry.board?.dueCount(at: entry.date) ?? 0
        Group {
            switch family {
            case .accessoryInline:
                Label(due == 0 ? "Nothing due today" : "\(due) to do today", systemImage: "checklist")
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: -1) {
                        Image(systemName: due == 0 ? "checkmark" : "checklist").font(.system(size: 13, weight: .semibold))
                        if due > 0 { Text("\(due)").font(.system(size: 20, weight: .semibold)) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(due == 0 ? "Nothing due today" : "\(due) to do today")
            case .accessoryRectangular:
                LockList(title: "Tasks", icon: "checklist", rows: open, empty: "Nothing left to do", ready: entry.board != nil)
            default:
                if let board = entry.board {
                    Panel(
                        title: String(localized: "Tasks", bundle: AppLanguage.texts), count: open.count, link: WidgetBoard.todayURL, rows: rows,
                        empty: "Nothing left to do", first: board.first, now: entry.date)
                } else {
                    Setup()
                }
            }
        }
        .widgetURL(WidgetBoard.todayURL)
        .containerBackground(Color.snow, for: .widget)
        .environment(\.locale, AppLanguage.locale)
    }
}

struct NoteView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoardEntry

    var body: some View {
        let rows = entry.note?.rows(at: entry.date) ?? []
        Group {
            if family == .accessoryRectangular {
                LockList(
                    title: entry.note?.title ?? String(localized: "Note", bundle: AppLanguage.texts), icon: entry.note?.icon ?? "note.text",
                    rows: rows.filter { $0.doneAt == nil }, empty: "Nothing left", ready: entry.note != nil)
            } else if let note = entry.note, let board = entry.board {
                Panel(
                    title: note.title, count: note.left, link: note.url, rows: rows, empty: "Nothing left", first: board.first,
                    now: entry.date)
            } else if entry.board == nil {
                Setup()
            } else {
                Text(entry.chosen == nil ? "No notes with things to tick off yet." : "This note is gone. Touch and hold to choose another.")
                    .font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .widgetURL(entry.note?.url ?? WidgetBoard.todayURL)
        .containerBackground(Color.snow, for: .widget)
        .environment(\.locale, AppLanguage.locale)
    }
}

/// A heading with a count, and as many rows as fit.
private struct Panel: View {
    @Environment(\.widgetFamily) private var family
    let title: String
    let count: Int
    let link: URL
    let rows: [WidgetBoard.Row]
    let empty: LocalizedStringKey
    let first: String
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Link(destination: link) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.display(20)).foregroundStyle(Color.ink).lineLimit(1)
                    Spacer(minLength: 6)
                    if count > 0 {
                        Text("\(count)").font(.nest(14, .regular)).foregroundStyle(Color.muted)
                            .contentTransition(.numericText()).accessibilityLabel("\(count) left")
                    }
                }
            }
            if rows.isEmpty {
                Text(empty).font(.nest(14, .regular)).foregroundStyle(Color.muted)
                Spacer(minLength: 0)
            } else {
                // As many as fit: larger text sizes and smaller phones get fewer.
                ViewThatFits(in: .vertical) {
                    ForEach((1...min(rows.count, family == .systemLarge ? 10 : 4)).reversed(), id: \.self) { count in
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(rows.prefix(count)) { PanelRow(row: $0, small: family == .systemSmall, first: first, now: now) }
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct PanelRow: View {
    let row: WidgetBoard.Row
    let small: Bool
    let first: String
    let now: Date

    private var late: Bool {
        row.kind == .task && row.due.map { $0 < Calendar.current.startOfDay(for: now) } ?? false
    }
    /// The day for a task, the room for a routine, the amount for an entry.
    private var detail: String {
        guard row.kind == .task, let due = row.due else { return row.detail }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        switch days {
        case ..<0: return String(localized: "Overdue", bundle: AppLanguage.texts)
        case 0: return due == calendar.startOfDay(for: due) ? String(localized: "Today", bundle: AppLanguage.texts) : due.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale))
        case 1: return String(localized: "Tomorrow", bundle: AppLanguage.texts)
        case 2...6: return due.formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale))
        default: return due.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.locale))
        }
    }

    var body: some View {
        let done = row.doneAt != nil
        HStack(spacing: small ? 6 : 10) {
            Button(intent: TickIntent(row)) {
                Tick(done).scaleEffect(0.86).frame(width: 22, height: 30).contentShape(Rectangle()).widgetAccentable()
            }
            // A finished routine may have passed to the other person, so it's taken back in the app.
            .buttonStyle(.plain).disabled(done && row.kind == .routine)
            .accessibilityLabel(done ? "Reopen \(row.title)" : "Complete \(row.title)")
            if row.kind == .task {
                Link(destination: URL(string: "huushold://task/\(row.id.uuidString)")!) { text(done) }
            } else {
                text(done)
            }
        }
        .frame(minHeight: 30)
    }

    private func text(_ done: Bool) -> some View {
        HStack(spacing: 8) {
            Text(row.title).font(.nest(small ? 14 : 15, .regular)).foregroundStyle(done ? Color.faint : .ink).strikethrough(done, color: .faint)
                .lineLimit(1).minimumScaleFactor(small ? 0.85 : 1).privacySensitive()
            if !small { Spacer(minLength: 0) }
            if !small {
                if !detail.isEmpty {
                    Text(detail).font(.nest(12, .regular)).foregroundStyle(late && !done ? Color.violet : .muted).lineLimit(1)
                }
                if let owner = row.owner { InitialDisc(name: owner, first: owner == first, size: 20) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

/// On the Lock Screen: a heading and the first two things.
private struct LockList: View {
    let title: String
    let icon: String
    let rows: [WidgetBoard.Row]
    let empty: LocalizedStringKey
    let ready: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold)).lineLimit(1).widgetAccentable()
            if !ready {
                Text("Open Huushold")
            } else if rows.isEmpty {
                Text(empty)
            } else {
                ForEach(rows.prefix(2)) { Text($0.title).lineLimit(1).privacySensitive() }
            }
        }
        .font(.system(size: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct Setup: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Huushold").font(.display(20)).foregroundStyle(Color.ink)
            Text("Open the app to set up your household.").font(.nest(14, .regular)).foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
