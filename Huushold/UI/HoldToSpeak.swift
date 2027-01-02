import SwiftUI

/// What's being said, with the microphone it comes from. Locking a recording hands this on, so nothing already heard is lost.
@MainActor @Observable
final class Dictated {
    let session = DictationSession()
    var text = ""
    /// Said by a UI test.
    private(set) var pretended = false
    @ObservationIgnored private var wanted = false

    var listening: Bool { pretended || session.listening }
    /// Listening, or about to.
    var active: Bool { listening || session.waiting }

    /// New words come after the text that's already there.
    func begin(long: Bool = false) {
        guard !active else { return }
        wanted = true
        session.problem = nil
        #if DEBUG
            if let said = Self.simulated {
                if text.isEmpty { text = said }
                pretended = true
                return
            }
        #endif
        session.begin(draft: Binding(get: { self.text }, set: { self.text = $0 })) { self.wanted }
        if long { session.keepListening() }
    }

    func keepListening() { session.keepListening() }

    /// The last words arrive a moment after the microphone stops.
    func finish() async {
        pretended = false
        wanted = false
        session.finish()
        for _ in 0..<80 where session.listening || session.waiting { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Stops at once. The text stays.
    func cancel() {
        wanted = false
        pretended = false
        session.cancel()
    }

    #if DEBUG
        /// What UI tests say, since a simulator in a test has nobody to listen to.
        private static var simulated: String? { ProcessInfo.processInfo.environment["UITEST_SPEECH"] }
    #endif
}

/// Speaking while the middle button is held. Letting go sends what was said to the connected AI, or makes suggestions of it without one; sliding aside drops it. Sliding up lets the finger go: the same recording goes on in `DumpView`.
@MainActor @Observable
final class HeldRecording {
    private(set) var words = Dictated()
    private(set) var holding = false
    private(set) var finishing = false
    var problem: String?
    @ObservationIgnored private var press: Task<Void, Never>?
    /// This press became a recording, so letting go isn't a tap.
    @ObservationIgnored private var recorded = false
    @ObservationIgnored private var releasedOnButton = false

    @ObservationIgnored private var slide: CGSize?

    var session: DictationSession { words.session }
    var text: String { words.text }
    var showing: Bool { holding || finishing }

    func pressed() {
        guard !showing else { return }
        recorded = false
        releasedOnButton = false
        press = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            start()
        }
    }

    private func start() {
        recorded = true
        holding = true
        words.text = ""
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        words.begin()
    }

    /// The finger moved while the button is down, or left the screen. True when it slid up far enough to lock the recording.
    func slid(_ now: CGSize?) -> Bool {
        let before = slide
        slide = now
        guard holding else { return false }
        guard let now else {
            // It was on its way up, but didn't get there. The button's action comes first if it was still on the button.
            if Self.goesUp(before) {
                Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    if holding, !releasedOnButton { cancel() }
                }
            }
            return false
        }
        return Self.locks(now)
    }

    nonisolated static func locks(_ slide: CGSize) -> Bool { slide.height < -64 && goesUp(slide) }
    private nonisolated static func goesUp(_ slide: CGSize?) -> Bool { slide.map { $0.height < -20 && abs($0.width) < -$0.height } ?? false }

    /// Hands the recording on, still listening. A new one takes its place here.
    func lock() -> Dictated {
        press?.cancel()
        holding = false
        let taken = words
        words = Dictated()
        taken.keepListening()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return taken
    }

    /// The button's own action. Returns true when it was an ordinary tap.
    func tapped() -> Bool {
        releasedOnButton = true
        return !recorded
    }

    /// The finger was lifted, or slid off the button.
    func lifted(_ done: @escaping (String) -> Void) {
        press?.cancel()
        guard holding else { return }
        Task {
            // The button's action, which tells the two apart, comes right after.
            try? await Task.sleep(for: .milliseconds(80))
            guard holding else { return }
            guard releasedOnButton else {
                // Off the button but on its way up, where it locks.
                if !Self.goesUp(slide) { cancel() }
                return
            }
            holding = false
            finishing = true
            await words.finish()
            guard finishing else { return }
            finishing = false
            let said = text.trimmed
            if !said.isEmpty {
                session.problem = nil
                done(said)
            } else if session.problem == nil {
                problem = String(localized: "Nothing was heard. Hold the button while you speak, then let go.")
            }
        }
    }

    func cancel() {
        press?.cancel()
        holding = false
        finishing = false
        words.cancel()
        words.text = ""
    }
}

/// Opens Quick capture, for many things at once, dictation or photos. Held, it records instead. It's in the middle of
/// the tab bar because what it takes can become tasks, notes, routines or memories, wherever you are.
struct CaptureButton: View {
    @Environment(NestStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    let recording: HeldRecording
    @GestureState private var slide: CGSize?

    private var problem: String? { recording.problem ?? recording.session.problem }

    var body: some View {
        Button {
            if recording.tapped() { store.showCapture = true }
        } label: {
            Image(systemName: recording.showing ? "mic.fill" : "square.and.pencil").font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.paper).contentTransition(.symbolEffect(.replace))
                .offset(x: recording.showing ? 0 : 1, y: recording.showing ? 0 : -1)
                .frame(width: 48, height: 48).background(recording.showing ? Color.violet : .ink, in: Circle())
                .scaleEffect(recording.holding ? 1.2 : 1)
                .padding(.horizontal, 6).contentShape(Rectangle())
                .animation(.snappy, value: recording.showing)
        }
        .buttonStyle(HoldStyle(pressed: recording.pressed) { recording.lifted { store.review(spoken: $0) } })
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($slide) { value, slide, _ in slide = value.translation })
        .onChange(of: slide) { _, now in
            guard recording.slid(now) else { return }
            store.dictated = recording.lock()
            store.full = .dump
        }
        .accessibilityAction(named: "Empty your head") { store.full = .dump }
        .accessibilityLabel("Quick capture").accessibilityHint("Touch and hold to speak").accessibilityIdentifier("capture.open")
        .onChange(of: phase) { if phase == .background || (phase != .active && recording.session.listening) { recording.cancel() } }
        .onDisappear { recording.cancel() }
        .alert(
            "Recording",
            isPresented: Binding(
                get: { problem != nil && !recording.finishing },
                set: {
                    if !$0 {
                        recording.cancel()
                        recording.problem = nil
                        recording.session.problem = nil
                    }
                })
        ) {
            if recording.session.needsPermission {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }
}

private struct HoldStyle: ButtonStyle {
    let pressed: () -> Void
    let lifted: () -> Void
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, down in if down { pressed() } else { lifted() } }
    }
}

/// What's being heard, just above the bar, while the button is held.
struct RecordingCard: View {
    let recording: HeldRecording
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(recording.text.isEmpty ? String(localized: "Listening…") : recording.text)
                .font(.nest(18, .regular)).foregroundStyle(recording.text.isEmpty ? Color.muted : .ink)
                .lineLimit(6).truncationMode(.head)
            HStack(spacing: 8) {
                if recording.finishing { ProgressView().controlSize(.small) }
                Text(recording.finishing ? "One moment…" : "Let go when you’re done, or slide aside to cancel")
            }.font(.nest(13, .regular)).foregroundStyle(Color.muted)
            if !recording.finishing {
                HStack(spacing: 8) {
                    Image(systemName: "lock").font(.system(size: 13))
                    Text("Slide up to go hands-free")
                }.font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.field, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.hairline))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine).accessibilityIdentifier("recording")
    }
}
