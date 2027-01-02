import AuthenticationServices
import Foundation
import Observation
import Security
import SwiftUI

/// The linked account belongs to this device. No account data is part of a CloudKit sync row.
@MainActor @Observable
final class ChatGPTAccount {
    /// One for the whole app: refreshing the plan's token replaces it, so two copies would sign each other out.
    static let shared = ChatGPTAccount()
    static let usageURL = URL(string: "https://chatgpt.com/settings/usage")!
    private let configuration = ChatGPTConfiguration()
    private var connection: Connection?
    @ObservationIgnored private var refreshing: Task<String, Error>?
    private(set) var busy = false
    private(set) var message: String?

    var isConfigured: Bool { configuration != nil }
    var isConnected: Bool { connection != nil }
    var email: String? { connection?.email }
    var supportsPlan: Bool { configuration?.planEnabled == true }
    var canUsePlan: Bool {
        !busy && supportsPlan && connection?.enabled == true && connection?.access != nil
    }

    init() {
        load()
    }

    /// Read the linked account from the Keychain. A silent push can launch the
    /// app while the device is locked, when the Keychain refuses access, so the
    /// app calls this again when it becomes active.
    func load() {
        guard let configuration, connection == nil, !busy else { return }
        do {
            if let stored = try Connection.read(), stored.clientID == configuration.clientID {
                connection = stored
                message = nil
            }
        } catch Connection.Locked.device {
            return  // Try again when the app is active.
        } catch { message = IdentityFailure.storage.localizedDescription }
    }

    /// See `SecretAccess`.
    func protect() { SecretAccess.protect(Connection.query) }

    func signIn(using browser: WebAuthenticationSession, requestPlan: Bool) async {
        guard !busy, let configuration else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            if let refreshing { _ = try? await refreshing.value }
            let attempt = try SignInAttempt(configuration: configuration, requestPlan: requestPlan)
            let provider = try await OpenAIIdentity.discover()
            let url = try attempt.authorizationURL(provider.authorization_endpoint, reconsent: isConnected)
            let callback = try await browser.authenticate(
                using: url,
                callback: .https(host: configuration.callbackHost, path: ChatGPTConfiguration.path),
                additionalHeaderFields: [:]
            )
            let tokens = try await provider.exchange(attempt.grant(for: callback))
            let claims = try await provider.verify(tokens, for: attempt)
            if let existing = connection, existing.subject != claims.sub {
                throw IdentityFailure.wrongAccount
            }
            var value = Connection(
                clientID: configuration.clientID, subject: claims.sub,
                email: claims.email_verified == true ? claims.email : nil)
            // A token response may omit `scope` when it matches the request
            // (RFC 6749, section 5.1), so only an explicit narrower grant refuses.
            if attempt.requestPlan, tokens.planGranted != false {
                try value.replaceTokens(tokens)
                value.enabled = true
            }
            try save(value)
            if requestPlan && !value.enabled {
                message = String(localized: "You’re signed in. Your ChatGPT plan wasn’t authorized for requests.")
            }
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            message = (error as? IdentityFailure ?? .credentials).localizedDescription
        }
    }

    func setPlan(_ enabled: Bool, using browser: WebAuthenticationSession) async {
        guard !busy, var value = connection else { return }
        if enabled && value.access == nil {
            await signIn(using: browser, requestPlan: true)
            return
        }
        value.enabled = enabled && supportsPlan
        do {
            try save(value)
            message = nil
        } catch { message = IdentityFailure.storage.localizedDescription }
    }

    /// The caller may ask for one refresh after a 401. All callers share the same rotating grant.
    func accessToken(forceRefresh: Bool = false) async throws -> String {
        guard canUsePlan, let value = connection, let access = value.access else {
            throw IdentityFailure.noPermission
        }
        if let refreshing { return try await refreshing.value }
        if !forceRefresh, value.expires.timeIntervalSinceNow > 60 { return access }
        let job = Task<String, Error> {
            defer { refreshing = nil }
            do {
                guard let refresh = value.refresh else { throw IdentityFailure.expired }
                let provider = try await OpenAIIdentity.discover()
                let result = try await provider.exchange([
                    "grant_type": "refresh_token", "client_id": value.clientID, "refresh_token": refresh,
                    "resource": ChatGPTConfiguration.resource,
                ])
                guard var current = connection, current.subject == value.subject else {
                    throw IdentityFailure.noPermission
                }
                // The old refresh token is spent once the server rotates it. Keep
                // the new one before anything else can fail, or the next refresh
                // is rejected as a reuse and the user is signed out.
                if let rotated = result.refresh_token, !rotated.isEmpty {
                    current.refresh = rotated
                    connection = current
                    try? current.write()
                }
                if result.planGranted == false {
                    current.clearTokens()
                    try save(current)
                    throw IdentityFailure.noPermission
                }
                try current.replaceTokens(result)
                try save(current)
                guard canUsePlan, let newAccess = current.access else { throw IdentityFailure.noPermission }
                return newAccess
            } catch IdentityFailure.expired {
                if var current = connection {
                    current.clearTokens()
                    try save(current)
                }
                message = IdentityFailure.expired.localizedDescription
                throw IdentityFailure.expired
            }
        }
        refreshing = job
        return try await job.value
    }

    func disconnect() async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        if let refreshing { _ = try? await refreshing.value }
        if let value = connection, let token = value.refresh {
            for attempt in 0...1 {
                do {
                    let provider = try await OpenAIIdentity.discover()
                    try await provider.revoke(token, clientID: value.clientID)
                    break
                } catch {
                    if attempt == 0 {
                        try? await Task.sleep(for: .seconds(1))
                    } else {
                        message = String(localized: "Signed out here. To confirm disconnection, remove Huushold in ChatGPT settings.")
                    }
                }
            }
        }
        do {
            try Connection.delete()
            connection = nil
        } catch { message = IdentityFailure.storage.localizedDescription }
    }

    private func save(_ value: Connection) throws {
        try value.write()
        connection = value
    }
}

private struct Connection: Codable {
    let clientID: String
    let subject: String
    let email: String?
    var enabled = false
    var access: String?
    var refresh: String?
    var expires = Date.distantPast

    mutating func clearTokens() {
        enabled = false
        access = nil
        refresh = nil
        expires = .distantPast
    }

    enum Locked: Error { case device }

    mutating func replaceTokens(_ result: OpenAIIdentity.Tokens) throws {
        if let rotated = result.refresh_token, !rotated.isEmpty { refresh = rotated }
        guard let token = result.access_token, !token.isEmpty else { throw IdentityFailure.invalid }
        access = token
        // `expires_in` is recommended, not required. Assume a short lifetime;
        // a 401 triggers one refresh anyway.
        let duration = result.expires_in.flatMap { $0 > 0 ? $0 : nil } ?? 600
        expires = Date().addingTimeInterval(duration)
    }

    static var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: (Bundle.main.bundleIdentifier ?? "Huushold") + ".chatgpt",
            kSecAttrAccount: "linked-account",
            kSecAttrSynchronizable: false,
        ]
    }

    static func read() throws -> Self? {
        var request = query
        request[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        if status == errSecInteractionNotAllowed { throw Locked.device }
        guard status == errSecSuccess, let bytes = item as? Data else { throw IdentityFailure.storage }
        return try JSONDecoder().decode(Self.self, from: bytes)
    }

    func write() throws {
        let changes: [CFString: Any] = [
            kSecValueData: try JSONEncoder().encode(self),
            kSecAttrAccessible: SecretAccess.level,
        ]
        let result = SecItemUpdate(Self.query as CFDictionary, changes as CFDictionary)
        if result == errSecItemNotFound {
            let item = Self.query.merging(changes) { _, rhs in rhs }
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
