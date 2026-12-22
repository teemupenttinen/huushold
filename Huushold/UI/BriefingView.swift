import SwiftUI

/// "What should we do?": what needs doing now and what could be done soon,
/// each opening its item, some with a request ready for Ask Huushold.
struct BriefingView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ask.agentAgreed") private var agreed = false
    @State private var loading: Task<Void, Never>?
    @State private var note: String?
    @State private var consent = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SheetTop(title: "What should we do?")
                if let briefing = store.briefing {
                    content(briefing)
                } else {
                    ProgressView("Looking at your household…").frame(maxWidth: .infinity).padding(.vertical, 40)
                }
            }.page()
        }
        .background(Color.snow)
        .task {
            // Reuse a recent briefing; make a new one when it is older than 30 minutes.
            if let made = store.briefing?.made, made.timeIntervalSinceNow > -1800 { return }
            make()
        }
        .onDisappear { loading?.cancel() }
        .alert("Let OpenAI read your household?", isPresented: $consent) {
            Button("Continue") {
                agreed = true
                make()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Huushold sends your tasks, lists, routines, areas and memory to OpenAI to write the briefing. Your private items are included, and the briefing is only shown to you."
            )
        }
    }

    @ViewBuilder private func content(_ briefing: Briefing) -> some View {
        Text(briefing.intro).font(.display(22))
        if loading != nil {
            HStack(spacing: 8) {
                ProgressView()
                Text("Updating…").font(.nest(14)).foregroundStyle(Color.muted)
            }
        }
        if !briefing.should.isEmpty { section("Should do today", icon: "flag", briefing.should, color: .butter) }
        if !briefing.could.isEmpty { section("Could do soon", icon: "sparkles", briefing.could, color: .mist) }
        if let note { Text(note).font(.nest(13)).foregroundStyle(Color.muted) }
        HStack {
            Text("\(briefing.via) · \(briefing.made.formatted(date: .omitted, time: .shortened))")
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise") { make() }.disabled(loading != nil)
                .accessibilityIdentifier("briefing.refresh")
        }.font(.nest(13, .semibold)).foregroundStyle(Color.muted)
        if route != nil && !agreed {
            Button {
                consent = true
            } label: {
                Label("Get a fuller briefing from OpenAI", systemImage: "sparkles").font(.nest(15, .semibold))
            }.foregroundStyle(Color.violet)
        }
    }

    private func section(_ title: String, icon: String, _ items: [Briefing.Item], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.nest(15, .bold)).foregroundStyle(Color.violet).padding(.bottom, 6)
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id { Divider().opacity(0.6) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).panel(color)
        .accessibilityElement(children: .contain).accessibilityIdentifier("briefing.\(title)")
    }

    private func row(_ item: Briefing.Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let opens = item.link.map(store.exists) ?? false
            Button {
                if let link = item.link { store.open(link) }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.nest(16, .semibold)).multilineTextAlignment(.leading)
                        if !item.why.isEmpty {
                            Text(item.why).font(.nest(13)).foregroundStyle(Color.muted).multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 8)
                    if opens {
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.violet)
                    }
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Color.ink).disabled(!opens)
            if let ask = item.ask {
                Button {
                    store.showBriefing = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        store.ask(prompt: ask)
                    }
                } label: {
                    Label(ask, systemImage: "sparkles").font(.nest(13, .semibold)).multilineTextAlignment(.leading)
                }
                .foregroundStyle(Color.violet)
                .accessibilityHint("Opens Ask Huushold with this request")
            }
        }.padding(.vertical, 8)
    }

    private func make() {
        loading?.cancel()
        note = nil
        guard let route, agreed else {
            store.briefing = BriefingMaker.local(store)
            return
        }
        if store.briefing == nil { store.briefing = BriefingMaker.local(store) }
        loading = Task {
            defer { loading = nil }
            do {
                let made = try await BriefingMaker.ai(store, route: route)
                try Task.checkCancellation()
                store.briefing = made
            } catch is CancellationError {
            } catch {
                store.briefing = BriefingMaker.local(store)
                note = "Showing what this iPhone found. \(error.localizedDescription)"
            }
        }
    }
}
