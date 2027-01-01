import SwiftUI

struct ShoppingView: View {
    let child: Child
    @Environment(WardrobeStore.self) private var store
    @Environment(AIService.self) private var ai
    @State private var season = Season.current()
    @State private var nextSize = false
    @State private var advice: Advice?
    @State private var asking: Task<Void, Never>?
    @State private var problem: String?
    @State private var showsSettings = false

    private var target: Child { nextSize ? child.grown : child }

    var body: some View {
        let statuses = store.wardrobe.needs(for: target, in: season)
        let missing = statuses.filter { $0.missing > 0 }
        let enough = statuses.filter { $0.missing == 0 && $0.want > 0 }
        let unwanted = statuses.filter { $0.want == 0 }
        let withoutSize = store.wardrobe.withoutSize(child).count

        NavigationStack {
            List {
                Section {
                    Picker("Vuodenaika", selection: $season) { ForEach(Season.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
                    Toggle("Katso seuraavaa kokoa (\(child.grown.size) cm, kengät \(child.grown.shoeSize))", isOn: $nextSize)
                } footer: {
                    if withoutSize > 0 { Text("Koko puuttuu \(withoutSize) vaatteelta. Ne lasketaan nyt sopiviksi, joten lisää koko, niin lista tarkentuu.") }
                }

                adviceSection

                Section {
                    if missing.isEmpty { Label("Kaikkea on tarpeeksi", systemImage: "checkmark.circle") }
                    ForEach(missing) { row($0) }
                } header: {
                    Text("Ostettavaa")
                } footer: {
                    if !missing.isEmpty { Text("Kun olet ostanut vaatteen, kuvaa se, niin se poistuu listalta. Määrät ovat ehdotuksia: muuta ne perheellesi sopiviksi napauttamalla riviä.") }
                }
                if !enough.isEmpty { Section("Riittävästi") { ForEach(enough) { row($0) } } }
                if !unwanted.isEmpty { Section("Ei tarvita") { ForEach(unwanted) { row($0) } } }
            }
            .navigationTitle("Ostettavat")
            .navigationDestination(for: Need.self) { NeedView(need: $0, childID: child.id, nextSize: nextSize) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ChildMenu(child: child) }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: store.wardrobe.shoppingText(for: target, in: season)) { Label("Jaa ostoslista", systemImage: "square.and.arrow.up") }
                        .disabled(missing.isEmpty)
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .onChange(of: season) { forget() }
            .onChange(of: target) { forget() }
            .onChange(of: store.wardrobe.garments) { forget() }
        }
    }

    private func row(_ status: NeedStatus) -> some View {
        NavigationLink(value: status.need) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.need.name)
                    Text(["\(status.have) / \(status.want)", status.size.isEmpty ? nil : "koko \(status.size)"].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let hint = status.hint { Text(hint).font(.caption).foregroundStyle(.orange) }
                }
                Spacer()
                if status.missing > 0 { Text("\(status.missing) kpl").font(.headline).foregroundStyle(.tint) }
            }
        }
    }

    @ViewBuilder private var adviceSection: some View {
        Section("Tekoälyn arvio") {
            if let advice {
                Text(advice.summary)
                ForEach(advice.purchases) { purchase in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(purchase.count) × \(purchase.item)" + (purchase.size.isEmpty ? "" : ", \(purchase.size)"))
                            Spacer()
                            if purchase.urgent { Text("Nyt").font(.caption.bold()).foregroundStyle(.orange) }
                        }
                        Text(purchase.reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let problem { Text(problem).foregroundStyle(.red) }
            if !ai.isReady {
                Button("Yhdistä tekoäly", systemImage: "sparkles") { showsSettings = true }
            } else if asking != nil {
                HStack {
                    ProgressView()
                    Text("Käydään vaatteita läpi…").foregroundStyle(.secondary)
                }
            } else {
                Button(advice == nil ? "Mitä kannattaa ostaa?" : "Arvioi uudelleen", systemImage: "sparkles", action: ask)
            }
        }
    }

    private func ask() {
        problem = nil
        let (wardrobe, child, season) = (store.wardrobe, target, self.season)
        asking = Task {
            do {
                let found = try await ai.advise(wardrobe, child: child, season: season)
                guard !Task.isCancelled else { return }
                advice = found
            } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
            }
            asking = nil
        }
    }

    /// The advice was about another situation.
    private func forget() {
        asking?.cancel()
        asking = nil
        advice = nil
        problem = nil
    }
}

/// One need: how many are wanted, and the clothes that cover it.
private struct NeedView: View {
    let need: Need
    let childID: UUID
    let nextSize: Bool
    @Environment(WardrobeStore.self) private var store

    var body: some View {
        if let child = store.wardrobe.children.first(where: { $0.id == childID }) {
            let target = nextSize ? child.grown : child
            let want = child.targets[need.id] ?? need.suggested(for: target)
            let garments = store.wardrobe.garments.filter {
                $0.childID == childID && $0.state.isAvailable && need.allTypes.contains($0.typeID) && [.fits, .unknown].contains(target.fit($0))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Stepper("Tarvitaan \(want) kpl", value: Binding(get: { want }, set: { store.setTarget($0, for: need, child: childID) }), in: 0...30)
                    Text("Ehdotus tälle koolle on \(need.suggested(for: target)) kpl. Aseta 0, jos tätä ei tarvita.").font(.footnote).foregroundStyle(.secondary)
                    Text(garments.isEmpty ? "Ei sopivia vaatteita" : "Sopivat vaatteet").font(.headline)
                    GarmentGrid(garments: garments)
                }
                .padding()
            }
            .navigationTitle(need.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
