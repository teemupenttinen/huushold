import SwiftUI

/// Who’s in this home.
struct MembersView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// What the display shows.
struct DisplaySettingsView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// The home’s display, read from across the kitchen.
struct DisplayView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}
