import Foundation
import Observation
import Security

/// A personal OpenAI API key typed in on this device. It is kept in this
/// device's Keychain only: never synced, never part of a CloudKit row, and
/// never built into the app. Requests are billed to the key owner's API account.
@MainActor @Observable
final class OpenAIKey {
    static let shared = OpenAIKey()
    static let suggestedModel = "gpt-6.1-terra"
    static let keysURL = URL(string: "https://platform.openai.com/api-keys")!
    static let usageURL = URL(string: "https://platform.openai.com/usage")!
    static let pricingURL = URL(string: "https://openai.com/api/pricing/")!
    private static let modelDefault = "openai.model"

    private var secret: String?
    private(set) var busy = false
    private(set) var message: String?
    /// The models the key can list. Empty when the key may not list models.
    private(set) var models: [String] = []
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: Self.modelDefault) }
    }

    var hasKey: Bool { secret != nil }
    var isReady: Bool { secret != nil && !model.trimmed.isEmpty && !busy }
    /// The end of the key, so the person can tell which key is stored.
    var hint: String? { secret.map { "…" + $0.suffix(4) } }

    init() {
        model = UserDefaults.standard.string(forKey: Self.modelDefault) ?? Self.suggestedModel
        load()
    }

    /// The Keychain refuses access while the device is locked, so the app calls this again when it becomes active.
    func load() {
        guard secret == nil else { return }
        secret = try? KeyItem.read()
    }

    /// See `SecretAccess`.
    func protect() { SecretAccess.protect(KeyItem.query) }

    func token() throws -> String {
        guard let secret else { throw ChatFailure.unauthorised }
        return secret
    }

    /// Checks the key with OpenAI and stores it only when OpenAI accepts it.
    func save(_ typed: String) async {
        let key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy else { return }
        guard key.hasPrefix("sk-"), key.count > 20, !key.contains(where: \.isWhitespace) else {
            message = String(localized: "That doesn’t look like an OpenAI API key. It starts with “sk-”.")
            return
        }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let listed = try await Self.listModels(key)
            try KeyItem.write(key)
            secret = key
            apply(listed)
        } catch ChatFailure.restricted {
            // A key restricted to the Responses API can't list models. It still
            // works for questions, so keep it and let the person name the model.
            do {
                try KeyItem.write(key)
                secret = key
                models = []
                message = String(localized: "Key saved. It can’t list models, so check the model name below.")
            } catch { message = String(localized: "The key couldn’t be stored on this iPhone.") }
        } catch ChatFailure.unauthorised {
            message = String(localized: "OpenAI didn’t accept this key. Check that you copied all of it.")
        } catch ChatFailure.offline {
            message = String(localized: "No connection to OpenAI. Try again when you’re online.")
        } catch {
            message = String(localized: "The key couldn’t be checked. Try again in a moment.")
        }
    }

    func refreshModels() async {
        guard let secret, !busy else { return }
        busy = true
        defer { busy = false }
        if let listed = try? await Self.listModels(secret) { apply(listed) }
    }

    func remove() {
        do {
            try KeyItem.delete()
            secret = nil
            models = []
            message = nil
        } catch { message = String(localized: "The key couldn’t be removed from this iPhone.") }
    }

    private func apply(_ listed: [String]) {
        models = Self.chatModels(listed)
        if !models.isEmpty, !models.contains(model) {
            model = models.contains(Self.suggestedModel) ? Self.suggestedModel : Self.preferred(models)
        }
        message = nil
    }

    /// Models that answer text through the Responses API. Audio, image,
    /// embedding, moderation and realtime models can't answer Ask Huushold.
    nonisolated static func chatModels(_ ids: [String]) -> [String] {
        let excluded = [
            "audio", "realtime", "tts", "transcribe", "whisper", "image", "dall-e", "embedding", "moderation",
            "search", "instruct", "codex", "computer-use", "deep-research", "sora", "babbage", "davinci",
        ]
        let chosen = ids.filter { id in
            let id = id.lowercased()
            let family = id.hasPrefix("gpt-") || id.hasPrefix("chatgpt-") || (id.first == "o" && id.dropFirst().first?.isNumber == true)
            return family && !excluded.contains { id.contains($0) } && !id.hasPrefix("gpt-3")
        }
        // Dated snapshots (gpt-x-2025-08-07) repeat their alias, so list aliases first.
        return Array(Set(chosen)).sorted { a, b in
            let (da, db) = (a.dated, b.dated)
            return da != db ? !da : a.localizedStandardCompare(b) == .orderedDescending
        }
    }

    nonisolated private static func preferred(_ models: [String]) -> String {
        models.first { $0.contains("mini") && !$0.dated } ?? models[0]
    }

    nonisolated private static func listModels(_ key: String) async throws -> [String] {
        struct List: Decodable {
            struct Entry: Decodable { let id: String }
            let data: [Entry]
        }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw ChatFailure.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 401: throw ChatFailure.unauthorised
        case 403: throw ChatFailure.restricted
        default: throw ChatFailure.unavailable
        }
        guard let list = try? JSONDecoder().decode(List.self, from: data) else { throw ChatFailure.invalidResponse }
        return list.data.map(\.id)
    }
}

extension String {
    /// True for a dated snapshot such as `gpt-5-mini-2025-08-07`.
    fileprivate var dated: Bool { range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }
}

private enum KeyItem {
    static var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: (Bundle.main.bundleIdentifier ?? "Huushold") + ".openai",
            kSecAttrAccount: "api-key",
            kSecAttrSynchronizable: false,
        ]
    }

    static func read() throws -> String? {
        var request = query
        request[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = item as? Data else { throw ChatFailure.unauthorised }
        return String(data: bytes, encoding: .utf8)
    }

    static func write(_ key: String) throws {
        let changes: [CFString: Any] = [
            kSecValueData: Data(key.utf8),
            kSecAttrAccessible: SecretAccess.level,
        ]
        let result = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if result == errSecItemNotFound {
            let item = query.merging(changes) { _, new in new }
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw IdentityFailure.storage }
        } else if result != errSecSuccess {
            throw IdentityFailure.storage
        }
    }

    static func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw IdentityFailure.storage }
    }
}
