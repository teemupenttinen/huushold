import SwiftUI

struct ListsView: View {
    let child: Child
    @Environment(WardrobeStore.self) private var store
    @State private var adding = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.wardrobe.lists) { list in
                    NavigationLink(value: list.id) {
                        LabeledContent(list.name, value: "\(store.wardrobe.garments.count { $0.listIDs.contains(list.id) })")
                    }
                }
                .onDelete { offsets in
                    for list in offsets.map({ store.wardrobe.lists[$0] }) { store.delete(list) }
                }
            }
            .overlay {
                if store.wardrobe.lists.isEmpty {
                    ContentUnavailableView {
                        Label("Ei listoja", systemImage: "list.bullet")
                    } description: {
                        Text("Kokoa vaatteita omiin listoihin, kuten Päiväkotiin, Mökille tai Myyntiin.")
                    } actions: {
                        Button("Uusi lista") { adding = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Listat")
            .navigationDestination(for: UUID.self) { ListView(id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ChildMenu(child: child) }
                ToolbarItem(placement: .topBarTrailing) { Button("Uusi lista", systemImage: "plus") { adding = true } }
            }
            .alert("Uusi lista", isPresented: $adding) {
                TextField("Nimi", text: $name)
                Button("Peruuta", role: .cancel) { name = "" }
                Button("Lisää") {
                    store.addList(name)
                    name = ""
                }
            }
        }
    }
}

private struct ListView: View {
    let id: UUID
    @Environment(WardrobeStore.self) private var store
    @State private var choosing = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        if let list = store.wardrobe.lists.first(where: { $0.id == id }) {
            let garments = store.wardrobe.garments.filter { $0.listIDs.contains(id) }
            ScrollView { GarmentGrid(garments: garments).padding() }
                .overlay {
                    if garments.isEmpty {
                        ContentUnavailableView {
                            Label("Lista on tyhjä", systemImage: "tshirt")
                        } actions: {
                            Button("Valitse vaatteet") { choosing = true }.buttonStyle(.borderedProminent)
                        }
                    }
                }
                .navigationTitle(list.name)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Muokkaa", systemImage: "ellipsis.circle") {
                            Button("Valitse vaatteet", systemImage: "checklist") { choosing = true }
                            Button("Nimeä uudelleen", systemImage: "pencil") {
                                name = list.name
                                renaming = true
                            }
                        }
                    }
                }
                .alert("Listan nimi", isPresented: $renaming) {
                    TextField("Nimi", text: $name)
                    Button("Peruuta", role: .cancel) {}
                    Button("Tallenna") { store.rename(list, to: name) }
                }
                .sheet(isPresented: $choosing) { MemberPicker(list: list, chosen: Set(garments.map(\.id))) }
        }
    }
}

private struct MemberPicker: View {
    let list: ClothesList
    @State var chosen: Set<UUID>
    @Environment(WardrobeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List(store.wardrobe.garments.filter { $0.matches(search) }) { garment in
                let isChosen = chosen.contains(garment.id)
                Button {
                    if isChosen { chosen.remove(garment.id) } else { chosen.insert(garment.id) }
                } label: {
                    HStack {
                        FilePhoto(url: garment.photoID.map(store.thumbnailURL)).frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading) {
                            Text(garment.title)
                            Text([store.wardrobe.children.first { $0.id == garment.childID }?.name ?? "", garment.size].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(.tint)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
            .searchable(text: $search, prompt: "Hae vaatteista")
            .navigationTitle(list.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Peruuta") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tallenna") {
                        store.setMembers(chosen, of: list)
                        dismiss()
                    }
                }
            }
        }
    }
}
