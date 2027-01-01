import SwiftUI

/// A photo from a file, loaded off the main thread.
struct FilePhoto: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "tshirt").font(.title).foregroundStyle(.secondary)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: url) {
                guard let url else { return }
                let data = await Task.detached { try? Data(contentsOf: url) }.value
                image = data.flatMap(UIImage.init(data:))
            }
    }
}

struct GarmentGrid: View {
    let garments: [Garment]
    @Environment(WardrobeStore.self) private var store
    @State private var editing: Garment?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], alignment: .leading, spacing: 16) {
            ForEach(garments) { garment in
                Button { editing = garment } label: { GarmentCard(garment: garment) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Picker("Tila", selection: Binding(get: { garment.state }, set: { store.setState($0, of: [garment.id]) })) {
                            ForEach(Garment.State.allCases) { Text($0.name).tag($0) }
                        }
                    }
            }
        }
        .sheet(item: $editing) { garment in
            GarmentEditor(garment: garment, photo: garment.photoID.map(store.photoURL)) { store.save($0) } delete: { store.delete(garment) }
        }
    }
}

struct GarmentCard: View {
    let garment: Garment
    @Environment(WardrobeStore.self) private var store

    private var tooSmall: Bool {
        garment.state.isAvailable && store.wardrobe.children.first { $0.id == garment.childID }?.fit(garment) == .tooSmall
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FilePhoto(url: garment.photoID.map(store.thumbnailURL))
                .aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    if garment.count > 1 {
                        Text("\(garment.count) kpl").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.regularMaterial, in: .capsule).padding(6)
                    }
                }
            Text(garment.title).font(.subheadline).lineLimit(2)
            Text(tooSmall ? "\(garment.size), pieni" : garment.size.isEmpty ? "Ei kokoa" : garment.size)
                .font(.caption).foregroundStyle(tooSmall ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            if garment.state != .inUse { Text(garment.state.name).font(.caption2).foregroundStyle(.secondary) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Edits a copy, and hands it back only when saved.
struct GarmentEditor: View {
    @State var garment: Garment
    var photo: URL?
    let save: (Garment) -> Void
    var delete: (() -> Void)?
    @Environment(WardrobeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false

    private var sizeHint: String {
        switch garment.type.sizing {
        case .body: "esim. 98/104"
        case .shoe: "esim. 27"
        case .free: "esim. 50–52"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let photo {
                    FilePhoto(url: photo).aspectRatio(4 / 3, contentMode: .fit).listRowInsets(EdgeInsets())
                }
                Section {
                    NavigationLink {
                        TypePicker(typeID: $garment.typeID)
                    } label: {
                        LabeledContent("Vaate", value: garment.type.name)
                    }
                    TextField("Nimi tai kuvaus", text: $garment.name)
                    LabeledContent("Koko") { TextField(sizeHint, text: $garment.size).multilineTextAlignment(.trailing).autocorrectionDisabled() }
                    Stepper("Määrä: \(garment.count)", value: $garment.count, in: 1...50)
                }
                Section {
                    LabeledContent("Väri") { TextField("–", text: $garment.color).multilineTextAlignment(.trailing) }
                    LabeledContent("Merkki") { TextField("–", text: $garment.brand).multilineTextAlignment(.trailing) }
                    Picker("Kunto", selection: $garment.condition) { ForEach(Garment.Condition.allCases) { Text($0.name).tag($0) } }
                    Picker("Tila", selection: $garment.state) { ForEach(Garment.State.allCases) { Text($0.name).tag($0) } }
                    if store.wardrobe.children.count > 1 {
                        Picker("Lapsi", selection: $garment.childID) { ForEach(store.wardrobe.children) { Text($0.name).tag($0.id) } }
                    }
                }
                if !store.wardrobe.lists.isEmpty {
                    Section("Listat") {
                        ForEach(store.wardrobe.lists) { list in
                            Toggle(list.name, isOn: Binding(
                                get: { garment.listIDs.contains(list.id) },
                                set: { if $0 { garment.listIDs.insert(list.id) } else { garment.listIDs.remove(list.id) } }))
                        }
                    }
                }
                Section { TextField("Muistiinpanot", text: $garment.notes, axis: .vertical) }
                if let delete {
                    Button("Poista vaate", role: .destructive) { confirmsDelete = true }
                        .confirmationDialog("Poistetaanko vaate?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                            Button("Poista", role: .destructive) {
                                delete()
                                dismiss()
                            }
                        }
                }
            }
            .navigationTitle(garment.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Peruuta") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tallenna") {
                        save(garment)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct TypePicker: View {
    @Binding var typeID: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let found = Dictionary(grouping: ClothingType.search(search), by: \.group)
        List {
            ForEach(ClothingGroup.allCases.filter { found[$0] != nil }) { group in
                Section(group.name) {
                    ForEach(found[group] ?? []) { type in
                        Button {
                            typeID = type.id
                            dismiss()
                        } label: {
                            HStack {
                                Text(type.name)
                                Spacer()
                                if type.id == typeID { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(type.id == typeID ? .isSelected : [])
                    }
                }
            }
        }
        .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Hae vaatetta")
        .navigationTitle("Vaate")
        .navigationBarTitleDisplayMode(.inline)
    }
}
