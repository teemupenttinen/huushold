import CloudKit
import SwiftUI

struct WelcomeView: View {
    @Environment(NestStore.self) private var store
    @State private var first = ""
    @State private var second = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("Huushold").font(.display(38)).tracking(-1.4)
                    Spacer()
                    Image(systemName: "sparkles").font(.title2).foregroundStyle(Color.violet)
                }
                Text("A home for the things\nyou do together.").font(.display(30)).tracking(-0.9)
                VStack(spacing: 12) {
                    TextField("Your name", text: $first).textContentType(.givenName)
                        .padding(16).background(Color.mist, in: Capsule())
                    TextField("Your partner’s name", text: $second)
                        .padding(16).background(Color.mist, in: Capsule())
                }.autocorrectionDisabled()
                Text("Start on this iPhone. Connect iCloud to share and invite someone in household settings.")
                    .font(.nest(14)).foregroundStyle(Color.muted)
                PrimaryButton("Create household", icon: "house") {
                    store.start(.fresh(first.trimmed, second.trimmed), demo: false)
                }.disabled(first.trimmed.isEmpty || second.trimmed.isEmpty || first.trimmed == second.trimmed)
                if store.cloud.isConfigured {
                    Button("Restore from iCloud", systemImage: "icloud.and.arrow.down") {
                        Task { await store.restore() }
                    }.font(.nest(15, .semibold)).frame(maxWidth: .infinity)
                    if store.syncing { ProgressView().frame(maxWidth: .infinity) }
                }
                Button("Explore a sample household") { store.start(.example(), demo: true) }
                    .font(.nest(15, .bold)).foregroundStyle(Color.violet).frame(maxWidth: .infinity).padding(.bottom)
            }.page().disabled(store.syncing)
        }.scrollDismissesKeyboard(.interactively)
    }
}

struct SettingsView: View {
    @Environment(NestStore.self) private var store
    @Environment(ChatGPTAccount.self) private var account
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(\.dismiss) private var dismiss
    @State private var share: CKShare?
    @State private var sharing = false
    @State private var confirm = false
    @State private var error: String?
    @State private var working = false
    @State private var leaving = false
    @State private var devNotes = DevNotes.shared
    @State private var calendars = CalendarFeed.shared
    @State private var reminders = Reminders.shared
    @AppStorage(Dust.shownKey) private var dust = true
    @Environment(\.openURL) private var openURL
    private var calendarSummary: String {
        let count = calendars.selected.count
        return count == 0 ? String(localized: "None") : String(localized: "\(count) chosen")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        MemberPair(size: 42)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(store.me) & \(store.partner)").font(.nest(18, .medium))
                            Text(store.demo ? "Sample household · On this iPhone" : "Signed in as \(store.me)").font(
                                .nest(13)
                            ).foregroundStyle(Color.muted)
                        }
                    }
                }
                Section("iCloud") {
                    Toggle("Sync with iCloud", isOn: Binding(get: { store.syncEnabled }, set: store.setCloud))
                        .disabled(!store.cloud.isConfigured || store.demo || store.syncing)
                    if store.demo {
                        Text("Sample data stays on this iPhone. Create your own household to use iCloud.")
                    } else if !store.cloud.isConfigured {
                        Text("Use an iCloud-enabled device build to share this household.")
                    } else if store.syncEnabled {
                        Text(store.cloud.status)
                        Button("Sync now") { Task { await store.refresh() } }.disabled(store.syncing)
                        if !store.cloud.isParticipant {
                            Button("Invite or manage partner", systemImage: "person.badge.plus") {
                                working = true
                                Task {
                                    defer { working = false }
                                    guard await store.refresh() else {
                                        error = store.cloud.status
                                        return
                                    }
                                    do {
                                        share = try await store.cloud.makeShare()
                                        sharing = true
                                    } catch { self.error = error.localizedDescription }
                                }
                            }.disabled(working || store.syncing)
                        }
                    }
                }
                if store.cloud.isParticipant {
                    Section {
                        Button("Leave this household", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                            leaving = true
                        }.disabled(store.syncing)
                    } footer: {
                        Text(
                            store.cloud.householdGone
                                ? "\(store.partner) no longer shares this household with you. Keep a copy as your own, or remove it from this iPhone."
                                : "You stop seeing \(store.partner)’s changes and they stop seeing yours."
                        )
                    }
                }
                Section {
                    NavigationLink {
                        CalendarPickerView()
                    } label: {
                        LabeledContent {
                            Text(calendarSummary)
                        } label: {
                            Label("Calendars on Home", systemImage: "calendar")
                        }
                    }
                    .accessibilityIdentifier("settings.calendars")
                } header: {
                    Text("Calendar")
                } footer: {
                    Text("Your choice stays on this iPhone. Ask Huushold can read the next week of these events and add new ones when you ask. It never changes existing events.")
                }
                Section {
                    Toggle(isOn: Binding(get: { reminders.enabled }, set: { on in
                        reminders.enabled = on
                        reminders.update(store)
                    })) {
                        Label("Remind me when tasks are due", systemImage: "bell")
                    }
                    .accessibilityIdentifier("settings.reminders")
                    Toggle(isOn: Binding(get: { reminders.morning }, set: { on in
                        reminders.morning = on
                        reminders.update(store)
                    })) {
                        Label("Summary every morning at 9:05", systemImage: "sun.max")
                    }
                    .accessibilityIdentifier("settings.morning")
                    if (reminders.enabled || reminders.morning) && reminders.status == .denied {
                        Button("Allow notifications in Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("This iPhone alerts you at the due time of your own tasks. The morning summary tells what you have that day and what to prepare for the week ahead. You can also say “Add a reminder in Huushold” to Siri.")
                }
                Section {
                    Toggle(isOn: $dust) {
                        Label("Dust on the screen", systemImage: "wind")
                    }
                    .accessibilityIdentifier("settings.dust")
                    if dust, let freshness = store.board.routines.freshness {
                        LabeledContent {
                            Text("\(Int((freshness * 100).rounded()))% fresh")
                        } label: {
                            Label("Whole home", systemImage: "house")
                        }
                        .accessibilityIdentifier("settings.freshness")
                    }
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("As routines come due, freshness drops and dust gathers. This setting only affects this iPhone.")
                }
                Section("Activity") {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Label("History", systemImage: "clock.arrow.circlepath")
                    }
                }
                Section("Ask Huushold") {
                    NavigationLink {
                        ChatGPTConnectionView()
                    } label: {
                        Label(account.isConnected ? "ChatGPT account" : "Sign in with ChatGPT", systemImage: "sparkles")
                    }
                    NavigationLink {
                        OpenAIKeyView()
                    } label: {
                        Label(apiKey.hasKey ? "OpenAI API key" : "Use my own API key", systemImage: "key")
                    }
                    .accessibilityIdentifier("settings.apikey")
                    Text(
                        account.canUsePlan || apiKey.isReady
                            ? "You can choose to send a question and relevant context to OpenAI in Ask Huushold."
                            : "Local suggestions use the notes, tasks and memories you allow."
                    ).font(.nest(13)).foregroundStyle(Color.muted)
                }
                Section {
                    Toggle(isOn: $devNotes.enabled) {
                        Label("Feedback note button", systemImage: "ladybug")
                    }
                    .accessibilityIdentifier("settings.devnotes")
                    NavigationLink {
                        DevNotesView()
                    } label: {
                        LabeledContent("Feedback notes", value: "\(devNotes.notes.count)")
                    }
                    .accessibilityIdentifier("settings.devnotes.list")
                    #if DEBUG
                        LocalClaudeRow()
                    #endif
                } header: {
                    Text("Developer")
                } footer: {
                    Text(
                        "Shows a button on every screen for writing a note about what you see, with a screenshot. Copy the notes as text to paste them into a conversation about fixing the app. Drag the button to move it; long press it to see all notes."
                    )
                }
                if store.demo {
                    Section {
                        Button("Leave sample household", role: .destructive) { confirm = true }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Color.snow)
            .navigationTitle("Household").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog(
                "Discard changes to the sample household?", isPresented: $confirm, titleVisibility: .visible
            ) {
                Button("Discard sample and start fresh", role: .destructive) { store.leaveDemo() }
            }
            .confirmationDialog(
                "Leave \(store.partner)’s household?", isPresented: $leaving, titleVisibility: .visible
            ) {
                Button("Keep a copy as my own household") { Task { await store.leaveHousehold(keepCopy: true) } }
                Button("Remove it from this iPhone", role: .destructive) {
                    Task { await store.leaveHousehold(keepCopy: false) }
                }
            } message: {
                Text(
                    "A copy becomes your own household in your iCloud, and you can invite someone to it."
                )
            }
            .sheet(isPresented: $sharing) {
                if let share { CloudShareView(share: share, container: store.cloud.container) }
            }
            .alert("iCloud", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: {
                Text(error ?? "")
            }
        }
    }
}

#if DEBUG
    /// Debug builds only: send Ask Huushold to Claude on this Mac through Tools/claude-bridge.py.
    private struct LocalClaudeRow: View {
        @AppStorage("dev.localClaude") private var enabled = false
        @AppStorage("dev.localClaudeURL") private var address = ""
        @AppStorage("ask.source") private var source = "local"
        @State private var reachable: Bool?

        var body: some View {
            Toggle(isOn: $enabled) {
                Label("Use Claude on this Mac", systemImage: "desktopcomputer")
            }
            .accessibilityIdentifier("settings.localClaude")
            .onChange(of: enabled) { _, on in
                if on { source = "claude" } else if source == "claude" { source = "local" }
                reachable = nil
            }
            if enabled {
                TextField(LocalClaude.defaultAddress, text: $address)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .font(.nest(14, .regular))
                LabeledContent("Bridge") {
                    switch reachable {
                    case true?: Text("Connected").foregroundStyle(Color.violet)
                    case false?: Text("Not running").foregroundStyle(Color.muted)
                    case nil: ProgressView()
                    }
                }
                .task(id: address) { reachable = await LocalClaude.check() }
                Text("Run python3 Tools/claude-bridge.py on the Mac. It answers with the claude command line, so it uses that account. On an iPhone, start it with --host 0.0.0.0 and use the Mac’s address.")
                    .font(.nest(12, .regular)).foregroundStyle(Color.muted)
            }
        }
    }
#endif
