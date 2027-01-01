import AVFoundation
import PhotosUI
import Speech
import SwiftUI
import UniformTypeIdentifiers
import Vision
import VisionKit

/// Voice and attachments only edit the draft. The containing screen decides when to send it.
struct DictationButton: View {
    @Binding var text: String
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var session = DictationSession()

    var body: some View {
        Button {
            if session.listening {
                session.finish()
            } else {
                session.begin(draft: $text)
            }
        } label: {
            ZStack {
                Circle().fill(session.listening ? Color.check : .clear)
                if session.waiting {
                    ProgressView().tint(Color.ink)
                } else {
                    Image(systemName: session.listening ? "stop.fill" : "mic")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(session.listening ? Color.paper : Color.ink)
                }
            }
            .frame(width: 40, height: 40).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(session.waiting)
        .accessibilityLabel(session.listening ? "Stop dictation" : "Dictate on this device")
        .onChange(of: text) { _, value in session.draftChanged(value) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || (phase != .active && session.listening) { session.cancel() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            if session.listening { session.cancel() }
        }
        .onDisappear { session.cancel() }
        .alert(
            "Dictation",
            isPresented: Binding(
                get: { session.problem != nil }, set: { if !$0 { session.problem = nil } }
            )
        ) {
            if session.needsPermission {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.problem ?? "")
        }
    }
}

/// What has been heard so far. The recogniser starts its text over after a pause, so what came before is kept here.
struct Heard: Equatable {
    /// Earlier stretches, which no longer change.
    private(set) var settled = ""
    /// The one being spoken. The recogniser still rewords it.
    private(set) var current = ""
    private var paused = false

    var text: String { [settled, current].filter { !$0.isEmpty }.joined(separator: " ") }

    /// `paused` when the recogniser says the speaker stopped for a moment.
    mutating func hear(_ value: String, paused now: Bool = false) {
        let value = value.trimmed
        guard !value.isEmpty else { return }
        if startsOver(value) { settle() }
        current = value
        paused = now
    }

    mutating func settle() {
        settled = text
        current = ""
        paused = false
    }

    /// Rewording keeps the beginning and about the same length. Something new is short, and starts with other words.
    private func startsOver(_ value: String) -> Bool {
        let (old, new) = (Self.words(current), Self.words(value))
        guard let first = old.first else { return false }
        let goesOn = first == new.first && new.count * 2 > old.count
        return !goesOn && (paused || new.count * 2 < old.count)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

@MainActor @Observable
final class DictationSession {
    private(set) var listening = false
    private(set) var waiting = false
    private(set) var needsPermission = false
    var problem: String?
    private var generation = UUID()
    private var lastDraft: String?
    private var audioEngine: AVAudioEngine?
    private var audioTap: AudioTap?
    private var recognizer: SFSpeechRecognizer?
    private var transcription: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var activated = false
    /// Goes on through pauses until it's told to finish, for minutes if need be.
    private var long = false
    private var heard = Heard()
    /// The recogniser works in segments when listening for long. Only the latest one's answers count.
    private var segment = UUID()
    /// Segments in a row that ended at once.
    private var failures = 0
    /// The microphone was taken or changed, so nothing is heard any more.
    var stalled: Bool { listening && audioEngine?.isRunning == false }

    /// `wanted` is asked again once permissions are settled, for a recording that only lasts while a button is held.
    func begin(draft: Binding<String>, wanted: @escaping () -> Bool = { true }) {
        guard !waiting && !listening else { return }
        guard let recognizer = Self.recognizer() else {
            needsPermission = false
            problem = String(localized: "On-device speech recognition is unavailable for this language. You can type instead.")
            return
        }
        let id = UUID()
        generation = id
        waiting = true
        needsPermission = false
        long = false
        Task {
            let speech = await withCheckedContinuation { continuation in
                // The answer comes on a background queue. Without @Sendable the closure belongs to the main actor, and the app stops.
                SFSpeechRecognizer.requestAuthorization { @Sendable in continuation.resume(returning: $0) }
            }
            guard generation == id else { return }
            if speech != .authorized {
                permissionError(String(localized: "Allow speech recognition in Settings to use dictation."))
                return
            }
            let microphone = await AVAudioApplication.requestRecordPermission()
            guard generation == id else { return }
            guard microphone else {
                permissionError(String(localized: "Allow microphone access in Settings to use dictation."))
                return
            }
            guard UIApplication.shared.applicationState != .background, wanted() else {
                cancel()
                return
            }
            do {
                try record(recognizer, id: id, draft: draft)
            } catch {
                cancel()
                problem = String(localized: "The microphone is unavailable. Try again when your audio input is available.")
            }
        }
    }

    /// The app's language when this iPhone can recognise it by itself, or else the next of the iPhone's own languages it can.
    private static func recognizer() -> SFSpeechRecognizer? {
        let supported = SFSpeechRecognizer.supportedLocales()
        return ([Locale.current.identifier] + Locale.preferredLanguages).lazy.map(Locale.init(identifier:)).compactMap { wanted in
            // The region can be one the language has no recogniser for, such as Finnish in the United States.
            let same = supported.filter { $0.language.languageCode == wanted.language.languageCode }.sorted { $0.identifier < $1.identifier }
            let best = same.first { $0.region == wanted.region } ?? same.first
            return best.flatMap(SFSpeechRecognizer.init(locale:))
        }.first(where: \.supportsOnDeviceRecognition)
    }

    private func permissionError(_ message: String) {
        cancel()
        needsPermission = true
        problem = message
    }

    private func record(_ recognizer: SFSpeechRecognizer, id: UUID, draft: Binding<String>) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true)
        activated = true
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
        self.recognizer = recognizer
        let tap = AudioTap()
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
            tap.append(buffer)
        }
        audioTap = tap
        audioEngine = engine
        let original = draft.wrappedValue
        lastDraft = original
        heard = Heard()
        failures = 0
        transcribe(id: id, draft: draft, original: original)
        engine.prepare()
        try engine.start()
        waiting = false
        listening = true
        guard !long else { return }
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(55))
            guard !Task.isCancelled, self?.generation == id else { return }
            self?.finish()
        }
    }

    /// Recognises what the microphone hears from here on, until the recogniser says it's done.
    private func transcribe(id: UUID, draft: Binding<String>, original: String) {
        guard let recognizer, let audioTap else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        audioTap.move(to: request)
        let segment = UUID()
        self.segment = segment
        let started = Date()
        let prefix = original.isEmpty || original.last?.isWhitespace == true ? original : original + " "
        // Capture the SwiftUI binding only inside this main-actor closure.
        let deliver: @MainActor @Sendable (String?, Bool, Bool, Bool) -> Void = { [weak self] value, paused, final, failed in
            guard let self, self.generation == id, self.segment == segment else { return }
            guard draft.wrappedValue == self.lastDraft else {
                self.cancel()
                return
            }
            if let value, !value.isEmpty {
                self.heard.hear(value, paused: paused)
                let text = prefix + (self.long ? self.heard.text : value)
                self.lastDraft = text
                draft.wrappedValue = text
            }
            guard failed || final else { return }
            if self.long, self.listening {
                self.heard.settle()
                self.goOn(id: id, draft: draft, original: original, quick: Date().timeIntervalSince(started) < 1)
                return
            }
            let heardSpeech = self.lastDraft != original || self.long
            self.cancel()
            if !heardSpeech { self.problem = String(localized: "No speech was recognized. Try again or type your message.") }
        }
        transcription = recognizer.recognitionTask(with: request) { @Sendable result, error in
            let value = result?.bestTranscription.formattedString
            // Comes with the last words before a pause.
            let paused = result?.speechRecognitionMetadata != nil
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in deliver(value, paused, final, failed) }
        }
    }

    /// The next segment, with the microphone still on. A recogniser that keeps failing isn't asked for ever.
    private func goOn(id: UUID, draft: Binding<String>, original: String, quick: Bool) {
        failures = quick ? failures + 1 : 0
        guard failures < 6 else {
            cancel()
            problem = String(localized: "Listening stopped. What you said is safe, and you can go on or type.")
            return
        }
        guard quick else { return transcribe(id: id, draft: draft, original: original) }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard generation == id, listening else { return }
            transcribe(id: id, draft: draft, original: original)
        }
    }

    /// From now on it goes on through pauses, without a time limit. What was already heard stays.
    func keepListening() {
        guard listening || waiting else { return }
        long = true
        timeout?.cancel()
        timeout = nil
    }

    func draftChanged(_ draft: String) {
        if let lastDraft, draft != lastDraft { cancel() }
    }

    func finish() {
        guard listening else { return }
        listening = false
        waiting = true
        stopAudio()
        timeout?.cancel()
        let id = generation
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled && self?.generation == id { self?.cancel() }
        }
    }

    func cancel() {
        generation = UUID()
        timeout?.cancel()
        timeout = nil
        stopAudio()
        transcription?.cancel()
        transcription = nil
        recognizer = nil
        lastDraft = nil
        waiting = false
        listening = false
        long = false
    }

    private func stopAudio() {
        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            audioEngine = nil
        }
        audioTap?.move(to: nil)
        audioTap = nil
        if activated {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            activated = false
        }
    }

    /// Where the microphone's sound goes. The audio engine appends on its own thread, and the request changes on the main actor.
    private final class AudioTap: @unchecked Sendable {
        private let lock = NSLock()
        private var request: SFSpeechAudioBufferRecognitionRequest?

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            defer { lock.unlock() }
            request?.append(buffer)
        }

        func move(to next: SFSpeechAudioBufferRecognitionRequest?) {
            lock.lock()
            defer { lock.unlock() }
            request?.endAudio()
            request = next
        }
    }
}

struct TextAttachmentButton: View {
    @Binding var text: String
    /// When set, photos can also go to OpenAI as images, not only as recognised text.
    var images: Binding<[Data]>? = nil
    @State private var pickPhoto = false
    @State private var scanning = false
    @State private var pickImages = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var preparing = false
    @State private var pickFile = false
    @State private var photo: PhotosPickerItem?
    @State private var file: URL?
    @State private var problem: String?

    private var reading: Bool { photo != nil || file != nil || preparing }

    var body: some View {
        Menu {
            if images != nil {
                if VNDocumentCameraViewController.isSupported {
                    Button("Scan a document", systemImage: "doc.viewfinder") { scanning = true }
                }
                Button("Choose photos", systemImage: "photo.on.rectangle") { pickImages = true }
                Divider()
            }
            Button("Read text from a photo", systemImage: "photo") { pickPhoto = true }
            Button("Import text file", systemImage: "doc.plaintext") { pickFile = true }
        } label: {
            ZStack {
                if reading {
                    ProgressView().tint(Color.violet)
                } else {
                    Image(systemName: "plus").foregroundStyle(Color.ink)
                        .font(.system(size: 17, weight: .regular))
                }
            }
            .frame(width: 40, height: 40).contentShape(Circle())
        }
        .disabled(reading)
        .accessibilityLabel("Add text from a photo or file")
        .photosPicker(isPresented: $pickPhoto, selection: $photo, matching: .images)
        .photosPicker(
            isPresented: $pickImages, selection: $picked, maxSelectionCount: Self.maxImages, matching: .images)
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { pages in
                scanning = false
                add(pages.compactMap { $0.jpegData(compressionQuality: 0.9) })
            }
            .ignoresSafeArea()
        }
        // Keep the original bindings for the entire import. A view-bound .task
        // would be cancelled on switching chats or clearing the selection.
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            preparing = true
            Task {
                var loaded: [Data] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) { loaded.append(data) }
                }
                add(loaded)
            }
        }
        .fileImporter(isPresented: $pickFile, allowedContentTypes: [.plainText]) { result in
            switch result {
            case .success(let url): file = url
            case .failure: problem = String(localized: "The file couldn’t be opened.")
            }
        }
        .onChange(of: photo) { _, photo in
            guard let photo else { return }
            Task {
                defer { self.photo = nil }
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadUnknown)
                    }
                    var request = RecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.automaticallyDetectsLanguage = true
                    let lines = try await request.perform(on: data)
                    insert(lines.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
                } catch {
                    if !Task.isCancelled { problem = String(localized: "Couldn’t read this photo. Try a clear photo of the text.") }
                }
            }
        }
        .onChange(of: file) { _, file in
            guard let file else { return }
            Task {
                defer { self.file = nil }
                do {
                    insert(try await Self.readFile(file))
                } catch {
                    if !Task.isCancelled { problem = String(localized: "Choose a UTF-8 text file smaller than 64 KB.") }
                }
            }
        }
        .alert(
            "Add text",
            isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    nonisolated static let maxImages = 4

    private func add(_ raw: [Data]) {
        guard let images, !raw.isEmpty else { preparing = false; return }
        preparing = true
        Task {
            let prepared = await Task.detached { raw.compactMap(AskRunner.prepare) }.value
            preparing = false
            let room = Self.maxImages - images.wrappedValue.count
            if prepared.count > room { problem = String(localized: "Up to \(Self.maxImages) photos at a time.") }
            images.wrappedValue += prepared.prefix(max(room, 0))
        }
    }

    nonisolated private static func readFile(_ url: URL) async throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 65_536), data.count < 65_536,
            let value = String(data: data, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    private func insert(_ value: String) {
        guard !Task.isCancelled else { return }
        let contents = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contents.isEmpty else {
            problem = String(localized: "No text found. Try a clearer image or another file.")
            return
        }
        text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + contents
    }
}


/// The system document camera: finds the page edges and straightens them.
private struct DocumentScanner: UIViewControllerRepresentable {
    var done: ([UIImage]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(done: @escaping ([UIImage]) -> Void) { self.done = done }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            done((0..<min(scan.pageCount, TextAttachmentButton.maxImages)).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            done([])
        }
    }
}

/// Thumbnails of photos waiting to be sent, each with a remove button.
struct PhotoTray: View {
    @Binding var images: [Data]

    var body: some View {
        if !images.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(images.enumerated()), id: \.offset) { index, data in
                        ZStack(alignment: .topTrailing) {
                            if let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            Button {
                                images.remove(at: index)
                            } label: {
                                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                    .foregroundStyle(Color.paper, Color.ink).font(.system(size: 20))
                            }
                            .offset(x: 6, y: -6)
                            .accessibilityLabel("Remove photo \(index + 1)")
                        }
                    }
                }.padding(.top, 6).padding(.trailing, 6)
            }
            .accessibilityIdentifier("photos.tray")
        }
    }
}
