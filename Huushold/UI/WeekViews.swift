import SwiftUI

/// A week as a house with a lit window for each day something got done.
struct WeekView: View {
    @Environment(NestStore.self) private var store
    let monday: String
    var body: some View { EmptyView() }
}

/// Earlier weeks.
struct WeeksView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// On Home after a week with anything done.
struct WeekHome: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}
