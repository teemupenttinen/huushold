import AppIntents
import SwiftUI
import WidgetKit

@main
struct HuusholdWidgets: WidgetBundle {
    var body: some Widget {
        PlannerWidget()
        TodoWidget()
        NoteWidget()
    }
}

struct BoardEntry: TimelineEntry {
    var date: Date
    /// Nil when there is no household on this iPhone yet.
    var board: WidgetBoard?
    /// The note picked for the widget. Nil means the first one, which is Groceries when there is one.
    var chosen: UUID? = nil

    var note: WidgetBoard.Note? {
        guard let chosen else { return board?.notes.first }
        return board?.notes.first { $0.id == chosen }
    }

    static func timeline(chosen: UUID? = nil, now: Date = .now) -> Timeline<BoardEntry> {
        let board = WidgetFolder.shared?.read()
        let entries = (board?.moments(after: now) ?? [now]).map { BoardEntry(date: $0, board: board, chosen: chosen) }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: To do

struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "todo", provider: TodoProvider()) { TodoView(entry: $0) }
            .configurationDisplayName(String(localized: "Tasks", bundle: AppLanguage.texts))
            .description(String(localized: "Your household’s tasks and routines. Tick them off right here.", bundle: AppLanguage.texts))
            .supportedFamilies([
                .systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline,
            ])
    }
}

struct TodoProvider: TimelineProvider {
    func placeholder(in context: Context) -> BoardEntry { BoardEntry(date: .now, board: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
        let board = WidgetFolder.shared?.read()
        completion(BoardEntry(date: .now, board: context.isPreview ? board ?? .sample : board))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        completion(BoardEntry.timeline())
    }
}

// MARK: Tasks and calendar

/// As wide as the Home Screen: the calendar beside the tasks, or above them in the large one.
struct PlannerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "planner", provider: TodoProvider()) { PlannerView(entry: $0) }
            .configurationDisplayName(String(localized: "Tasks and calendar", bundle: AppLanguage.texts))
            .description(String(localized: "Your household’s tasks and the next events in your calendars.", bundle: AppLanguage.texts))
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: Note

struct NoteWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "note", intent: NoteWidgetIntent.self, provider: NoteProvider()) { NoteView(entry: $0) }
            .configurationDisplayName(String(localized: "Note", bundle: AppLanguage.texts))
            .description(String(localized: "Groceries, or another household note with things to tick off.", bundle: AppLanguage.texts))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

struct NoteWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Note"
    static let description = IntentDescription("Choose the note to show.")
    @Parameter(title: "Note") var note: NoteChoice?
}

struct NoteChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static let defaultQuery = NoteChoiceQuery()
    var id: UUID
    var title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct NoteChoiceQuery: EntityQuery {
    private var all: [NoteChoice] {
        (WidgetFolder.shared?.read()?.notes ?? []).map { NoteChoice(id: $0.id, title: $0.title) }
    }
    func entities(for identifiers: [UUID]) async throws -> [NoteChoice] {
        let known = all
        // A deleted note stays chosen, so the widget can say so rather than show another one.
        return identifiers.map { id in known.first { $0.id == id } ?? NoteChoice(id: id, title: String(localized: "Deleted note", bundle: AppLanguage.texts)) }
    }
    func suggestedEntities() async throws -> [NoteChoice] { all }
}

struct NoteProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BoardEntry { BoardEntry(date: .now, board: .sample) }
    func snapshot(for configuration: NoteWidgetIntent, in context: Context) async -> BoardEntry {
        let board = WidgetFolder.shared?.read()
        let entry = BoardEntry(date: .now, board: board, chosen: configuration.note?.id)
        return context.isPreview && entry.note == nil ? BoardEntry(date: .now, board: .sample) : entry
    }
    func timeline(for configuration: NoteWidgetIntent, in context: Context) async -> Timeline<BoardEntry> {
        BoardEntry.timeline(chosen: configuration.note?.id)
    }
}
