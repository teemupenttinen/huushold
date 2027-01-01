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
                AISection()
            }
            .navigationTitle("Asetukset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Valmis") { dismiss() } }
            .sheet(isPresented: $adding) { ChildEditor(child: Child(), isNew: true) }
            .sheet(item: $editing) { ChildEditor(child: $0, isNew: false) }
        }
    }
}

/// Which AI recognises the clothes, and how to reach it.
private struct AISection: View {
    @Environment(AIService.self) private var ai
    @State private var typed = ""
    @State private var problem: String?
    @State private var bridgeAnswers = false

    var body: some View {
        @Bindable var ai = ai
        Section {
            Picker("Tekoäly", selection: $ai.source) { ForEach(AIService.Source.allCases) { Text($0.name).tag($0) } }
            switch ai.source {
            case .mac: mac(address: $ai.address)
            case .openAI: openAI(model: $ai.model)
            }
            if let problem { Text(problem).foregroundStyle(.red) }
        } header: {
            Text("Tekoäly")
        } footer: {
            Text(ai.source == .mac
                ? "Käynnistä silta Macilla: python3 Tools/claude-bridge.py --host 0.0.0.0. Puhelimen pitää olla samassa Wi-Fissä. Kuvat kulkevat Macillesi ja sieltä Claudelle sillä tilillä, jolla Macin claude-komento on kirjautunut. Kuvaa vain vaatteet, ei lasta. Arvioon lähtevät lapsen ikä ja koot sekä vaateluettelo, ei nimeä."
                : "Kuvat lähetetään OpenAI:lle, joten kuvaa vain vaatteet, ei lasta. Arvioon lähtevät lapsen ikä ja koot sekä vaateluettelo, ei nimeä. Käyttö laskutetaan OpenAI-tililtäsi. Avain pysyy tämän iPhonen avainnipussa.")
        }
        .onChange(of: ai.source) { problem = nil }
        .onChange(of: ai.address) {
            problem = nil
            bridgeAnswers = false
        }
    }

    @ViewBuilder private func mac(address: Binding<String>) -> some View {
        LabeledContent("Macin osoite") {
            TextField("oma-mac.local", text: address)
                .multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
        }
        Button {
            Task {
                problem = await ai.checkBridge()
                bridgeAnswers = problem == nil
            }
        } label: {
            if ai.checking {
                ProgressView()
            } else if bridgeAnswers {
                Label("Yhteys toimii", systemImage: "checkmark.circle.fill")
            } else {
                Text("Kokeile yhteyttä")
            }
        }
        .disabled(ai.address.isEmpty || ai.checking)
    }

    @ViewBuilder private func openAI(model: Binding<String>) -> some View {
        if ai.hasKey {
            LabeledContent("Avain", value: ai.hint)
            LabeledContent("Malli") {
                TextField(AIRequest.suggestedModel, text: model)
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
            Link("Hae avain OpenAI:lta", destination: AIService.keysURL)
        }
    }
}

struct ChildEditor: View {
    @State var child: Child
    let isNew: Bool
    @Environment(WardrobeStore.self) private var store
    @Environment(Reminders.self) private var reminders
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
                Section {
                    Picker("Muistuta mittaamaan", selection: $child.rhythm) { ForEach(MeasuringRhythm.allCases) { Text($0.name).tag($0) } }
                } footer: {
                    if reminders.denied, child.rhythm != .never {
                        Text("Ilmoitukset on estetty. Salli ne iPhonen asetuksissa kohdassa Vaatekaappi.").foregroundStyle(.red)
                    } else {
                        Text("Saat ilmoituksen myös, kun vaatteet ovat mittojen ja arvioidun kasvun mukaan käymässä pieniksi.")
                    }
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
