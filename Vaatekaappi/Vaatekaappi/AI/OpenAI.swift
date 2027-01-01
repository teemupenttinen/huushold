import Foundation
import Observation
import Security

/// The person's own OpenAI key and the requests made with it. The key stays in this iPhone's Keychain.
@MainActor @Observable
final class OpenAI {
    static let keysURL = URL(string: "https://platform.openai.com/api-keys")!

    private var key: String?
    private(set) var checking = false
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "openai.model") }
    }

    var hasKey: Bool { key != nil }
    /// The end of the key, so the person can tell which one is saved.
    var hint: String { key.map { "…" + $0.suffix(4) } ?? "" }

    init() {
        model = UserDefaults.standard.string(forKey: "openai.model") ?? AIRequest.suggestedModel
        load()
    }

    /// The Keychain can't be read while the iPhone is locked, so the app calls this again when it becomes active.
    func load() {
        if key == nil { key = KeyItem.read() }
    }

    /// Saves the key once OpenAI has accepted it. Returns what went wrong, if anything.
    func save(_ typed: String) async -> String? {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed.hasPrefix("sk-"), typed.count > 20, !typed.contains(where: \.isWhitespace) else {
            return "Tämä ei näytä OpenAI-avaimelta. Avain alkaa merkeillä sk-."
        }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.setValue("Bearer " + typed, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        do {
            let (_, response) = try await Self.send(request)
            let status = (response as? HTTPURLResponse)?.statusCode
            // 403 is a key that may only make requests, which is all the app needs.
            if status != 403 { try AIRequest.check(status: status) }
        } catch {
            return error.localizedDescription
        }
        guard KeyItem.write(typed) else { return "Avainta ei voitu tallentaa tähän iPhoneen." }
        key = typed
        return nil
    }

    func removeKey() {
        if KeyItem.delete() { key = nil }
    }

    func recognise(_ photo: Data, child: UUID) async throws -> [Garment] {
        try await Recognition.garments(from: ask(Recognition.body(photo: photo, model: model)), child: child)
    }

    func advise(_ wardrobe: Wardrobe, child: Child, season: Season) async throws -> Advice {
        try await Advice(json: ask(Advice.body(situation: Advice.situation(wardrobe, child: child, season: season), model: model)))
    }

    private func ask(_ body: Data) async throws -> String {
        guard let key else { throw AIFailure.noKey }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 120
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await Self.send(request)
        try AIRequest.check(status: (response as? HTTPURLResponse)?.statusCode)
        return try AIRequest.text(from: data)
    }

    private nonisolated static func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            return try await session.data(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw AIFailure.offline
        }
    }
}

private enum KeyItem {
    private static var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "vaatekaappi.openai", kSecAttrAccount: "api-key",
            kSecAttrSynchronizable: false,
        ]
    }

    static func read() -> String? {
        var request = query
        request[kSecReturnData] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ key: String) -> Bool {
        let values: [CFString: Any] = [
            kSecValueData: Data(key.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }

    static func delete() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
