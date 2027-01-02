import AppIntents

/// Hold the Digital Crown, say “Add to Huushold”, and Siri asks what to add. A phrase can't hold free words, so the
/// question comes separately. Then the app opens: only an app on screen reaches the iPhone right away.
struct AddToHuusholdIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Huushold"
    static let description = IntentDescription("Say anything. Huushold on your iPhone sorts it into tasks, notes and dates.")
    static let openAppWhenRun = true

    @Parameter(title: "What to add", requestValueDialog: "What should I add?")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text) to Huushold") }

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchLine.shared.say(text)
        return .result()
    }
}

struct WatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddToHuusholdIntent(),
            phrases: [
                "Add to \(.applicationName)", "Add something to \(.applicationName)", "Tell \(.applicationName)", "New in \(.applicationName)",
            ],
            shortTitle: "Add to Huushold", systemImageName: "mic.fill"
        )
    }
}
