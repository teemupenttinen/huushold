import SwiftUI

extension EnvironmentValues {
    /// Opens a page of the app. Set inside a page shown on top of a chat, so further pages stay there too.
    @Entry var openPage: ((Route) -> Void)?
    /// Opens what a chat reply links to on top of the chat.
    @Entry var openLink: ((ReplyLink) -> Void)?
}

/// The page for a route, wherever it's shown.
struct RoutePage: View {
    let route: Route
    var body: some View {
        Group {
            switch route {
            case .list(let id): ListDetailView(id: id)
            case .task(let id): TaskDetailView(id: id)
            case .memory: MemoryView()
            case .event(let event): EventDetailView(event: event)
            case .calendar: CalendarMonthView()
            case .tasks: TasksView()
            case .dates: DatesView()
            case .archive: ArchiveView()
            case .duties: DutiesView()
            case .duty(let id): DutyView(id: id)
            case .letters: LettersView()
            case .letter(let id): LetterView(id: id)
            case .plan: CleaningPlanView()
            case .laundry: LaundryView()
            case .weeks: WeeksView()
            case .homeDetails: HomeDetailsView()
            case .members: MembersView()
            case .display: DisplaySettingsView()
            case .homeAI: HomeAIView()
            }
        }
        .background(Color.snow.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .tint(.violet)
    }
}

/// Something a chat linked to: its own page, or its editor when it has no page.
private enum Peek: Identifiable {
    case page(Route)
    case routine(Routine)
    case memory(Memory)
    case date(KeyDate)
    case week

    var id: String {
        switch self {
        case .page(let route): "page-\(route.hashValue)"
        case .routine(let routine): "routine-\(routine.id)"
        case .memory(let memory): "memory-\(memory.id)"
        case .date(let item): "date-\(item.id)"
        case .week: "week"
        }
    }

    @MainActor init?(_ link: ReplyLink, in store: NestStore) {
        switch link {
        case .event(let event): self = .page(.event(event))
        case .record(let record):
            guard store.exists(record) else { return nil }
            switch record.kind {
            case .task: self = .page(.task(record.id))
            case .list: self = .page(.list(record.id))
            case .routine: self = .routine(store.board.routines[id: record.id]!)
            case .area: return nil
            case .memory: self = .memory(store.board.memories[id: record.id]!)
            case .date: self = .date(store.board.dates[id: record.id]!)
            case .duty: self = .page(.duty(record.id))
            case .letter: self = .page(.letter(record.id))
            case .affair, .person: self = .page(.homeDetails)
            case .laundry: self = .page(.laundry)
            case .weekNote: self = .week
            }
        }
    }
}

extension View {
    /// Links in a chat slide up over it. Swiping the page away, or Back to chat, returns to where you were.
    func opensLinksOnTop() -> some View { modifier(LinksOnTop()) }
}

private struct LinksOnTop: ViewModifier {
    @Environment(NestStore.self) private var store
    @State private var peek: Peek?

    func body(content: Content) -> some View {
        content
            .environment(\.openLink) { peek = Peek($0, in: store) }
            .sheet(item: $peek) { peek in
                Group {
                    switch peek {
                    case .page(let route): PeekPage(route: route)
                    case .routine(let routine): RoutineGuideView(routine: routine)
                    case .date(let item): DateEditor(item: item, existing: true)
                    case .week: WeekHelpView()
                    case .memory(let memory):
                        MemoryEditor(memory: memory, existing: true) { store.board.memories[id: $0.id] = $0 }
                    }
                }
                .presentationDragIndicator(.visible).presentationCornerRadius(31)
            }
    }
}

private struct PeekPage: View {
    @Environment(\.dismiss) private var dismiss
    let route: Route
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            RoutePage(route: route)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back to chat", systemImage: "chevron.down") { dismiss() }
                            .labelStyle(.iconOnly).tint(Color.ink).accessibilityIdentifier("peek.close")
                    }
                }
                .navigationDestination(for: Route.self) { RoutePage(route: $0) }
        }
        .tint(Color.ink)
        .environment(\.openPage) { path.append($0) }
        // A chat on this page opens its own links over this page.
        .environment(\.openLink, nil)
    }
}
