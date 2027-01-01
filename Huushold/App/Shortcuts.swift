import AppIntents
import UIKit

struct AskHuusholdIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Huushold"
    static let description = IntentDescription("Open the household assistant in Huushold.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = NestStore.shared
        if store.started && !store.isDisplay && store.chat == nil { store.showAsk() }
        return .result()
    }
}

struct CaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Quick capture"
    static let description = IntentDescription("Review new tasks before saving them in Huushold.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = NestStore.shared
        if store.started && !store.isDisplay { store.showCapture = true }
        return .result()
    }
}

// The actions below answer by voice without opening the app, so they also work on a HomePod.

struct AddReminderIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a reminder"
    static let description = IntentDescription("Add a household task with a time. Your iPhone alerts you when it’s due.")

    @Parameter(title: "Reminder", requestValueDialog: "What should I remind you about?")
    var text: String
    @Parameter(title: "When", description: "Leave empty to say the time as part of the reminder.")
    var when: Date?

    static var parameterSummary: some ParameterSummary { Summary("Remind me to \(\.$text) \(\.$when)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = NestStore.shared
        try SpokenActions.ready(store)
        let spoken = SpokenReminder.parse(text)
        guard !spoken.title.isEmpty else { throw $text.needsValueError("What should I remind you about?") }
        guard let due = when ?? spoken.due else { throw $when.needsValueError("When should I remind you?") }
        guard due > .now else { throw $when.needsValueError("That time has passed. When should I remind you?") }
        _ = try SpokenActions.addReminder(spoken.title, at: due, store: store)
        let reminders = Reminders.shared
        await reminders.settle()
        SpokenSync.send(store)
        let answer = SpokenActions.confirmation(
            spoken.title, at: due, enabled: reminders.enabled, allowed: reminders.allowed,
            asked: reminders.status != .notDetermined)
        return .result(dialog: "\(answer)")
    }
}

struct AddToListIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to a note"
    static let description = IntentDescription("Add one or more things to a household note, such as Groceries.")

    @Parameter(title: "Note", requestValueDialog: "Which note?")
    var list: ListEntity
    @Parameter(title: "Items", requestValueDialog: "What should I add?")
    var items: String

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$items) to \(\.$list)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = NestStore.shared
        let answer = try SpokenActions.add(items, to: list.id, store: store)
        SpokenSync.send(store)
        return .result(dialog: "\(answer)")
    }
}

struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "What’s on today"
    static let description = IntentDescription("Hear the household tasks and routines that are due today.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = NestStore.shared
        // Catch up with the partner's changes, but answer even when the network is slow.
        await store.refresh(within: .seconds(3))
        let answer = try SpokenActions.today(store)
        return .result(dialog: "\(answer)")
    }
}

/// A household note, as Siri and Shortcuts know it. Private notes are left out.
struct ListEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static let defaultQuery = ListQuery()
    var id: UUID
    var title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct ListQuery: EntityStringQuery {
    @MainActor
    private var all: [ListEntity] {
        SpokenActions.lists(NestStore.shared).map { ListEntity(id: $0.id, title: $0.title) }
    }
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ListEntity] { all.filter { identifiers.contains($0.id) } }
    @MainActor
    func entities(matching string: String) async throws -> [ListEntity] {
        all.filter { $0.title.localizedCaseInsensitiveContains(string.trimmed) }
    }
    @MainActor
    func suggestedEntities() async throws -> [ListEntity] { all }
}

@MainActor
enum SpokenSync {
    /// Send the change to iCloud after Siri has answered. iOS gives a background app a little time for it.
    static func send(_ store: NestStore) {
        guard store.syncEnabled else { return }
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        func end() {
            guard id != .invalid else { return }
            app.endBackgroundTask(id)
            id = .invalid
        }
        id = app.beginBackgroundTask(withName: "Send to iCloud") { MainActor.assumeIsolated { end() } }
        Task {
            await store.refresh()
            end()
        }
    }
}

struct HuusholdShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskHuusholdIntent(), phrases: ["Ask \(.applicationName)", "Open chat in \(.applicationName)"],
            shortTitle: "Ask Huushold", systemImageName: "sparkles"
        )
        AppShortcut(
            intent: CaptureIntent(), phrases: ["Capture a task in \(.applicationName)"],
            shortTitle: "Quick capture", systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: AddReminderIntent(),
            phrases: [
                "Add a reminder in \(.applicationName)", "New \(.applicationName) reminder",
                "Remind me with \(.applicationName)",
            ],
            shortTitle: "Add a reminder", systemImageName: "bell"
        )
        AppShortcut(
            intent: AddToListIntent(),
            phrases: [
                "Add to \(\.$list) in \(.applicationName)", "Add to a note in \(.applicationName)",
                "Add to a list in \(.applicationName)",
            ],
            shortTitle: "Add to a note", systemImageName: "note.text"
        )
        AppShortcut(
            intent: TodayIntent(),
            phrases: [
                "What’s on today in \(.applicationName)", "What's on today in \(.applicationName)",
                "What is due today in \(.applicationName)",
            ],
            shortTitle: "What’s on today", systemImageName: "sun.max"
        )
    }
}
