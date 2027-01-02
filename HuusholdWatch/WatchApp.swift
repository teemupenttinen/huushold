import SwiftUI

@main
enum WatchLaunch {
    static func main() {
        AppLanguage.prepare()
        WatchApp.main()
    }
}

struct WatchApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var line = WatchLine.shared

    init() { WatchLine.shared.start() }

    var body: some Scene {
        WindowGroup {
            WatchHome()
                .font(.nest(16, .regular)).foregroundStyle(Color.ink).tint(.violet)
                .environment(line)
                .onChange(of: phase) { if phase == .active { line.resend() } }
        }
    }
}
