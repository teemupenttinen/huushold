import SwiftUI

/// Settings for a personal OpenAI API key and the model Ask Huushold uses with it.
struct OpenAIKeyView: View {
    @Environment(OpenAIKey.self) private var key
    @State private var typed = ""
    @State private var confirmRemove = false

    var body: some View {
        @Bindable var key = key
        Form {
            Section {
                if let hint = key.hint {
                    LabeledContent("Key on this iPhone", value: hint)
                        .accessibilityIdentifier("apikey.stored")
                } else {
                    SecureField("sk-…", text: $typed)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .textContentType(.password)
                        .accessibilityIdentifier("apikey.field")
                    Button("Save key") {
                        Task {
                            await key.save(typed)
                            if key.hasKey { typed = "" }
                        }
                    }
                    .disabled(typed.trimmed.isEmpty || key.busy)
                    .accessibilityIdentifier("apikey.save")
                }
                if key.busy { ProgressView("Checking with OpenAI…") }
                if let message = key.message {
                    Text(message).foregroundStyle(Color.violet).accessibilityIdentifier("apikey.message")
                }
            } header: {
                Text("Your OpenAI API key")
            } footer: {
                Text(
                    "Create a key at platform.openai.com. Questions you send with it are billed to that OpenAI account, not to a ChatGPT subscription. The key stays in this iPhone’s Keychain and is never shared with your household."
                )
            }

            if key.hasKey {
                Section {
                    if key.models.isEmpty {
                        TextField("Model", text: $key.model)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("apikey.model")
                    } else {
                        Picker("Model", selection: $key.model) {
                            ForEach(key.models, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                    }
                    Button("Use the suggested model (\(OpenAIKey.suggestedModel))") {
                        key.model = OpenAIKey.suggestedModel
                    }
                    .disabled(key.model == OpenAIKey.suggestedModel)
                } header: {
                    Text("Model")
                } footer: {
                    Text(
                        "Terra models answer quickly and cost around a cent or two a question. Luna and nano models cost less but may write weaker drafts. Larger models cost several times more."
                    )
                }

                Section {
                    Link("Usage and limits", destination: OpenAIKey.usageURL)
                    Link("Model prices", destination: OpenAIKey.pricingURL)
                    Link("Manage API keys", destination: OpenAIKey.keysURL)
                } footer: {
                    Text("Set a monthly budget for the key’s project so a mistake can’t cost much.")
                }

                Section {
                    Button("Remove key from this iPhone", role: .destructive) { confirmRemove = true }
                }
            }

            Section {
                Text(
                    "In Ask Huushold, open the ⋯ menu and choose “Use my OpenAI key” under “Answers from”. Huushold then adds, changes, completes and deletes tasks, notes, routines and memories for you, and lists every change under its reply with Undo. Each question sends that chat’s tasks, notes and archived notes, routines, areas and memory to OpenAI."
                )
                .font(.nest(14))
            }
        }
        .scrollContentBackground(.hidden).background(Color.snow)
        .tint(Color.violet)
        .navigationTitle("OpenAI API key")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { if key.hasKey && key.models.isEmpty { await key.refreshModels() } }
        .confirmationDialog(
            "Remove the API key from this iPhone?", isPresented: $confirmRemove, titleVisibility: .visible
        ) {
            Button("Remove key", role: .destructive) { key.remove() }
        } message: {
            Text("Ask Huushold goes back to answering on this iPhone. To stop the key working everywhere, delete it at platform.openai.com.")
        }
    }
}
