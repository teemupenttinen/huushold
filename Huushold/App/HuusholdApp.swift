import CloudKit
import SwiftUI
import UserNotifications

@main
enum Launch {
    static func main() {
        AppLanguage.prepare()
        HuusholdApp.main()
    }
}

struct HuusholdApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var phase
    @State private var store = NestStore.shared
    @State private var account = ChatGPTAccount.shared
    @State private var apiKey = OpenAIKey.shared
    @State private var calendars = CalendarFeed.shared

    init() {
        // Also when iOS starts the app in the background for a tick in a widget.
        TickIntent.received = { WidgetFeed.receive(NestStore.shared) }
    }

    var body: some Scene {
        WindowGroup {
            AppRoot().modifier(SuggestionRunner())
                .font(.nest(16)).foregroundStyle(Color.ink).tint(.violet)
                .environment(store).environment(account).environment(apiKey)
                .preferredColorScheme(.dark)
                .onOpenURL { store.open($0) }
                .task {
                    WidgetFeed.receive(store)
                    WidgetFeed.update(store)
                    store.checkShared()
                    Reminders.shared.update(store)
                    if store.syncEnabled {
                        UIApplication.shared.registerForRemoteNotifications()
                        await store.refresh()
                    }
                }
                // The widgets show events too.
                .onChange(of: calendars.revision) { WidgetFeed.update(store) }
                .onChange(of: calendars.selected) { WidgetFeed.update(store) }
                .onChange(of: phase) { _, value in
                    if value == .active {
                        account.load()
                        apiKey.load()
                        apiKey.protect()
                        account.protect()
                        WidgetFeed.receive(store)
                        WidgetFeed.update(store)
                        store.checkShared()
                        Reminders.shared.update(store)
                        HuusholdShortcuts.updateAppShortcutParameters()
                        Task { await store.refresh() }
                    }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().setNotificationCategories(Notices.categories)
        // Also when iOS starts the app in the background for something said on the watch.
        PhoneLink.shared.start()
        return true
    }

    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = InvitationDelegate.self
        return config
    }

    func application(
        _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completion: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        Task { @MainActor in
            let success = await NestStore.shared.refresh()
            await Reminders.shared.settle()
            completion(success ? .newData : .noData)
        }
    }
}

extension AppDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    /// Alerts also show while Huushold is open.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completion([.banner, .list, .sound])
    }

    /// Tapping an alert opens its task.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completion: @escaping () -> Void
    ) {
        let identifier = response.notification.request.identifier
        if identifier.hasPrefix(SharedInbox.notification), let id = UUID(uuidString: String(identifier.dropFirst(SharedInbox.notification.count))) {
            NestStore.shared.openShared(id)
        } else if let task = TaskAlert.task(in: identifier) {
            NestStore.shared.open(AgentLog.Link(kind: .task, id: task))
        } else if identifier.hasPrefix(Notice.prefix) {
            Notices.act(response.actionIdentifier, on: identifier, in: NestStore.shared)
        }
        completion()
    }
}

final class InvitationDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata { NestStore.shared.incoming = metadata }
        if let scene = scene as? UIWindowScene {
            DustOverlay.shared.attach(to: scene)
            DevNotesOverlay.shared.attach(to: scene)
        }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        NestStore.shared.incoming = metadata
    }
}

/// What fills the whole screen, tab bar included.
struct FullScreenPage: View {
    let view: FullScreen
    var body: some View {
        Group {
            switch view {
            case .dump: DumpView()
            case .briefing(let part): BriefingView(part: part)
            case .week(let monday): WeekView(monday: monday)
            case .display: DisplayView()
            }
        }
        .font(.nest(16)).foregroundStyle(Color.ink).tint(.violet)
        .background(Color.snow.ignoresSafeArea())
    }
}

struct AppRoot: View {
    @Environment(NestStore.self) private var store
    @State private var typing = false
    @State private var askVisited = false
    var body: some View {
        @Bindable var store = store
        ZStack {
            Color.snow.ignoresSafeArea()
            if let error = store.loadError {
                ContentUnavailableView(
                    "Couldn’t open Huushold", systemImage: "externaldrive.badge.exclamationmark", description: Text(error)
                )
            } else if let invitation = store.displayInvitation {
                DisplayJoinView(invitation: invitation)
            } else if store.cloud.isJoining {
                VStack(spacing: 16) {
                    MemberPair(size: 48)
                    Text("Joining your household").font(.display(26))
                    Text(store.cloud.status).font(.nest(15))
                    if store.syncing { ProgressView() } else { Button("Try again") { store.setCloud(true) } }
                }.padding()
            } else if store.started && store.isDisplay {
                DisplayView()
            } else if store.started {
                VStack(spacing: 0) {
                    NavigationStack(path: $store.path) {
                        ZStack {
                            switch store.tab {
                            case .home: TodayView()
                            case .lists: ListsView()
                            case .household: HouseholdView()
                            case .ask: EmptyView()
                            }
                            // Once opened, Ask stays loaded: a half-written question, the open chat
                            // and an answer on its way are still there after a look at another tab.
                            if askVisited || store.tab == .ask {
                                ChatView(context: ChatContext(), style: .tab)
                            }
                        }
                        .onChange(of: store.tab) { if store.tab == .ask { askVisited = true } }
                        .tabEdges()
                        .background(Color.snow.ignoresSafeArea())
                        // Names the back button "‹ Home", "‹ Notes"… as in Paper.
                        .navigationTitle(store.tab.name)
                        .toolbar(.hidden, for: .navigationBar)
                        .tint(.violet)
                        .navigationDestination(for: Route.self) { RoutePage(route: $0) }
                    }
                    .tint(Color.ink)
                    if !typing { NestDock() }
                }
                // The bar steps aside for the keyboard, so there's room to see what you're adding to.
                // With a hardware keyboard iOS sends the same notifications, but nothing needs the room.
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                    typing = Self.coversBar(note)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                    typing = Self.coversBar(note)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                    typing = false
                }
                .sheet(isPresented: $store.showCapture) { CaptureView() }
                .sheet(item: $store.reviewing) { ReviewSheet(item: $0) }
                .sheet(isPresented: $store.showWeekly) { WeeklyView() }
                .sheet(isPresented: $store.showSettings) { SettingsView() }
                .sheet(isPresented: $store.showWeekHelp) { WeekHelpView() }
                .fullScreenCover(item: $store.full) { FullScreenPage(view: $0) }
                .sensoryFeedback(.success, trigger: store.finished?.id) { _, now in now != nil }
                .sheet(item: $store.chat) { context in
                    ChatView(context: context)
                        .presentationDragIndicator(.visible).presentationCornerRadius(31)
                }
                .sheet(isPresented: $store.showConnection) {
                    NavigationStack {
                        ChatGPTConnectionView().toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { store.showConnection = false }
                            }
                        }
                    }
                }
            } else {
                WelcomeView()
            }
        }
        .overlay(alignment: .top) {
            if let notice = store.notice {
                NoticeBanner(text: notice) { store.notice = nil }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.notice)
        .alert(
            "Join this household?",
            isPresented: Binding(get: { store.incoming != nil }, set: { if !$0 { store.incoming = nil } }),
            presenting: store.incoming
        ) { metadata in
            // A third phone is the display, unless somebody says it's an adult's.
            if store.isDisplay || metadata.partnerJoined {
                Button("Use as the home’s display") { store.displayInvitation = metadata }
                Button("Join as the other adult") { Task { await store.join(metadata) } }
            } else {
                Button("Join") { Task { await store.join(metadata) } }
                Button("Use as the home’s display") { store.displayInvitation = metadata }
            }
            Button("Cancel", role: .cancel) {}
        } message: { metadata in
            Text(
                metadata.partnerJoined
                ? "Somebody has already joined this household. If this is the old phone on the wall, use it as the home’s display. Joining replaces the current household on this iPhone."
                : "This replaces the current household on this iPhone. A local recovery copy of your own board is kept. Sample data is discarded."
            )
        }
        .alert("Huushold", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK") { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
    }

    /// Whether the keys themselves are on screen, and not just the thin strip a hardware keyboard may leave.
    private static func coversBar(_ note: Notification) -> Bool {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return true }
        let screen = (note.object as? UIScreen ?? .main).bounds
        return screen.intersection(frame).height > 120
    }
}

/// A short note at the top of the screen that goes away by itself.
struct NoticeBanner: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        Button(action: dismiss) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.merge").foregroundStyle(Color.violet)
                Text(text).font(.nest(14)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.muted)
            }
            .padding(14)
            .background(Color.mist, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.hairline))
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.top, 6)
        .accessibilityIdentifier("notice")
        .accessibilityHint("Dismisses the note")
        .task(id: text) {
            try? await Task.sleep(for: .seconds(8))
            dismiss()
        }
    }
}

struct NestDock: View {
    @Environment(NestStore.self) private var store
    @State private var recording = HeldRecording()
    var body: some View {
        // Two on each side, which keeps Quick capture in the middle of the screen.
        HStack(spacing: 0) {
            tab(.home)
            tab(.lists)
            Spacer(minLength: 0)
            CaptureButton(recording: recording)
            Spacer(minLength: 0)
            tab(.household)
            tab(.ask)
        }
        .buttonStyle(.plain)
        // Each pair stays close together near its edge, and the room left goes around the big button.
        .padding(.horizontal, 10).padding(.top, 8)
        .background(Color.snow)
        .overlay(alignment: .top) { DustOnBar().alignmentGuide(.top) { $0[.bottom] } }
        .overlay(alignment: .top) {
            // No height of its own, so the card grows upwards from the bar and never covers the button being held.
            ZStack {
                if recording.showing {
                    RecordingCard(recording: recording).transition(.offset(y: 12).combined(with: .opacity))
                }
            }
            .frame(height: 0, alignment: .bottom).offset(y: -14)
        }
        .animation(.snappy, value: recording.showing)
    }

    private func tab(_ item: Tab) -> some View {
        let selected = store.tab == item
        return Button {
            store.path = []
            store.tab = item
        } label: {
            DockItem(symbol: item.symbol, title: item.name, selected: selected)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tab.\(item.rawValue)")
    }
}

/// One item of Paper's flat tab bar: a thin icon over a small label, tinted when selected.
private struct DockItem: View {
    let symbol: String
    let title: String
    let selected: Bool
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 19, weight: .regular)).frame(height: 22)
            Text(title).font(.nest(11, selected ? .semibold : .medium)).lineLimit(1)
        }
        .frame(maxWidth: 68, minHeight: 49)
        .foregroundStyle(selected ? Color.violet : .muted)
        .contentShape(Rectangle())
    }
}
