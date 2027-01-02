import AVFoundation
import SwiftUI
import Vision
import VisionKit

/// Which AI answers in this home: Claude on a computer at home, paired once for both phones, and OpenAI as its spare.
struct HomeAIView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @State private var pairing = false
    @State private var asking = false
    @State private var addingKey = false
    @State private var unpairing = false

    private var home: HomeClaude { .shared }
    /// The person's own OpenAI key or plan, which the spare uses.
    private var connected: Bool { OpenAIRoute.own(key: apiKey, account: account, source: source) != nil }
    /// Nil until the computer has been tried.
    private var answer: HomeAnswer? {
        let paired = home.bridge != nil
        if paired, home.used, home.reach == nil { return nil }
        return HomeAnswer.choose(
            paired: paired, usesHome: home.used, reach: home.reach ?? .silent, spare: home.spare && connected,
            own: (source == "key" && apiKey.isReady) || (source == "plan" && account.canUsePlan))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("The home’s AI").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                now
                if let bridge = home.bridge {
                    spare
                    computer(bridge)
                } else {
                    invitation
                }
            }.page()
        }
        .foregroundStyle(Color.ink)
        .toolbar(.visible, for: .navigationBar)
        .task(id: home.bridge) { await home.check(again: true) }
        .sheet(isPresented: $pairing) { PairSheet() }
        .sheet(isPresented: $asking) { SpareSheet() }
        .sheet(isPresented: $addingKey) {
            NavigationStack {
                OpenAIKeyView().toolbar { Button("Done") { addingKey = false } }
            }
        }
        .confirmationDialog("Unpair the computer?", isPresented: $unpairing, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { store.board.setup?.bridge = nil }
        } message: {
            Text("Claude at home then stops answering on both of your phones.")
        }
    }

    private var now: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: answer?.icon ?? "desktopcomputer").font(.system(size: 21)).foregroundStyle(Color.violet)
                    .frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    if let answer {
                        Text(answer.title).font(.display(20))
                        Text(answer.text).font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    } else {
                        Text("Looking for the computer…").font(.display(20))
                    }
                }
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("homeai.now")
            HStack(spacing: 10) {
                LittleButton("Try a question", dark: true) { tryQuestion() }.accessibilityIdentifier("homeai.try")
                if home.bridge != nil, !home.used {
                    LittleButton("Use Claude at home") {
                        home.used = true
                        if source == "claude" { source = "local" }
                        Task { await home.check(again: true) }
                    }.accessibilityIdentifier("homeai.use")
                }
            }
        }.panel()
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Claude can answer from a computer at home. Pair it once, and both of your phones can use it.")
                .font(.nest(16, .regular)).foregroundStyle(Color.muted)
            PrimaryButton("Pair a computer", icon: "desktopcomputer") { pairing = true }
                .accessibilityIdentifier("homeai.pair")
        }
    }

    private var spare: some View {
        section("When Claude can’t be reached") {
            Toggle(isOn: Binding(get: { home.spare }, set: { if $0 { asking = true } else { home.spare = false } })) {
                label("OpenAI as the spare", icon: "bubble.left")
            }
            .tint(.violet).frame(minHeight: 52).accessibilityIdentifier("homeai.spare")
            if home.spare, !connected {
                line
                row("Add an OpenAI API key", color: .violet) { addingKey = true }.accessibilityIdentifier("homeai.key")
            }
        } foot: {
            if !home.spare {
                Text("Nothing is sent to OpenAI from this iPhone when the computer is asleep.")
            } else if connected {
                Text("OpenAI then sees the question and what it needs from your home. Each answer says who gave it.")
            } else {
                Text("It needs your own OpenAI key or ChatGPT account.")
            }
        }
    }

    private func computer(_ bridge: HomeSetup.Bridge) -> some View {
        section("Paired with this home") {
            HStack(spacing: 12) {
                Image(systemName: "desktopcomputer").font(.system(size: 17)).frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(bridge.title).font(.nest(16, .regular))
                    Text(status).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading).accessibilityElement(children: .combine)
            line
            if home.reach == .refused {
                row("Pair again", color: .violet) { pairing = true }.accessibilityIdentifier("homeai.again")
                line
            }
            row("Unpair", color: .red) { unpairing = true }.accessibilityIdentifier("homeai.unpair")
        } foot: {
            Text("Only the devices of this home can use it. The computer has to be on and awake, and your phone on the home’s Wi-Fi.")
        }
    }

    private var status: LocalizedStringKey {
        if home.checking { return "Looking for the computer…" }
        return switch home.reach {
        case .awake?: "Awake"
        case .refused?: "Has a new code"
        case .away?, .silent?, nil: "Doesn’t answer"
        }
    }

    // MARK: Parts

    private var line: some View { Color.hairline.frame(height: 1) }

    private func label(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17)).frame(width: 22).accessibilityHidden(true)
            Text(title).font(.nest(16, .regular))
        }
    }

    private func row(_ title: LocalizedStringKey, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.nest(16, .regular)).foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func section<Rows: View, Foot: View>(
        _ head: LocalizedStringKey, @ViewBuilder rows: () -> Rows, @ViewBuilder foot: () -> Foot
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(head).font(.nest(14, .semibold)).foregroundStyle(Color.muted).padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { rows() }
                .padding(.horizontal, 16).background(Color.mist, in: RoundedRectangle(cornerRadius: 24))
            foot().font(.nest(13, .regular)).foregroundStyle(Color.muted).padding(.horizontal, 16)
        }
    }

    /// Writes a question in Ask, to send from there.
    private func tryQuestion() {
        let draft = store.chatDrafts[ChatThread()]
        if draft.isEmpty { draft.text = String(localized: "What’s on tomorrow?") }
        store.path = []
        store.tab = .ask
    }
}

extension HomeSetup.Bridge {
    var title: String { name.trimmed.isEmpty ? String(localized: "Computer at home") : name }
}

/// Pairs a computer with the home: its code is scanned, or pasted, and the computer has to answer before it's saved.
struct PairSheet: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var found: HomeSetup.Bridge?
    /// Read from the code, while the computer is looked for.
    @State private var trying: HomeSetup.Bridge?
    /// What was read last, so the camera doesn't try the same failing code over and over.
    @State private var last = ""
    @State private var typed = ""
    @State private var problem: String?
    @State private var camera = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SheetTop(title: found == nil ? "Pair a computer" : "Found it")
                if let found { confirm(found) } else { scan }
            }.page()
        }
        .scrollDismissesKeyboard(.interactively).padding(.top, 16)
        .foregroundStyle(Color.ink).background(Color.snow)
        .task {
            guard DataScannerViewController.isSupported else { return }
            camera = await AVCaptureDevice.requestAccess(for: .video)
        }
        .task(id: trying) { await look() }
    }

    @ViewBuilder private var scan: some View {
        Text("Start Huushold’s bridge on the computer. It shows a code. Point the camera at it.")
            .font(.nest(16, .regular)).foregroundStyle(Color.muted)
        if trying != nil {
            HStack(spacing: 10) {
                ProgressView()
                Text("Looking for the computer…").font(.nest(15, .regular)).foregroundStyle(Color.muted)
            }.frame(maxWidth: .infinity, minHeight: 240)
        } else if camera {
            CodeScanner { if $0 != last { read($0) } }
                .frame(width: 240, height: 240).clipShape(RoundedRectangle(cornerRadius: 28))
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Camera for the code").accessibilityIdentifier("pair.scan")
        }
        if let problem {
            VStack(alignment: .leading, spacing: 10) {
                Text(problem).font(.nest(14, .regular)).foregroundStyle(.red)
                LittleButton("Try again") { read(last) }.accessibilityIdentifier("pair.retry")
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Or type the line under the code, or paste the link.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            TextField(text: $typed, prompt: Text(verbatim: "mac-mini.local ABCD-EFGH-JKMN-PQRS")) { Text("Address and code") }
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.asciiCapable)
                .font(.nest(15, .regular)).padding(.horizontal, 16).frame(minHeight: 48)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 16))
                .onSubmit { read(typed) }
                .accessibilityIdentifier("pair.typed")
            LittleButton("Find the computer") { read(typed) }
                .disabled(typed.trimmed.isEmpty || trying != nil).accessibilityIdentifier("pair.find")
        }
    }

    @ViewBuilder private func confirm(_ bridge: HomeSetup.Bridge) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "desktopcomputer").font(.system(size: 24)).foregroundStyle(Color.violet).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(bridge.title).font(.nest(17, .medium))
                Text("Claude is ready").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
        }.panel()
        Text("It will be paired with the whole home. The other phone doesn’t have to do anything.")
            .font(.nest(16, .regular)).foregroundStyle(Color.muted)
        PrimaryButton("Pair with our home", icon: "checkmark") { pair(bridge) }.accessibilityIdentifier("pair.done")
    }

    private func read(_ text: String) {
        guard trying == nil, found == nil, !text.trimmed.isEmpty else { return }
        problem = nil
        last = text
        if let bridge = HomeSetup.Bridge(pairing: text) {
            trying = bridge
        } else {
            problem = String(localized: "That isn’t a code from Huushold’s bridge on a computer in this home.")
        }
    }

    /// iOS asks about the local network the first time, so the computer gets a few tries.
    private func look() async {
        guard let bridge = trying else { return }
        var reach = HomeReach.silent
        for attempt in 0..<6 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1.5)) }
            if Task.isCancelled { return }
            reach = await HomeClaude.shared.ask(bridge)
            if reach == .awake || reach == .refused { break }
        }
        if Task.isCancelled { return }
        if reach == .awake {
            found = bridge
        } else {
            problem = reach == .refused
                ? String(localized: "The computer didn’t accept this code. Use the one it shows now.")
                : String(localized: "Can’t reach the computer. Check that this iPhone is on the same Wi-Fi, and that Huushold may use the local network in iOS Settings.")
        }
        trying = nil
    }

    /// Goes to the whole home with its next sync, code and all. The records are only in the two people's own iCloud.
    private func pair(_ bridge: HomeSetup.Bridge) {
        var bridge = bridge
        bridge.added = .now
        if store.board.setup == nil { store.board.setup = HomeSetup() }
        store.board.setup?.bridge = bridge
        HomeClaude.shared.used = true
        dismiss()
    }
}

/// Asks before OpenAI gets what Claude at home can't answer. The choice is this iPhone's own.
struct SpareSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SheetTop(title: "OpenAI as the spare?")
                Text("When Claude at home can’t be reached, your question and the tasks, notes and dates it needs go to OpenAI.")
                    .font(.nest(17, .regular))
                Text("It uses your own OpenAI key or ChatGPT account. You can turn this off at any time.")
                    .font(.nest(16, .regular)).foregroundStyle(Color.muted)
                VStack(spacing: 6) {
                    PrimaryButton("Allow") {
                        HomeClaude.shared.spare = true
                        dismiss()
                    }.accessibilityIdentifier("spare.allow")
                    Button { dismiss() } label: {
                        Text("Not now").font(.nest(16, .regular)).foregroundStyle(Color.muted)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("spare.no")
                }
            }.page()
        }
        .padding(.top, 16).foregroundStyle(Color.ink).background(Color.snow)
        .presentationDetents([.medium, .large])
    }
}

/// The camera, reading QR codes.
private struct CodeScanner: UIViewControllerRepresentable {
    let found: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        init(found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in addedItems {
                if let text = code.payloadStringValue { return found(text) }
            }
        }
    }
}
