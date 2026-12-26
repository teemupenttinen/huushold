import Foundation

/// Debug builds can send Ask Huushold to Claude on the developer's Mac through
/// `Tools/claude-bridge.py`, which answers the OpenAI calls by running `claude`.
/// Release builds never offer it.
enum LocalClaude {
    static let via = String(localized: "Via Claude on your Mac")
    static let defaultAddress = "http://127.0.0.1:8787/v1"

    #if DEBUG
        /// Settings → Developer, or the `-localClaude` launch argument.
        static var enabled: Bool {
            UserDefaults.standard.bool(forKey: "dev.localClaude")
                || ProcessInfo.processInfo.arguments.contains("-localClaude")
        }
    #else
        static let enabled = false
    #endif

    static var address: String {
        let saved = UserDefaults.standard.string(forKey: "dev.localClaudeURL")?.trimmed ?? ""
        return saved.isEmpty ? defaultAddress : saved
    }

    static var route: OpenAIRoute? {
        guard enabled, let base = URL(string: address) else { return nil }
        return OpenAIRoute(via: via, model: "claude", keyed: true, token: { _ in "local" }, base: base)
    }

    /// The failures, worded for the bridge.
    struct Failure: LocalizedError {
        let failure: ChatFailure
        init(_ failure: ChatFailure) { self.failure = failure }
        var errorDescription: String? {
            switch failure {
            case .offline:
                String(localized: "Can’t reach Claude at \(LocalClaude.address). Start the bridge on your Mac with python3 Tools/claude-bridge.py.")
            case .unavailable, .invalidResponse:
                String(localized: "Claude on your Mac couldn’t answer. The bridge’s Terminal window shows why.")
            default: failure.localizedDescription.replacingOccurrences(of: "ChatGPT", with: "Claude")
            }
        }
    }

    /// Whether the bridge answers, for the Settings row.
    static func check() async -> Bool {
        guard let url = URL(string: address)?.appendingPathComponent("models") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        let response = try? await URLSession.shared.data(for: request).1 as? HTTPURLResponse
        return response?.statusCode == 200
    }
}
