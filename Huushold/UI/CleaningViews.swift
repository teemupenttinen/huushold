import SwiftUI

/// The routines by day or by room.
struct CleaningPlanView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// With what and how a routine is done.
struct RoutineGuideView: View {
    @Environment(NestStore.self) private var store
    let routine: Routine
    var body: some View { EmptyView() }
}

/// Whether a cleaner can be used on a surface.
struct CleanersView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}
