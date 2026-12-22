import AppIntents

struct AskHuusholdIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Huushold"
    static let description = IntentDescription("Open the household assistant in Huushold.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = NestStore.shared
        if store.started && store.chat == nil { store.askHere() }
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
        if store.started { store.showCapture = true }
        return .result()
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
    }
}
