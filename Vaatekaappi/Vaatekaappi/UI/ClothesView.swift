import SwiftUI

enum ClothesFilter: String, CaseIterable, Identifiable {
    case available, tooSmall, later, stored, passOn, broken, all

    var id: String { rawValue }

    var name: String {
        switch self {
        case .available: "Käytössä ja varastossa"
        case .tooSmall: "Jäänyt pieneksi"
        case .later: "Odottaa kasvamista"
        case .stored: "Varastossa"
        case .passOn: "Myyntiin tai kiertoon"
        case .broken: "Rikki"
        case .all: "Kaikki"
        }
    }

    func includes(_ garment: Garment, child: Child) -> Bool {
        switch self {
        case .available: garment.state.isAvailable
        case .tooSmall: garment.state == .outgrown || (garment.state.isAvailable && child.fit(garment) == .tooSmall)
        case .later: garment.state.isAvailable && child.fit(garment) == .later
        case .stored: garment.state == .stored
        case .passOn: garment.state == .passOn
        case .broken: garment.state == .broken
        case .all: true
        }
    }
}

struct ClothesView: View {
    let child: Child
    @Environment(WardrobeStore.self) private var store
    @State private var filter = ClothesFilter.available
    @State private var group: ClothingGroup?
    @State private var search = ""
    @State private var capture: CaptureStart?
    @State private var measures = false

    var body: some View {
        let mine = store.wardrobe.garments.filter { $0.childID == child.id }
        let shown = mine.filter { filter.includes($0, child: child) && $0.matches(search) }
        let groups = Dictionary(grouping: shown, by: \.type.group)
        let outgrown = store.wardrobe.outgrown(child)

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !outgrown.isEmpty, filter == .available, search.isEmpty {
                        OutgrownBanner(count: outgrown.count) { filter = .tooSmall } move: {
                            store.setState(.outgrown, of: Set(outgrown.map(\.id)))
                        }
                    }
                    if filter == .available, search.isEmpty { measuringBanner }
                    if groups.count > 1 { chips(groups) }
                    ForEach(ClothingGroup.allCases.filter { groups[$0] != nil && (group == nil || groups[group!] == nil || group == $0) }) { group in
                        let garments = (groups[group] ?? []).sorted { ($0.type.name, $1.added) < ($1.type.name, $0.added) }
                        VStack(alignment: .leading, spacing: 10) {
                            Label("\(group.name) · \(garments.reduce(0) { $0 + $1.count })", systemImage: group.icon).font(.headline)
                            GarmentGrid(garments: garments)
                        }
                    }
                }
                .padding()
            }
            .overlay {
                if mine.isEmpty {
                    ContentUnavailableView {
                        Label("Ei vielä vaatteita", systemImage: "camera")
                    } description: {
                        Text("Kuvaa vaatteet yksitellen tai monta samaan kuvaan. Ota kokolappu mukaan, niin tekoäly lukee koon.")
                    } actions: {
                        Button("Kuvaa vaatteita") { capture = .camera }.buttonStyle(.borderedProminent)
                    }
                } else if shown.isEmpty {
                    ContentUnavailableView("Ei vaatteita tällä rajauksella", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
            .navigationTitle("Vaatteet")
            .searchable(text: $search, prompt: "Hae vaatteista")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ChildMenu(child: child) }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Rajaa", systemImage: filter == .available ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") {
                        Picker("Näytä", selection: $filter) { ForEach(ClothesFilter.allCases) { Text($0.name).tag($0) } }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Lisää vaatteita", systemImage: "plus") {
                        Button("Ota kuvia", systemImage: "camera") { capture = .camera }
                        Button("Valitse kuvista", systemImage: "photo.on.rectangle") { capture = .library }
                    }
                }
            }
            .sheet(isPresented: $measures) { MeasureView(child: child) }
            .fullScreenCover(item: $capture) { CaptureView(child: child, start: $0) }
        }
    }

    @ViewBuilder private var measuringBanner: some View {
        let small = store.wardrobe.gettingSmall(child).count
        let isGettingSmall = small > 0 && child.outgrows.map { $0 <= .now } == true
        if isGettingSmall || child.isMeasuringDue() {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isGettingSmall ? "Vaatteet käyvät pian pieniksi" : "On aika mitata").font(.headline)
                    if isGettingSmall {
                        Text("Kokoa \(child.size) tai pienempiä: \(small)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Mittaa") { measures = true }.buttonStyle(.borderedProminent)
            }
            .padding()
            .background(.quaternary, in: .rect(cornerRadius: 16))
        }
    }

    private func chips(_ groups: [ClothingGroup: [Garment]]) -> some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(ClothingGroup.allCases.filter { groups[$0] != nil }) { item in
                    Button(item.name) { group = group == item ? nil : item }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .tint(group == item ? Color.accentColor : Color.secondary)
                        .accessibilityAddTraits(group == item ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

private struct OutgrownBanner: View {
    let count: Int
    let show: () -> Void
    let move: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(count == 1 ? "1 vaate on jäänyt pieneksi" : "\(count) vaatetta on jäänyt pieneksi").font(.headline)
            HStack {
                Button("Katso", action: show)
                Button("Merkitse pieneksi jääneiksi", action: move)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.orange.opacity(0.15), in: .rect(cornerRadius: 16))
    }
}
