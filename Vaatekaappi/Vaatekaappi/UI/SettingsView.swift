import SwiftUI

struct SettingsView: View {
    @Environment(WardrobeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var editing: Child?

    var body: some View {
        NavigationStack {
            Form {
                Section("Lapset") {
                    ForEach(store.wardrobe.children) { child in
                        Button { editing = child } label: {
                            LabeledContent(child.name, value: "\(child.size) cm, kengät \(child.shoeSize)")
                        }
                        .tint(.primary)
                    }
                    Button("Lisää lapsi", systemImage: "plus") { adding = true }
                }
                KeySection()
            }
            .navigationTitle("Asetukset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Valmis") { dismiss() } }
            .sheet(isPresented: $adding) { ChildEditor(child: Child(), isNew: true) }
            .sheet(item: $editing) { ChildEditor(child: $0, isNew: false) }
        }
    }
}

/// The OpenAI key and the model it uses.
struct KeySection: View {
    @Environment(OpenAI.self) private var ai
    @State private var typed = ""
    @State private var problem: String?

    var body: some View {
        @Bindable var ai = ai
        Section {
            if ai.hasKey {
                LabeledContent("Avain", value: ai.hint)
                LabeledContent("Malli") {
                    TextField(AIRequest.suggestedModel, text: $ai.model)
                        .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Button("Poista avain", role: .destructive) { ai.removeKey() }
            } else {
                SecureField("sk-…", text: $typed).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    Task {
                        problem = await ai.save(typed)
                        if problem == nil { typed = "" }
                    }
                } label: {
                    if ai.checking { ProgressView() } else { Text("Tarkista ja tallenna") }
                }
                .disabled(typed.isEmpty || ai.checking)
                if let problem { Text(problem).foregroundStyle(.red) }
                Link("Hae avain OpenAI:lta", destination: OpenAI.keysURL)
            }
        } header: {
            Text("OpenAI-avain")
        } footer: {
            Text("Avaimella tekoäly tunnistaa vaatteet kuvista ja arvioi ostotarpeet. Ottamasi kuvat lähetetään silloin OpenAI:lle, joten kuvaa vain vaatteet, ei lasta. Arvioon lähtevät lapsen ikä ja koot sekä vaateluettelo, ei nimeä. Käyttö laskutetaan OpenAI-tililtäsi. Avain pysyy tämän iPhonen avainnipussa.")
        }
    }
}

struct ChildEditor: View {
    @State var child: Child
    let isNew: Bool
    @Environment(WardrobeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nimi", text: $child.name)
                Section {
                    Toggle("Syntymäpäivä", isOn: Binding(get: { child.birthday != nil }, set: { child.birthday = $0 ? .now : nil }))
                    if let birthday = child.birthday {
                        DatePicker("Päivä", selection: Binding(get: { birthday }, set: { child.birthday = $0 }), in: ...Date.now, displayedComponents: .date)
                    }
                }
                Section {
                    Picker("Vaatekoko", selection: $child.size) { ForEach(Size.bodySizes, id: \.self) { Text("\($0) cm").tag($0) } }
                    Picker("Kengänkoko", selection: $child.shoeSize) { ForEach(Size.shoeSizes, id: \.self) { Text("\($0)").tag($0) } }
                } footer: {
                    Text("Kun lapsi kasvaa, vaihda koko tähän. Sovellus näyttää silloin, mitkä vaatteet jäivät pieneksi ja mitä pitää ostaa.")
                }
                if !isNew {
                    Button("Poista lapsi ja vaatteet", role: .destructive) { confirmsDelete = true }
                        .confirmationDialog("Poistetaanko \(child.name) ja kaikki hänen vaatteensa?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                            Button("Poista", role: .destructive) {
                                store.delete(child)
                                dismiss()
                            }
                        }
                }
            }
            .navigationTitle(isNew ? "Uusi lapsi" : child.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Peruuta") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tallenna") {
                        child.name = child.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.save(child)
                        dismiss()
                    }
                    .disabled(child.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
