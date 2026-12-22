import SwiftUI
import UIKit

/// Writing one note. Opened from the note button, above whatever screen is showing.
struct DevNoteEditor: View {
    let screen: String
    let image: UIImage?
    let close: () -> Void
    @State private var notes = DevNotes.shared
    @State private var kind = DevNote.Kind.bug
    @State private var text = ""
    @State private var attach = true
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Kind", selection: $kind) {
                        ForEach(DevNote.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                Section {
                    TextField("What’s wrong, or what should change?", text: $text, axis: .vertical)
                        .lineLimit(4...12).focused($focused)
                        .accessibilityIdentifier("devnotes.text")
                } footer: {
                    Text("Where: \(screen)")
                }
                if let image {
                    Section {
                        Toggle("Attach screenshot", isOn: $attach).accessibilityIdentifier("devnotes.attach")
                        if attach {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                Section {
                    NavigationLink {
                        DevNotesView()
                    } label: {
                        Label("All notes (\(notes.notes.count))", systemImage: "list.bullet.clipboard")
                    }
                    .accessibilityIdentifier("devnotes.all")
                }
            }
            .scrollContentBackground(.hidden).background(Color.snow)
            .navigationTitle("Note").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        notes.add(kind: kind, text: text, screen: screen, image: attach ? image : nil)
                        close()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("devnotes.save")
                }
            }
            .onAppear { focused = true }
        }
    }
}

/// The saved notes, with copy and share for pasting them into a conversation.
struct DevNotesView: View {
    @State private var notes = DevNotes.shared
    @State private var copied = false
    @State private var clearing = false
    @State private var sharing: [Any]?

    var body: some View {
        List {
            if notes.notes.isEmpty {
                ContentUnavailableView(
                    "No notes yet", systemImage: "ladybug",
                    description: Text("Turn on the note button in Settings, then tap it on any screen.")
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    Button(copied ? "Copied" : "Copy all as text", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = notes.report(environment: DevNotes.environment())
                        copied = true
                    }
                    .accessibilityIdentifier("devnotes.copy")
                    Button("Share with screenshots", systemImage: "square.and.arrow.up") {
                        sharing = [notes.report(environment: DevNotes.environment())] + notes.shareFiles()
                    }
                    .accessibilityIdentifier("devnotes.share")
                } footer: {
                    Text("Notes stay on this iPhone. Paste them to whoever fixes the app, then clear them.")
                }
                Section(notes.notes.count == 1 ? "1 note" : "\(notes.notes.count) notes") {
                    ForEach(Array(notes.notes.enumerated()), id: \.element.id) { offset, note in
                        DevNoteRow(number: offset + 1, note: note, image: notes.image(note))
                            .swipeActions {
                                Button("Delete", role: .destructive) { notes.delete(note.id) }
                            }
                            .contextMenu {
                                Button("Copy", systemImage: "doc.on.doc") {
                                    UIPasteboard.general.string = "\(note.kind.rawValue) · Where: \(note.screen)\n\(note.text)"
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) { notes.delete(note.id) }
                            }
                    }
                }
                Section {
                    Button("Clear all notes", role: .destructive) { clearing = true }.foregroundStyle(.red)
                        .accessibilityIdentifier("devnotes.clear")
                }
            }
        }
        .scrollContentBackground(.hidden).background(Color.snow)
        .navigationTitle("Feedback notes").navigationBarTitleDisplayMode(.inline)
        .onChange(of: notes.notes) { copied = false }
        .confirmationDialog("Clear all \(notes.notes.count) notes?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear all", role: .destructive) { notes.clear() }
        }
        .sheet(isPresented: Binding(get: { sharing != nil }, set: { if !$0 { sharing = nil } })) {
            ActivitySheet(items: sharing ?? []).ignoresSafeArea()
        }
    }
}

private struct DevNoteRow: View {
    let number: Int
    let note: DevNote
    let image: UIImage?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(number). \(note.kind.rawValue)").font(.nest(13, .bold))
                    .foregroundStyle(note.kind == .bug ? Color.red : Color.violet)
                Text(note.text).font(.nest(15))
                Text(note.screen).font(.nest(12)).foregroundStyle(Color.muted)
                Text(note.date.formatted(date: .abbreviated, time: .shortened)).font(.nest(12)).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 46, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.vertical, 2)
    }
}

/// The system share sheet, for text together with image files.
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
