import AVFoundation
import SwiftUI

/// Reads a briefing aloud, one line at a time. Only one is read at once.
@MainActor @Observable
final class BriefingSpeaker {
    static let shared = BriefingSpeaker()

    /// The line being read.
    private(set) var line: String?
    private(set) var speaking = false
    /// Chosen on the lock screen, so it starts when the page opens.
    var wanted: Briefing?

    @ObservationIgnored private var voice: AVSpeechSynthesizer?
    @ObservationIgnored private var ears: SpeechEars?
    /// Kept until the end, so that no two of them are taken for each other.
    @ObservationIgnored private var queue: [(said: AVSpeechUtterance, line: String)] = []

    private init() {}

    func speak(_ lines: [BriefLine]) {
        stop()
        guard !lines.isEmpty else { return }
        // Asked for with a tap, so it's heard also when the phone is silent. Music goes quieter, and a podcast waits.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let voice = AVSpeechSynthesizer()
        let ears = SpeechEars(
            started: { id in Task { @MainActor in BriefingSpeaker.shared.started(id) } },
            finished: { id in Task { @MainActor in BriefingSpeaker.shared.finished(id) } })
        voice.delegate = ears
        queue = lines.map { line in
            let said = AVSpeechUtterance(string: line.spoken)
            said.voice = AVSpeechSynthesisVoice(language: Self.language)
            said.postUtteranceDelay = 0.35
            return (said, line.id)
        }
        (self.voice, self.ears) = (voice, ears)
        speaking = true
        line = lines.first?.id
        for item in queue { voice.speak(item.said) }
    }

    func stop() {
        guard speaking else { return }
        speaking = false
        line = nil
        queue = []
        voice?.delegate = nil
        voice?.stopSpeaking(at: .immediate)
        (voice, ears) = (nil, nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func started(_ id: ObjectIdentifier) {
        guard let item = queue.first(where: { ObjectIdentifier($0.said) == id }) else { return }
        line = item.line
    }

    private func finished(_ id: ObjectIdentifier) {
        if let last = queue.last, ObjectIdentifier(last.said) == id { stop() }
    }

    /// The language the app is shown in, whatever the phone's own is.
    private static var language: String {
        Bundle.main.preferredLocalizations.first?.hasPrefix("fi") == true ? "fi-FI" : "en-US"
    }
}

/// Hears from the voice where it's going. It may tell on any thread.
private final class SpeechEars: NSObject, AVSpeechSynthesizerDelegate {
    private let started: @Sendable (ObjectIdentifier) -> Void
    private let finished: @Sendable (ObjectIdentifier) -> Void

    init(started: @escaping @Sendable (ObjectIdentifier) -> Void, finished: @escaping @Sendable (ObjectIdentifier) -> Void) {
        self.started = started
        self.finished = finished
        super.init()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        started(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finished(ObjectIdentifier(utterance))
    }
}

/// The day ahead or tomorrow, to read or listen to.
struct BriefingView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let part: Briefing
    @State private var speaker = BriefingSpeaker.shared
    @State private var settings = false
    @AppStorage private var on: Bool
    @AppStorage private var time: Int

    init(part: Briefing) {
        self.part = part
        _on = AppStorage(wrappedValue: false, part.onKey)
        _time = AppStorage(wrappedValue: part.usual, part.timeKey)
    }

    var body: some View {
        let lines = BriefingLines(part, in: store).lines
        VStack(spacing: 0) {
            top(lines)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        greeting(lines)
                        ForEach(lines) { line in
                            BriefingRow(line: line, quiet: speaker.speaking && speaker.line != line.id).id(line.id)
                        }
                        if part == .evening { mind }
                    }
                    .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: speaker.line) { _, line in
                    guard let line else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut) { reader.scrollTo(line, anchor: .center) }
                }
            }
            bottom
        }
        .background(
            LinearGradient(
                colors: [part == .morning ? .roof : .night, .snow], startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: part == .morning ? 0.6 : 0.72)
            ).ignoresSafeArea()
        )
        .sheet(isPresented: $settings) {
            NavigationStack {
                BriefingSettings().toolbar {
                    Button("Done") { settings = false }.accessibilityIdentifier("briefset.done")
                }
            }
        }
        .onAppear {
            guard speaker.wanted == part else { return }
            speaker.wanted = nil
            speaker.speak(lines)
        }
        .onDisappear { speaker.stop() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: RunLoop.main)) { _ in
            speaker.stop()
        }
    }

    private func top(_ lines: [BriefLine]) -> some View {
        let minutes = BriefingLines.minutes(lines)
        let length = minutes == 1 ? String(localized: "one minute") : String(localized: "\(minutes) minutes")
        return HStack {
            Text(verbatim: on ? "\(Briefing.clock(time)) · \(length)" : length.sentenceCased)
                .font(.nest(15, .regular)).foregroundStyle(Color.muted)
            Spacer()
            NightClose { dismiss() }
        }.padding(.horizontal, 24).padding(.top, 10)
    }

    private func greeting(_ lines: [BriefLine]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(part == .morning ? "Good morning, \(store.me)" : "Good evening, \(store.me)").font(.page).tracking(-0.9)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            LittleButton(speaker.speaking ? "Stop" : "Listen", dark: true) {
                if speaker.speaking { speaker.stop() } else { speaker.speak(lines) }
            }.accessibilityIdentifier("brief.play")
        }
    }

    private var mind: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Is something on your mind?").font(.nest(17, .regular))
            LittleButton("Say it out loud") { store.open(.dump) }.accessibilityIdentifier("brief.dump")
        }.panel()
    }

    private var bottom: some View {
        VStack(spacing: 6) {
            PrimaryButton(part == .morning ? "Off we go" : "Good night") { dismiss() }.accessibilityIdentifier("brief.done")
            Group {
                if on {
                    Button("When does this come?") { settings = true }.accessibilityIdentifier("brief.settings")
                } else {
                    Button { turnOn() } label: {
                        Text(
                            part == .morning
                                ? "Bring this every morning at \(Briefing.clock(time))" : "Bring this every evening at \(Briefing.clock(time))")
                    }.accessibilityIdentifier("brief.on")
                }
            }
            .font(.nest(15, .regular)).foregroundStyle(Color.muted).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
        }.padding(.horizontal, 24).padding(.top, 8)
    }

    private func turnOn() {
        on = true
        Reminders.shared.update(store)
        // With every reminder off it wouldn't come, and the settings say so.
        if !Reminders.shared.enabled { settings = true }
    }
}

private struct BriefingRow: View {
    let line: BriefLine
    /// Another line is being read.
    let quiet: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: line.icon).font(.system(size: 19)).foregroundStyle(Color.lamp).frame(width: 22).padding(.top, 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(line.title).font(.display(20)).tracking(-0.3)
                if !line.text.isEmpty { Text(line.text).font(.nest(17, .regular)).foregroundStyle(Color.muted) }
            }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .opacity(quiet ? 0.4 : 1).animation(.easeInOut(duration: 0.3), value: quiet)
        .accessibilityElement(children: .combine)
    }
}

/// On Home: the way to both briefings.
struct BriefingHome: View {
    @Environment(NestStore.self) private var store

    var body: some View {
        HStack(spacing: 8) {
            card("Morning", icon: "sun.max", id: "brief.morning", opens: .briefing(.morning))
            card("Evening", icon: "moon", id: "brief.evening", opens: .briefing(.evening))
            card("Empty your head", icon: "waveform", id: "dump.home", opens: .dump)
        }
    }

    private func card(_ title: LocalizedStringKey, icon: String, id: String, opens view: FullScreen) -> some View {
        Button { store.full = view } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Color.lamp)
                Text(title).font(.nest(14)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 74)
            .background(Color.night, in: RoundedRectangle(cornerRadius: 20)).contentShape(RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

/// When the briefings come, on this phone.
struct BriefingSettings: View {
    @Environment(NestStore.self) private var store
    @State private var reminders = Reminders.shared

    var body: some View {
        Form {
            if !reminders.enabled {
                Section {
                    Button("Turn on reminders") {
                        reminders.enabled = true
                        reminders.update(store)
                    }.accessibilityIdentifier("briefset.reminders")
                } footer: {
                    Text("Reminders are off on this iPhone, so a briefing can’t come either.")
                }
            }
            BriefingTime(part: .morning, title: "In the morning", icon: "sun.max")
            BriefingTime(
                part: .evening, title: "In the evening", icon: "moon",
                note: "Comes as a notification to this iPhone. Each of you chooses your own times.")
        }
        .navigationTitle("Briefing").navigationBarTitleDisplayMode(.inline)
    }
}

private struct BriefingTime: View {
    @Environment(NestStore.self) private var store
    let part: Briefing
    let title: LocalizedStringKey
    let icon: String
    var note: LocalizedStringKey?
    @AppStorage private var on: Bool
    @AppStorage private var time: Int

    init(part: Briefing, title: LocalizedStringKey, icon: String, note: LocalizedStringKey? = nil) {
        self.part = part
        self.title = title
        self.icon = icon
        self.note = note
        _on = AppStorage(wrappedValue: false, part.onKey)
        _time = AppStorage(wrappedValue: part.usual, part.timeKey)
    }

    var body: some View {
        Section {
            Toggle(isOn: $on) { Label(title, systemImage: icon) }.accessibilityIdentifier("briefset.\(part.rawValue)")
            if on {
                Stepper(value: $time, in: 300...1425, step: 15) { Text("At \(Briefing.clock(time))") }
                    .accessibilityIdentifier("briefset.\(part.rawValue).time")
            }
        } footer: {
            if let note { Text(note) }
        }
        .onChange(of: on) { Reminders.shared.update(store) }
        .onChange(of: time) { Reminders.shared.update(store) }
    }
}
