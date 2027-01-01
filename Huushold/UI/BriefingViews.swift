import SwiftUI

/// The day ahead or tomorrow, to read or listen to.
struct BriefingView: View {
    @Environment(NestStore.self) private var store
    let part: Briefing
    var body: some View { EmptyView() }
}

/// On Home: the way to both briefings.
struct BriefingHome: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// When the briefings come, on this phone.
struct BriefingSettings: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}
