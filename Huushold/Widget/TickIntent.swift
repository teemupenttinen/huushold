import AppIntents
import WidgetKit

/// Tick something off in a widget without opening Huushold.
struct TickIntent: AppIntent {
    static let title: LocalizedStringResource = "Tick off"
    static let isDiscoverable = false

    /// Set by the app, which saves the waiting ticks and sends them to iCloud.
    @MainActor static var received: (() -> Void)?

    @Parameter(title: "Kind") var kind: String
    @Parameter(title: "ID") var id: String
    @Parameter(title: "Done") var done: Bool

    init() {}
    init(_ row: WidgetBoard.Row) {
        kind = row.kind.rawValue
        id = row.id.uuidString
        done = row.doneAt == nil
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let folder = WidgetFolder.shared, let kind = WidgetBoard.Kind(rawValue: kind), let id = UUID(uuidString: id) else {
            return .result()
        }
        let tick = WidgetTick(kind: kind, id: id, done: done)
        try folder.add(tick)
        if var board = folder.read() {
            board.apply(tick)
            folder.write(board)
        }
        // If iOS runs this in the widget instead, the app picks the tick up when it's next opened.
        Self.received?()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Makes iOS run the action in the app, in the background, so the tick is saved and synced right away.
@available(iOSApplicationExtension, unavailable)
extension TickIntent: ForegroundContinuableIntent {}
