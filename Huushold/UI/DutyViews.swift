import SwiftUI

/// Each one’s responsibilities, and what’s open in them.
struct DutiesView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// One responsibility.
struct DutyView: View {
    @Environment(NestStore.self) private var store
    let id: UUID
    var body: some View { EmptyView() }
}

/// What weighs this week, and what the other one could take.
struct WeekHelpView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// At the top of the suggestions on Home: where a hand is useful.
struct HelpSuggestions: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// On Home: what the other one has taken on.
struct HelpTaken: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// On a task’s page: taking it, or how much the other one is asked in.
struct TaskHelp: View {
    @Environment(NestStore.self) private var store
    let task: NestTask
    var body: some View { EmptyView() }
}
