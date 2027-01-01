import Foundation
import Network
import Observation

/// Claude on a computer at home, for every phone of the household. `Tools/claude-bridge.py --home` answers there the
/// same calls as OpenAI. This knows whether the computer can be reached, and what this iPhone allows.
@MainActor @Observable
final class HomeClaude {
    static let shared = HomeClaude()

    private struct Visit {
        var bridge: HomeSetup.Bridge
        var reach: HomeReach
        var at: Date
    }
    private var last: Visit?
    private(set) var checking = false
    private let network = NWPathMonitor()

    /// Ask on this iPhone goes to the computer at home. On unless another is chosen under Answers from.
    var used: Bool {
        didSet { UserDefaults.standard.set(!used, forKey: "ask.skipsHome") }
    }
    /// OpenAI may answer on this iPhone when the computer can't be reached. Asked for with what it sends.
    var spare: Bool {
        didSet { UserDefaults.standard.set(spare, forKey: "ask.spare") }
    }
    /// Claude may manage the household. OpenAI has a consent of its own, `ask.agentAgreed`.
    var agreed: Bool {
        didSet { UserDefaults.standard.set(agreed, forKey: "ask.homeAgreed") }
    }
    /// Claude may look for suggestions every day. Nil when not asked yet. OpenAI's is `ahead.ai`.
    var ahead: Bool? {
        didSet { UserDefaults.standard.set(ahead, forKey: "ahead.home") }
    }

    private init() {
        let saved = UserDefaults.standard
        used = !saved.bool(forKey: "ask.skipsHome")
        spare = saved.bool(forKey: "ask.spare")
        agreed = saved.bool(forKey: "ask.homeAgreed")
        ahead = saved.object(forKey: "ahead.home") as? Bool
        network.pathUpdateHandler = { _ in
            // Another network, so what was known about the computer no longer holds.
            Task { @MainActor in HomeClaude.shared.forget() }
        }
        network.start(queue: .main)
    }

    /// The computer paired with the home, on whichever phone.
    var bridge: HomeSetup.Bridge? {
        guard let bridge = NestStore.shared.board.setup?.bridge, bridge.url != nil else { return nil }
        return bridge
    }

    /// Whether questions from this iPhone go to the computer first.
    var answers: Bool { used && bridge != nil }

    /// As it was found the last time, if it's been tried.
    var reach: HomeReach? { last?.bridge == bridge ? last?.reach : nil }

    /// Claude at home, to be asked once the computer has answered. `spare` is who else may be asked then.
    func route(spare: OpenAIRoute?) -> OpenAIRoute? {
        guard used, let bridge, let url = bridge.url else { return nil }
        return OpenAIRoute(
            via: HomeAnswer.home.via, model: "claude", keyed: true, token: { _ in bridge.token }, base: url,
            atHome: true, unchecked: true, spare: spare.map { [$0] } ?? [])
    }

    /// Whether the computer answers now. Remembered for a minute, so each question doesn't wait for it.
    @discardableResult func check(again: Bool = false) async -> HomeReach {
        guard let bridge else { return .silent }
        if !again, let last, last.bridge == bridge, last.at.timeIntervalSinceNow > -60 { return last.reach }
        checking = true
        defer { checking = false }
        let found = await ask(bridge)
        if !Task.isCancelled { last = Visit(bridge: bridge, reach: found, at: .now) }
        return found
    }

    /// Try the computer again the next time, for example after a question to it failed.
    func forget() {
        last?.at = .distantPast
    }

    /// Asks the computer to show that it has the code, without sending the code itself.
    func ask(_ bridge: HomeSetup.Bridge) async -> HomeReach {
        guard let url = bridge.url else { return .refused }
        let nonce = UUID().uuidString
        var request = URLRequest(url: url.appendingPathComponent("hello"))
        request.setValue("Proof \(nonce) \(HomeSetup.Bridge.proof("phone", nonce, token: bridge.token))", forHTTPHeaderField: "Authorization")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else {
            return network.currentPath.usesInterfaceType(.cellular) ? .away : .silent
        }
        if http.statusCode == 401 { return .refused }
        struct Hello: Decodable { let proof: String }
        guard http.statusCode == 200, let hello = try? JSONDecoder().decode(Hello.self, from: data),
            hello.proof == HomeSetup.Bridge.proof("computer", nonce, token: bridge.token)
        else { return .silent }
        return .awake
    }
}

/// The failures, worded for the computer at home.
struct HomeFailure: LocalizedError {
    let errorDescription: String?

    init(_ reach: HomeReach) { errorDescription = Self.words(reach) }

    init(_ failure: ChatFailure) {
        errorDescription = switch failure {
        case .offline: Self.words(.silent)
        case .unauthorised: Self.words(.refused)
        case .unavailable, .invalidResponse, .noModel, .restricted:
            String(localized: "Claude at home couldn’t answer. The window on the computer shows why.")
        default: failure.localizedDescription.replacingOccurrences(of: "ChatGPT", with: "Claude")
        }
    }

    private static func words(_ reach: HomeReach) -> String {
        reach == .refused
            ? String(localized: "The computer at home has a new code. Pair it again under The home’s AI.")
            : String(localized: "Can’t reach the computer at home. Check that it’s on and awake, and that you’re on the home’s Wi-Fi.")
    }
}
