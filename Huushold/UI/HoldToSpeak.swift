import SwiftUI

/// Speaking while the middle button is held. Letting go sends what was said to the connected AI, or makes suggestions of it without one; sliding away drops it.
@MainActor @Observable
final class HeldRecording {
    let session = DictationSession()
    private(set) var text = ""
    private(set) var holding = false
    private(set) var finishing = false
    var problem: String?
    @ObservationIgnored private var press: Task<Void, Never>?
    /// This press became a recording, so letting go isn't a tap.
    @ObservationIgnored private var recorded = false
    @ObservationIgnored private var releasedOnButton = false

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
        text = ""
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #if DEBUG
            if let said = Self.simulated {
                text = said
                return
            }
        #endif
        session.begin(draft: Binding(get: { self.text }, set: { self.text = $0 })) { self.holding }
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
            guard releasedOnButton else { return cancel() }
            holding = false
            finishing = true
            session.finish()
            // The last words arrive a moment after the microphone stops.
            for _ in 0..<80 where session.listening || session.waiting { try? await Task.sleep(for: .milliseconds(50)) }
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
        text = ""
        session.cancel()
    }

    #if DEBUG
        /// What UI tests say, since a simulator in a test has nobody to listen to.
        private static var simulated: String? { ProcessInfo.processInfo.environment["UITEST_SPEECH"] }
    #endif
}

/// Opens Quick capture, for many things at once, dictation or photos. Held, it records instead. It's in the middle of
/// the tab bar because what it takes can become tasks, notes, routines or memories, wherever you are.
struct CaptureButton: View {
    @Environment(NestStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    let recording: HeldRecording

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
                Text(recording.finishing ? "One moment…" : "Let go when you’re done, or slide away to cancel")
            }.font(.nest(13, .regular)).foregroundStyle(Color.muted)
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
