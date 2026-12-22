import CloudKit
import SwiftUI

@main
struct HuusholdApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var phase
    @State private var store = NestStore.shared
    @State private var account = ChatGPTAccount()
    @State private var apiKey = OpenAIKey()

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .font(.nest(16)).foregroundStyle(Color.ink).tint(.violet)
                .environment(store).environment(account).environment(apiKey)
                .preferredColorScheme(.dark)
                .task {
                    if store.syncEnabled {
                        UIApplication.shared.registerForRemoteNotifications()
                        await store.refresh()
                    }
                }
                .onChange(of: phase) { _, value in
                    if value == .active {
                        account.load()
                        apiKey.load()
                        Task { await store.refresh() }
                    }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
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
            completion(success ? .newData : .noData)
        }
    }
}

final class InvitationDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata { NestStore.shared.incoming = metadata }
        if let scene = scene as? UIWindowScene { DevNotesOverlay.shared.attach(to: scene) }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        NestStore.shared.incoming = metadata
    }
}

struct AppRoot: View {
    @Environment(NestStore.self) private var store
    var body: some View {
        @Bindable var store = store
        ZStack {
            Color.snow.ignoresSafeArea()
            if let error = store.loadError {
                ContentUnavailableView(
                    "Couldn’t open Huushold", systemImage: "externaldrive.badge.exclamationmark", description: Text(error)
                )
            } else if store.cloud.isJoining {
                VStack(spacing: 16) {
                    MemberPair(size: 48)
                    Text("Joining your household").font(.display(26))
                    Text(store.cloud.status).font(.nest(15))
                    if store.syncing { ProgressView() } else { Button("Try again") { store.setCloud(true) } }
                }.padding()
            } else if store.started {
                VStack(spacing: 0) {
                    NavigationStack(path: $store.path) {
                        Group {
                            switch store.tab {
                            case .today: TodayView()
                            case .lists: ListsView()
                            case .tasks: TasksView()
                            case .home: HomeView()
                            }
                        }
                        .background(Color.snow.ignoresSafeArea())
                        // Names the back button "‹ Today", "‹ Lists"… as in Paper.
                        .navigationTitle(store.tab.rawValue)
                        .toolbar(.hidden, for: .navigationBar)
                        .tint(.violet)
                        .navigationDestination(for: Route.self) { route in
                            Group {
                                switch route {
                                case .list(let id): ListDetailView(id: id)
                                case .task(let id): TaskDetailView(id: id)
                                case .memory: MemoryView()
                                case .packing: PackingListsView()
                                case .areas: AreasView()
                                case .event(let event): EventDetailView(event: event)
                                case .calendar: CalendarMonthView()
                                }
                            }
                            .background(Color.snow.ignoresSafeArea())
                            .navigationBarTitleDisplayMode(.inline)
                            .tint(.violet)
                        }
                    }
                    .tint(Color.ink)
                    NestDock()
                }
                .sheet(isPresented: $store.showCapture) { CaptureView() }
                .sheet(isPresented: $store.showBriefing) { BriefingView() }
                .sheet(isPresented: $store.showWeekly) { WeeklyView() }
                .sheet(isPresented: $store.showSettings) { SettingsView() }
                .sheet(item: $store.finished) { CompletionView(original: $0) }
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
            Button("Join") { Task { await store.join(metadata) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "This replaces the current household on this iPhone. A local recovery copy of your own board is kept. Personal entries stay private. Sample data is discarded."
            )
        }
        .alert("Huushold", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK") { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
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
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { item in
                let selected = store.tab == item
                Button {
                    store.path = []
                    store.tab = item
                } label: {
                    DockItem(symbol: item.symbol, title: item.rawValue, selected: selected)
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("tab.\(item.rawValue)")
            }
            Button {
                store.askHere()
            } label: {
                DockItem(symbol: "sparkles", title: "Ask", selected: false)
            }.accessibilityLabel("Ask Huushold").accessibilityIdentifier("ask")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8).padding(.top, 8)
        .background(Color.snow)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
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
        .frame(maxWidth: .infinity, minHeight: 49)
        .foregroundStyle(selected ? Color.violet : .muted)
        .contentShape(Rectangle())
    }
}
