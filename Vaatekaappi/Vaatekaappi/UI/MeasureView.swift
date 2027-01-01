import SwiftUI

/// Takes the child's measurements and suggests the sizes they mean.
struct MeasureView: View {
    @State var child: Child
    @Environment(WardrobeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var height: Double?
    @State private var foot: Double?

    private var isValid: Bool {
        guard let height, (40...200).contains(height) else { return false }
        return foot.map { (7...32).contains($0) } ?? true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Pituus, cm") { TextField("103,5", value: $height, format: .number).multilineTextAlignment(.trailing).keyboardType(.decimalPad) }
                    LabeledContent("Jalan pituus, cm") { TextField("16,5", value: $foot, format: .number).multilineTextAlignment(.trailing).keyboardType(.decimalPad) }
                } footer: {
                    if let latest = child.latest {
                        Text("Viimeksi \(latest.date.formatted(Date.FormatStyle(date: .numeric, locale: Locale(identifier: "fi_FI")))): \(latest.height.formatted()) cm. Jalan pituuden voi jättää tyhjäksi.")
                    } else {
                        Text("Jalan pituuden voi jättää tyhjäksi.")
                    }
                }
                Section {
                    Picker("Vaatekoko", selection: $child.size) { ForEach(Size.bodySizes, id: \.self) { Text("\($0) cm").tag($0) } }
                    Picker("Kengänkoko", selection: $child.shoeSize) { ForEach(Size.shoeSizes, id: \.self) { Text("\($0)").tag($0) } }
                } footer: {
                    Text("Koot päivittyvät mitoista. Muuta niitä, jos lapsi käyttää muuta kokoa.")
                }
                let small = store.wardrobe.outgrown(child).count
                if small > 0 {
                    Section { Label(small == 1 ? "1 vaate jää pieneksi" : "\(small) vaatetta jää pieneksi", systemImage: "arrow.up.right").foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Mitat: \(child.name)")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: height) { if isValid, let height { child.size = Size.body(height: height) } }
            .onChange(of: foot) { if isValid, let foot { child.shoeSize = Size.shoe(foot: foot) } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Peruuta") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tallenna") {
                        guard let height else { return }
                        child.measurements.append(BodyMeasurement(height: height, foot: foot))
                        store.save(child)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}
