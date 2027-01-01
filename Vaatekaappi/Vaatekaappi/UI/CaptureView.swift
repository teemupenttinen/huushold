import AVFoundation
import PhotosUI
import SwiftUI

enum CaptureStart: String, Identifiable {
    case camera, library
    var id: String { rawValue }
}

/// Photos taken in one go, and what the AI found in each.
@MainActor @Observable
final class CaptureSession {
    struct Shot: Identifiable {
        enum State: Equatable { case waiting, reading, ready, failed(String) }
        let id = UUID()
        let photo: Data
        let thumbnail: Data
        var state = State.waiting
        var garments: [Garment] = []
    }

    private(set) var shots: [Shot] = []
    /// Photos still being resized.
    private(set) var preparing = 0
    private let child: UUID
    private let ai: AIService

    init(child: UUID, ai: AIService) {
        self.child = child
        self.ai = ai
    }

    var count: Int { shots.reduce(0) { $0 + $1.garments.count } }
    var isBusy: Bool { preparing > 0 || shots.contains { $0.state == .waiting || $0.state == .reading } }

    func add(_ data: Data) async {
        preparing += 1
        let sizes = await Task.detached { PhotoSize.prepare(data) }.value
        preparing -= 1
        guard let sizes else { return }
        var shot = Shot(photo: sizes.photo, thumbnail: sizes.thumbnail)
        if !ai.isReady {
            shot.state = .ready
            shot.garments = [Garment(childID: child)]
        }
        shots.append(shot)
        readNext()
    }

    /// Reads three photos at a time, so a big pile doesn't run into a rate limit or overload the Mac.
    private func readNext() {
        guard shots.count(where: { $0.state == .reading }) < 3, let index = shots.firstIndex(where: { $0.state == .waiting }) else { return }
        shots[index].state = .reading
        let (id, photo) = (shots[index].id, shots[index].photo)
        Task {
            let result: Result<[Garment], any Error>
            do { result = .success(try await ai.recognise(photo, child: child)) } catch { result = .failure(error) }
            if let index = shots.firstIndex(where: { $0.id == id }) {
                switch result {
                case .success(let garments):
                    shots[index].garments += garments
                    shots[index].state = .ready
                case .failure(let error): shots[index].state = .failed(error.localizedDescription)
                }
            }
            readNext()
        }
        readNext()
    }

    func retry(_ id: UUID) {
        guard let index = shots.firstIndex(where: { $0.id == id }) else { return }
        shots[index].state = .waiting
        readNext()
    }

    func addByHand(to id: UUID) {
        guard let index = shots.firstIndex(where: { $0.id == id }) else { return }
        shots[index].garments.append(Garment(childID: child))
        shots[index].state = .ready
    }

    func update(_ garment: Garment) {
        for shot in shots.indices {
            if let index = shots[shot].garments.firstIndex(where: { $0.id == garment.id }) { shots[shot].garments[index] = garment }
        }
    }

    func remove(garment id: UUID) {
        for shot in shots.indices { shots[shot].garments.removeAll { $0.id == id } }
    }

    func remove(shot id: UUID) { shots.removeAll { $0.id == id } }

    /// Saves photo by photo. What couldn't be saved stays here. Returns true when nothing is left.
    func save(to store: WardrobeStore) -> Bool {
        for shot in shots where !shot.garments.isEmpty {
            guard store.add(shot.garments, photo: shot.photo, thumbnail: shot.thumbnail) else { return false }
            remove(shot: shot.id)
        }
        return shots.isEmpty
    }
}

enum PhotoSize {
    /// A photo sharp enough to read a label and a thumbnail for the grid. Drawing it again also drops its location.
    static func prepare(_ data: Data) -> (photo: Data, thumbnail: Data)? {
        guard let image = UIImage(data: data), let photo = resize(image, to: 1600, quality: 0.75), let thumbnail = resize(image, to: 480, quality: 0.7)
        else { return nil }
        return (photo, thumbnail)
    }

    private static func resize(_ image: UIImage, to longest: CGFloat, quality: CGFloat) -> Data? {
        let scale = min(1, longest / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.jpegData(compressionQuality: quality)
    }
}

/// Take or choose photos, check what the AI found, and save.
struct CaptureView: View {
    let child: Child
    let start: CaptureStart
    @Environment(AIService.self) private var ai
    @State private var session: CaptureSession?

    var body: some View {
        NavigationStack {
            if let session { ReviewView(session: session, start: start) }
        }
        .onAppear { if session == nil { session = CaptureSession(child: child.id, ai: ai) } }
    }
}

private struct ReviewView: View {
    let session: CaptureSession
    let start: CaptureStart
    @Environment(WardrobeStore.self) private var store
    @Environment(AIService.self) private var ai
    @Environment(\.dismiss) private var dismiss
    @State private var hasStarted = false
    @State private var showsCamera = false
    @State private var showsLibrary = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var editing: Garment?
    @State private var confirmsDiscard = false
    @State private var showsSettings = false

    var body: some View {
        List {
            if !ai.isReady {
                Section {
                    Button("Yhdistä tekoäly", systemImage: "sparkles") { showsSettings = true }
                } footer: {
                    Text("Ilman tekoälyä valitset vaatteen ja koon itse.")
                }
            }
            ForEach(session.shots) { shot in
                Section { rows(shot) }
            }
            if session.preparing > 0 { ProgressView().frame(maxWidth: .infinity) }
            Section {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Ota lisää kuvia", systemImage: "camera") { showsCamera = true }
                }
                Button("Valitse kuvista", systemImage: "photo.on.rectangle") { showsLibrary = true }
            }
        }
        .navigationTitle("Tarkista vaatteet")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Peruuta") { if session.shots.isEmpty { dismiss() } else { confirmsDiscard = true } }
                    .confirmationDialog("Hylätäänkö kuvat?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                        Button("Hylkää", role: .destructive) { dismiss() }
                    }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(session.count == 0 ? "Tallenna" : "Tallenna \(session.count)") { if session.save(to: store) { dismiss() } }
                    .disabled(session.count == 0 || session.isBusy)
            }
        }
        .onAppear {
            // Closing the camera makes this view appear again.
            guard !hasStarted else { return }
            hasStarted = true
            if start == .camera, UIImagePickerController.isSourceTypeAvailable(.camera) { showsCamera = true } else { showsLibrary = true }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraView { data in Task { await session.add(data) } }
        }
        .photosPicker(isPresented: $showsLibrary, selection: $picked, maxSelectionCount: 30, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) { await session.add(data) }
                }
            }
        }
        .sheet(item: $editing) { garment in
            GarmentEditor(garment: garment) { session.update($0) } delete: { session.remove(garment: garment.id) }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .modifier(ProblemAlert())
    }

    @ViewBuilder private func rows(_ shot: CaptureSession.Shot) -> some View {
        HStack(spacing: 12) {
            if let image = UIImage(data: shot.thumbnail) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 10)).accessibilityHidden(true)
            }
            switch shot.state {
            case .waiting, .reading:
                ProgressView()
                Text("Tunnistetaan vaatteita…").foregroundStyle(.secondary)
            case .failed(let problem): Text(problem).font(.subheadline).foregroundStyle(.red)
            case .ready:
                Text(shot.garments.isEmpty ? "Kuvasta ei löytynyt vaatteita" : shot.garments.count == 1 ? "1 vaate" : "\(shot.garments.count) vaatetta")
                    .foregroundStyle(.secondary)
            }
        }
        .swipeActions { Button("Poista kuva", role: .destructive) { session.remove(shot: shot.id) } }

        ForEach(shot.garments) { garment in
            Button { editing = garment } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(garment.title)
                        Text([garment.type.name, garment.count > 1 ? "\(garment.count) kpl" : nil, garment.color.isEmpty ? nil : garment.color].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(garment.size.isEmpty ? "Lisää koko" : garment.size).foregroundStyle(garment.size.isEmpty ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .swipeActions { Button("Poista", role: .destructive) { session.remove(garment: garment.id) } }
        }

        if case .failed = shot.state { Button("Yritä uudelleen", systemImage: "arrow.clockwise") { session.retry(shot.id) } }
        if shot.state != .waiting, shot.state != .reading {
            Button("Lisää vaate tästä kuvasta", systemImage: "plus") { session.addByHand(to: shot.id) }
        }
    }
}

// MARK: Camera

/// Stays open between photos, so a whole pile can be photographed in one go.
private struct CameraView: View {
    let taken: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var shutter = Shutter()
    @State private var count = 0
    @State private var denied = [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video))

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            if denied {
                ContentUnavailableView {
                    Label("Kameraa ei voi käyttää", systemImage: "camera")
                } description: {
                    Text("Salli kamera iPhonen asetuksissa.")
                } actions: {
                    Button("Avaa asetukset") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                }
                .environment(\.colorScheme, .dark)
            } else {
                CameraPicker(shutter: shutter) { data in
                    count += 1
                    taken(data)
                }
                .ignoresSafeArea()
            }
            HStack {
                Text(count == 0 ? "" : count == 1 ? "1 kuva" : "\(count) kuvaa").frame(maxWidth: .infinity)
                Button { shutter.press() } label: {
                    Circle().fill(.white).frame(width: 68, height: 68).padding(5).overlay { Circle().stroke(.white, lineWidth: 3) }
                }
                .accessibilityLabel("Ota kuva")
                .opacity(denied ? 0 : 1)
                .disabled(denied)
                Button("Valmis") { dismiss() }.fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .foregroundStyle(.white)
            .padding(.bottom, 24)
        }
        .sensoryFeedback(.success, trigger: count)
        .task {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { denied = !(await AVCaptureDevice.requestAccess(for: .video)) }
        }
    }
}

@MainActor
private final class Shutter {
    weak var picker: UIImagePickerController?
    func press() { picker?.takePicture() }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let shutter: Shutter
    let taken: (Data) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(taken: taken) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.showsCameraControls = false
        picker.delegate = context.coordinator
        // The preview sits at the top without the system controls. Move it down, clear of the Dynamic Island.
        picker.cameraViewTransform = CGAffineTransform(translationX: 0, y: 80)
        shutter.picker = picker
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) { context.coordinator.taken = taken }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var taken: (Data) -> Void
        init(taken: @escaping (Data) -> Void) { self.taken = taken }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) else { return }
            taken(data)
        }
    }
}
