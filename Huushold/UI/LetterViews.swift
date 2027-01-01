import SwiftUI

/// Messages written together.
struct LettersView: View {
    @Environment(NestStore.self) private var store
    var body: some View { EmptyView() }
}

/// One message.
struct LetterView: View {
    @Environment(NestStore.self) private var store
    let id: UUID
    var body: some View { EmptyView() }
}
