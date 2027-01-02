import UIKit
import WatchConnectivity

/// The iPhone's end of the line to the watch. iOS starts the app in the background when the watch sends something.
@MainActor
final class PhoneLink: NSObject {
    static let shared = PhoneLink()
    /// How long the watch is kept waiting before it's told the work goes on.
    static let patience = Duration.seconds(8)

    private lazy var desk: WatchDesk = {
        let desk = WatchDesk(store: .shared, file: .applicationSupportDirectory.appending(path: "WatchDesk.json"))
        desk.route = {
            OpenAIKey.shared.load()
            ChatGPTAccount.shared.load()
            return OpenAIRoute.current(
                key: .shared, account: .shared, source: UserDefaults.standard.string(forKey: "ask.source") ?? "local")
        }
        desk.agreed = { $0.atHome ? HomeClaude.shared.agreed : UserDefaults.standard.bool(forKey: "ask.agentAgreed") }
        desk.locked = { !UIApplication.shared.isProtectedDataAvailable }
        return desk
    }()

    func start() {
        guard WCSession.isSupported(), !NestStore.shared.ephemeral else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The answer, or that it's still being worked on. Then the answer follows by itself.
    private func hear(_ said: WatchSaid, waiting: Bool) async -> WatchReply {
        let app = UIApplication.shared
        var background = UIBackgroundTaskIdentifier.invalid
        func end() {
            guard background != .invalid else { return }
            app.endBackgroundTask(background)
            background = .invalid
        }
        background = app.beginBackgroundTask(withName: "Said on the watch") { [desk] in
            MainActor.assumeIsolated {
                desk.stop(said.id)
                // The run sees the stop in a moment, and has then put the words on Home.
                Task { try? await Task.sleep(for: .milliseconds(500)); end() }
            }
        }
        let work = Task { await desk.hear(said) }
        let quick = waiting ? await Self.first(of: work, within: Self.patience) : nil
        Task {
            let reply = await work.value
            if quick == nil { WCSession.default.transferUserInfo(WatchTalk.reply(reply).message) }
            if reply.state == .done { SpokenSync.send(.shared) }
            end()
        }
        return quick ?? WatchReply(id: said.id, state: .working)
    }

    private static func first(of work: Task<WatchReply, Never>, within limit: Duration) async -> WatchReply? {
        await withCheckedContinuation { (continuation: CheckedContinuation<WatchReply?, Never>) in
            var waiting = true
            func finish(_ reply: WatchReply?) {
                guard waiting else { return }
                waiting = false
                continuation.resume(returning: reply)
            }
            Task { finish(await work.value) }
            Task { try? await Task.sleep(for: limit); finish(nil) }
        }
    }

    private func receive(_ talk: WatchTalk, waiting: Bool) async -> WatchReply? {
        switch talk {
        case .said(let said): return await hear(said, waiting: waiting)
        case .undo(let id):
            let reply = desk.undo(id)
            SpokenSync.send(.shared)
            if !waiting, let reply { WCSession.default.transferUserInfo(WatchTalk.reply(reply).message) }
            return reply
        case .reply: return nil
        }
    }

    /// With the watch app installed, the iPhone has to reach the AI while it's locked in a pocket.
    private func watchChanged(_ installed: Bool) {
        guard SecretAccess.whileLocked != installed else { return }
        SecretAccess.whileLocked = installed
        OpenAIKey.shared.protect()
        ChatGPTAccount.shared.protect()
    }

    /// WatchConnectivity's reply can be called from any thread.
    private struct Answer: @unchecked Sendable { let send: ([String: Any]) -> Void }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        sessionWatchStateDidChange(session)
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let installed = session.isPaired && session.isWatchAppInstalled
        Task { @MainActor in watchChanged(installed) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    /// Another watch was put on.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(
        _ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let answer = Answer(send: replyHandler)
        guard let talk = WatchTalk(message) else { return answer.send([:]) }
        Task { @MainActor in
            answer.send((await receive(talk, waiting: true)).map { WatchTalk.reply($0).message } ?? [:])
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let talk = WatchTalk(userInfo) else { return }
        Task { @MainActor in _ = await receive(talk, waiting: false) }
    }
}
