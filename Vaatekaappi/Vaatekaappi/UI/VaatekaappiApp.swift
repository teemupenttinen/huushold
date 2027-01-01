import SwiftUI

@main
struct VaatekaappiApp: App {
    @State private var store = WardrobeStore(folder: .applicationSupportDirectory.appending(path: "Vaatekaappi"))
    @State private var ai = AIService()
    @State private var reminders = Reminders()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(ai)
                .environment(reminders)
                .environment(\.locale, Locale(identifier: "fi_FI"))
                .onChange(of: phase) { _, phase in
                    guard phase == .active else { return }
                    ai.load()
                    reminders.update(store.wardrobe)
                }
                .onChange(of: store.wardrobe) { _, wardrobe in reminders.update(wardrobe) }
        }
    }
}

struct RootView: View {
    @Environment(WardrobeStore.self) private var store
    @Environment(Reminders.self) private var reminders
    @AppStorage("child") private var chosen = ""
    @State private var measuring: Child?

    private var child: Child? {
        store.wardrobe.children.first { $0.id.uuidString == chosen } ?? store.wardrobe.children.first
    }

    var body: some View {
        Group {
            if let child {
                TabView {
                    Tab("Vaatteet", systemImage: "tshirt") { ClothesView(child: child).id(child.id) }
                    Tab("Ostettavat", systemImage: "cart") { ShoppingView(child: child).id(child.id) }
                    Tab("Listat", systemImage: "list.bullet") { ListsView(child: child) }
                }
            } else {
                WelcomeView()
            }
        }
        .modifier(ProblemAlert())
        .sheet(item: $measuring) { MeasureView(child: $0) }
        .onChange(of: reminders.opened, initial: true) { _, id in
            guard let id else { return }
            reminders.opened = nil
            guard let child = store.wardrobe.children.first(where: { $0.id == id }) else { return }
            chosen = id.uuidString
            measuring = child
        }
    }
}

/// Tells when something couldn't be saved. A full-screen view needs its own, since an alert can't open from under it.
struct ProblemAlert: ViewModifier {
    @Environment(WardrobeStore.self) private var store

    func body(content: Content) -> some View {
        content.alert("Vaatekaappi", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.problem ?? "")
        }
    }
}

private struct WelcomeView: View {
    @State private var adding = false

    var body: some View {
        ContentUnavailableView {
            Label("Vaatekaappi", systemImage: "tshirt")
        } description: {
            Text("Kuvaa lapsen vaatteet, niin näet, mitä hänellä on ja mitä pitää ostaa.")
        } actions: {
            Button("Lisää lapsi") { adding = true }.buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $adding) { ChildEditor(child: Child(), isNew: true) }
    }
}

/// Switches between children and opens the settings. Every tab has the same one.
struct ChildMenu: View {
    let child: Child
    @Environment(WardrobeStore.self) private var store
    @AppStorage("child") private var chosen = ""
    @State private var showsSettings = false
    @State private var measures = false

    var body: some View {
        Menu {
            Picker("Lapsi", selection: Binding(get: { child.id.uuidString }, set: { chosen = $0 })) {
                ForEach(store.wardrobe.children) { Text($0.name).tag($0.id.uuidString) }
            }
            Button("Mittaa koko", systemImage: "ruler") { measures = true }
            Button("Lapset ja asetukset", systemImage: "gearshape") { showsSettings = true }
        } label: {
            Label("\(child.name), \(child.size) cm", systemImage: "person.crop.circle").labelStyle(.titleAndIcon)
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(isPresented: $measures) { MeasureView(child: child) }
    }
}
