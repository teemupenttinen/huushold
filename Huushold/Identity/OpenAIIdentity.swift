import CryptoKit
import Foundation
import Security

enum IdentityFailure: LocalizedError {
    case unavailable, rejected, invalid, expired, credentials, noPermission, wrongAccount, storage

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "ChatGPT sign-in isn’t configured for this build.")
        case .rejected: String(localized: "Sign-in was declined. You can still use Huushold.")
        case .invalid: String(localized: "Huushold couldn’t verify the ChatGPT sign-in. Please try again.")
        case .expired: String(localized: "Your session expired. Sign in to ChatGPT again.")
        case .credentials: String(localized: "ChatGPT couldn’t connect. Check your connection and try again.")
        case .noPermission: String(localized: "Your ChatGPT plan isn’t enabled for Huushold.")
        case .wrongAccount: String(localized: "This account differs from the one you linked. Disconnect it before changing accounts.")
        case .storage: String(localized: "Huushold couldn’t access the Keychain. Unlock your device and try again.")
        }
    }
}

struct ChatGPTConfiguration {
    static let path = "/oauth/chatgpt/callback"
    static let resource = "https://api.openai.com/v1"
    static let planScope = "chatgpt.tokens.use.direct"
    let clientID: String
    let callbackHost: String
    let planEnabled: Bool
    var redirect: String { "https://\(callbackHost)\(Self.path)" }

    init?(values: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        guard let id = values["ChatGPTClientID"] as? String,
            !id.isEmpty, id != "dynamic_agent_client", !id.contains("$"),
            let host = (values["ChatGPTCallbackHost"] as? String)?.lowercased(),
            host.contains("."), !host.hasSuffix(".invalid"),
            host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }),
            host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                !$0.isEmpty && !$0.hasPrefix("-") && !$0.hasSuffix("-")
            })
        else { return nil }
        clientID = id
        callbackHost = host
        planEnabled =
            (values["ChatGPTPlanUsage"] as? Bool == true)
            || (values["ChatGPTPlanUsage"] as? NSString)?.boolValue == true
    }
}

extension Data {
    fileprivate var urlBase64: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    fileprivate init(urlBase64: String) throws {
        let value = urlBase64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = value + String(repeating: "=", count: (4 - value.utf8.count % 4) % 4)
        guard !value.isEmpty, let data = Data(base64Encoded: padded), data.urlBase64 == urlBase64 else {
            throw IdentityFailure.invalid
        }
        self = data
    }
}

struct SignInAttempt {
    let configuration: ChatGPTConfiguration
    let requestPlan: Bool
    let state: String
    let nonce: String
    private let verifier: String
    private let deadline = ContinuousClock.now.advanced(by: .seconds(900))

    init(configuration: ChatGPTConfiguration, requestPlan: Bool) throws {
        func randomValue() throws -> String {
            var bytes = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
                throw IdentityFailure.credentials
            }
            return Data(bytes).urlBase64
        }
        self.configuration = configuration
        self.requestPlan = requestPlan && configuration.planEnabled
        state = try randomValue()
        nonce = try randomValue()
        verifier = try randomValue()
    }

    func authorizationURL(_ endpoint: URL, reconsent: Bool) throws -> URL {
        var parameters = [
            "client_id": configuration.clientID, "redirect_uri": configuration.redirect,
            "state": state, "nonce": nonce, "scope": "openid profile email", "response_type": "code",
            "code_challenge_method": "S256", "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).urlBase64,
        ]
        if requestPlan {
            parameters["scope"] =
                "openid profile email offline_access resource.invoke \(ChatGPTConfiguration.planScope)"
            parameters["resource"] = ChatGPTConfiguration.resource
            if reconsent { parameters["prompt"] = "consent" }
        }
        var target = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        target?.percentEncodedQuery = OpenAIIdentity.form(parameters)
        guard let url = target?.url else { throw IdentityFailure.invalid }
        return url
    }

    func grant(for callback: URL) throws -> [String: String] {
        guard ContinuousClock.now < deadline else { throw IdentityFailure.expired }
        guard let url = URLComponents(url: callback, resolvingAgainstBaseURL: false),
            url.scheme == "https", url.host == configuration.callbackHost,
            url.percentEncodedPath == ChatGPTConfiguration.path,
            url.user == nil, url.password == nil, url.port == nil, url.fragment == nil
        else {
            throw IdentityFailure.invalid
        }
        let items = url.queryItems ?? []
        var fields = [String: String]()
        for item in items {
            guard fields[item.name] == nil else { throw IdentityFailure.invalid }
            fields[item.name] = item.value ?? ""
        }
        guard fields["state"] == state, fields["iss"].map({ $0 == OpenAIIdentity.issuer }) ?? true,
            fields["client_id"].map({ $0 == configuration.clientID }) ?? true
        else {
            throw IdentityFailure.invalid
        }
        if fields["error"] == "access_denied" { throw IdentityFailure.rejected }
        guard fields["error"] == nil, let code = fields["code"], !code.isEmpty else { throw IdentityFailure.invalid }
        var data = [
            "client_id": configuration.clientID, "code": code, "code_verifier": verifier,
            "grant_type": "authorization_code", "redirect_uri": configuration.redirect,
        ]
        if requestPlan { data["resource"] = ChatGPTConfiguration.resource }
        return data
    }
}

struct OpenAIIdentity: Decodable {
    static let issuer = "https://auth.openai.com"
    private let issuer: String
    let authorization_endpoint: URL
    private let token_endpoint: URL
    private let jwks_uri: URL
    private let revocation_endpoint: URL?

    struct Tokens: Decodable {
        let access_token: String?
        let token_type: String?
        let id_token: String?
        let refresh_token: String?
        let expires_in: TimeInterval?
        let scope: String?
        var planGranted: Bool? {
            guard let scope else { return nil }
            let granted = Set(scope.split(separator: " ").map(String.init))
            return granted.isSuperset(of: ["resource.invoke", ChatGPTConfiguration.planScope])
        }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let transport: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func form(_ fields: [String: String]) -> String {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return fields.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: safe) ?? "")
        }.joined(separator: "&")
    }

    private static func send(_ endpoint: URL, data: [String: String]? = nil) async throws -> Data {
        guard endpoint.scheme == "https", endpoint.host == "auth.openai.com", endpoint.port == nil,
            endpoint.user == nil, endpoint.password == nil, endpoint.fragment == nil
        else {
            throw IdentityFailure.invalid
        }
        var request = URLRequest(url: endpoint)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let data {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(form(data).utf8)
        }
        let (body, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            struct Problem: Decodable { let error: String }
            if let error = try? JSONDecoder().decode(Problem.self, from: body).error,
                [
                    "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
                    "refresh_token_invalidated", "refresh_token_reused",
                ].contains(error)
            {
                throw IdentityFailure.expired
            }
            throw IdentityFailure.credentials
        }
        return body
    }

    static func discover() async throws -> Self {
        let url = URL(string: issuer + "/.well-known/openid-configuration")!
        let service = try JSONDecoder().decode(Self.self, from: await send(url))
        guard service.issuer == issuer, service.authorization_endpoint.scheme == "https",
            service.authorization_endpoint.host == "auth.openai.com",
            service.authorization_endpoint.user == nil, service.authorization_endpoint.password == nil,
            service.authorization_endpoint.port == nil, service.authorization_endpoint.fragment == nil
        else {
            throw IdentityFailure.invalid
        }
        return service
    }

    func exchange(_ form: [String: String]) async throws -> Tokens {
        let data = try await Self.send(token_endpoint, data: form)
        let result = try JSONDecoder().decode(Tokens.self, from: data)
        if let kind = result.token_type, kind.lowercased() != "bearer" { throw IdentityFailure.invalid }
        return result
    }

    func revoke(_ token: String, clientID: String) async throws {
        guard let endpoint = revocation_endpoint else { throw IdentityFailure.credentials }
        _ = try await Self.send(
            endpoint,
            data: [
                "token": token, "token_type_hint": "refresh_token", "client_id": clientID,
            ])
    }

    func verify(_ tokens: Tokens, for attempt: SignInAttempt) async throws -> Claims {
        guard let raw = tokens.id_token else { throw IdentityFailure.invalid }
        let keys = try await Self.send(jwks_uri)
        return try Self.verify(idToken: raw, keys: keys, attempt: attempt, access: tokens.access_token)
    }

    struct Claims: Decodable {
        let iss, sub, nonce: String
        let azp, at_hash, email: String?
        let email_verified: Bool?
        let exp, iat: TimeInterval
        let nbf: TimeInterval?
        let aud: Audience

        struct Audience: Decodable {
            let ids: [String]
            init(from decoder: Decoder) throws {
                let box = try decoder.singleValueContainer()
                if let id = try? box.decode(String.self) { ids = [id] } else { ids = try box.decode([String].self) }
            }
        }
    }

    static func verify(idToken: String, keys: Data, attempt: SignInAttempt, access: String?) throws -> Claims {
        struct Header: Decodable {
            let alg, kid: String
            let crit: [String]?
        }
        struct KeySet: Decodable { let keys: [JWK] }
        let decoder = JSONDecoder()
        let parts = idToken.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { throw IdentityFailure.invalid }
        let header = try decoder.decode(Header.self, from: Data(urlBase64: parts[0]))
        guard header.alg == "RS256", !header.kid.isEmpty, header.crit == nil else { throw IdentityFailure.invalid }
        // Only the issuer's discovery document can choose the key source.
        let matches = try decoder.decode(KeySet.self, from: keys).keys.filter { $0.kid == header.kid }
        guard matches.count == 1, let key = try matches.first?.key() else { throw IdentityFailure.invalid }
        let message = Data((parts[0] + "." + parts[1]).utf8)
        let signature = try Data(urlBase64: parts[2])
        guard
            SecKeyVerifySignature(
                key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData,
                signature as CFData, nil)
        else { throw IdentityFailure.invalid }
        let claims = try decoder.decode(Claims.self, from: Data(urlBase64: parts[1]))
        let now = Date().timeIntervalSince1970
        let clientID = attempt.configuration.clientID
        guard claims.iss == issuer, !claims.sub.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            claims.aud.ids.contains(clientID),
            (claims.aud.ids.count == 1 && claims.azp == nil) || claims.azp == clientID,
            claims.iat <= now + 5, claims.exp > now - 5, claims.exp > claims.iat,
            (claims.nbf ?? 0) <= now + 5, claims.nonce == attempt.nonce
        else { throw IdentityFailure.invalid }
        if let hash = claims.at_hash {
            guard let access, hash == Data(SHA256.hash(data: Data(access.utf8)).prefix(16)).urlBase64 else {
                throw IdentityFailure.invalid
            }
        }
        return claims
    }

    private struct JWK: Decodable {
        let kid, kty, use, alg, n, e: String?
        let key_ops: [String]?

        func key() throws -> SecKey {
            guard kty == "RSA", use == nil || use == "sig", alg == nil || alg == "RS256",
                key_ops?.contains("verify") ?? true, let n, let e
            else { throw IdentityFailure.invalid }
            let modulus = try Data(urlBase64: n)
            let exponent = try Data(urlBase64: e)
            guard (256...1024).contains(modulus.count), (1...8).contains(exponent.count) else {
                throw IdentityFailure.invalid
            }
            // SecKey accepts RSA public keys in PKCS#1 DER (a sequence of two positive integers).
            func field(_ tag: UInt8, _ body: Data) -> Data {
                var out = Data([tag])
                if body.count < 128 {
                    out.append(UInt8(body.count))
                } else if body.count < 256 {
                    out.append(contentsOf: [0x81, UInt8(body.count)])
                } else {
                    out.append(contentsOf: [0x82, UInt8(body.count >> 8), UInt8(body.count & 255)])
                }
                return out + body
            }
            func integer(_ value: Data) -> Data {
                field(0x02, (value.first ?? 0) >= 128 ? Data([0]) + value : value)
            }
            let der = field(0x30, integer(modulus) + integer(exponent))
            let attributes: [CFString: Any] = [
                kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic,
            ]
            guard let key = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, nil) else {
                throw IdentityFailure.invalid
            }
            return key
        }
    }
}
