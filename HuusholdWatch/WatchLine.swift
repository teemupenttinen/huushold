import Foundation
import Observation
import WatchConnectivity

/// The watch's end of the line to the iPhone. What's said is saved here first and stays until the iPhone has answered.
@MainActor @Observable
final class WatchLine: NSObject {
    struct Entry: Codable, Identifiable, Equatable {
        var said: WatchSaid
        /// Nil while the iPhone hasn't been reached.
        var reply: WatchReply?
        var id: UUID { said.id }
    }

    static let shared = WatchLine()
    private static let kept = 12

    /// Newest first.
    private(set) var entries: [Entry] = []
    /// The one on screen.
    var shown: UUID?
    /// On its way to the iPhone right now.
    private(set) var sending: Set<UUID> = []

    @ObservationIgnored private let file = URL.applicationSupportDirectory.appending(path: "Said.json")

    private override init() {
        super.init()
        entries = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func say(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let said = WatchSaid(text: text)
        entries.insert(Entry(said: said), at: 0)
        // One the iPhone hasn't heard yet is never dropped.
        entries = entries.enumerated().filter { $0.offset < Self.kept || $0.element.reply == nil }.map(\.element)
        save()
        shown = said.id
        send(said)
    }

    func again(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].said.again = true
        entries[index].reply = nil
        save()
        send(entries[index].said)
    }

    func undo(_ id: UUID) {
        guard !sending.contains(id) else { return }
        sending.insert(id)
        Task {
            defer { sending.remove(id) }
            if case .reply(let reply)? = await ask(.undo(id)) { take(reply) } else { queue(.undo(id)) }
        }
    }

    /// When the app is opened: whatever hasn't been answered is asked about again. The iPhone does each only once.
    func resend() {
        for entry in entries where [nil, .working, .locked].contains(entry.reply?.state) { send(entry.said) }
    }

    private func send(_ said: WatchSaid) {
        guard !sending.contains(said.id) else { return }
        sending.insert(said.id)
        Task {
            defer { sending.remove(said.id) }
            if case .reply(let reply)? = await ask(.said(said)) { take(reply) } else { queue(.said(said)) }
        }
    }

    /// Nil when the iPhone isn't reached. Just after the app starts, that takes a moment to know.
    private func ask(_ talk: WatchTalk) async -> WatchTalk? {
        let session = WCSession.default
        for _ in 0..<20 where !(session.activationState == .activated && session.isReachable) {
            try? await Task.sleep(for: .milliseconds(150))
        }
        guard session.activationState == .activated, session.isReachable else { return nil }
        return await withCheckedContinuation { continuation in
            // WatchConnectivity calls exactly one of these, on a thread of its own.
            session.sendMessage(
                talk.message, replyHandler: { @Sendable in continuation.resume(returning: WatchTalk($0)) },
                errorHandler: { @Sendable _ in continuation.resume(returning: nil) })
        }
    }

    /// watchOS delivers it once the iPhone is near, also when this app is closed.
    private func queue(_ talk: WatchTalk) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard !session.outstandingUserInfoTransfers.contains(where: { WatchTalk($0.userInfo) == talk }) else { return }
        session.transferUserInfo(talk.message)
    }

    private func take(_ reply: WatchReply) {
        guard let index = entries.firstIndex(where: { $0.id == reply.id }) else { return }
        // "Still working" can arrive after the answer itself.
        if reply.state == .working, let old = entries[index].reply, old.state != .working { return }
        entries[index].reply = reply
        entries[index].said.again = false
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

extension WatchLine: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        Task { @MainActor in resend() }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard case .reply(let reply)? = WatchTalk(userInfo) else { return }
        Task { @MainActor in take(reply) }
    }
}
