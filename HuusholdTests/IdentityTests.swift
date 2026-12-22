import CryptoKit
import Security
import XCTest

@testable import Huushold

final class IdentityTests: XCTestCase {
    private func attempt(plan: Bool = false, approved: Bool = true) throws -> SignInAttempt {
        let config = try XCTUnwrap(
            ChatGPTConfiguration(values: [
                "ChatGPTClientID": "oaiapp_test",
                "ChatGPTCallbackHost": "signin.example.com",
                "ChatGPTPlanUsage": approved ? "YES" : "NO",
            ]))
        return try SignInAttempt(configuration: config, requestPlan: plan)
    }

    private func base64(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private func parameters(for login: SignInAttempt) throws -> [String: String] {
        let endpoint = try XCTUnwrap(URL(string: "https://auth.openai.com/authorize"))
        let url = try login.authorizationURL(endpoint, reconsent: false)
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        return Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
    }

    func testMissingConfigurationAndOffOriginHostsFailClosed() throws {
        XCTAssertNil(ChatGPTConfiguration(values: [:]))
        for host in ["example.invalid", "nohost", "signin.example.com/elsewhere", "a@b.c", "app.example.com:443"] {
            XCTAssertNil(ChatGPTConfiguration(values: ["ChatGPTClientID": "test", "ChatGPTCallbackHost": host]))
        }
    }

    func testProofKeyAndConsent() throws {
        let login = try attempt()
        let next = try attempt(plan: true)
        let params = try parameters(for: login)
        XCTAssertNotEqual(login.state, next.state)
        XCTAssertNotEqual(login.nonce, next.nonce)
        XCTAssertEqual(params["scope"], "openid profile email")
        XCTAssertNil(params["resource"])
        XCTAssertNil(params["code_verifier"])
        let url = try XCTUnwrap(URL(string: login.configuration.redirect + "?code=A%26B&state=" + login.state))
        let grant = try login.grant(for: url)
        let verifier = try XCTUnwrap(grant["code_verifier"])
        XCTAssertEqual(params["code_challenge"], base64(Data(SHA256.hash(data: Data(verifier.utf8)))))
        XCTAssertEqual(grant["code"], "A&B")
        XCTAssertEqual(params["code_challenge_method"], "S256")
        XCTAssertNil(grant["client_secret"])
        let enabled = try parameters(for: next)
        XCTAssertTrue(enabled["scope"]?.contains("chatgpt.tokens.use.direct") == true)
        XCTAssertEqual(enabled["resource"], "https://api.openai.com/v1")
        XCTAssertNil(try parameters(for: attempt(plan: true, approved: false))["resource"])
    }

    func testRejectsWrongCallbackAndAmbiguousParameters() throws {
        let login = try attempt()
        let callback = login.configuration.redirect
        let query = "?state=\(login.state)&code=A"
        for wrong in [
            callback + "?state=other&code=A", callback + query + "&code=B",
            callback + query + "&state=other", callback + query + "&error=access_denied",
            callback + query + "&client_id=other", callback + query + "&iss=other",
            callback + query + "#fragment", callback + "/another" + query,
            "https://other.example.com/oauth/chatgpt/callback" + query,
            callback.replacingOccurrences(of: "https:", with: "http:") + query,
        ] {
            let url = try XCTUnwrap(URL(string: wrong))
            XCTAssertThrowsError(try login.grant(for: url))
        }
    }

    func testGrantedScopesDetermineWhetherPlanCanBeUsed() throws {
        func grant(_ scope: String) throws -> Bool? {
            let data = try JSONSerialization.data(withJSONObject: ["scope": scope])
            return try JSONDecoder().decode(OpenAIIdentity.Tokens.self, from: data).planGranted
        }
        XCTAssertEqual(try grant("profile email openid"), false)
        XCTAssertEqual(try grant("resource.invoke chatgpt.tokens.use.directX"), false)
        XCTAssertEqual(try grant("resource.invoke chatgpt.tokens.use.direct openid"), true)
    }

    func testSignedIDTokenIsBoundToThisLogin() throws {
        let login = try attempt()
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048]
        let signer = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(signer))
        let der = try XCTUnwrap(SecKeyCopyExternalRepresentation(publicKey, nil)) as Data
        // This fixture uses the system's 2048-bit RSA key with public exponent 65537.
        XCTAssertEqual(der.count, 270)
        XCTAssertEqual(der.suffix(5), Data([2, 3, 1, 0, 1]))
        let key = ["kid": "test", "kty": "RSA", "e": "AQAB", "n": base64(der.dropFirst(9).prefix(256))]
        let keys = try JSONSerialization.data(withJSONObject: ["keys": [key]])
        let now = Int(Date().timeIntervalSince1970)
        let claims: [String: Any] = [
            "iss": OpenAIIdentity.issuer, "sub": "subject", "nonce": login.nonce,
            "iat": now, "exp": now + 300, "aud": login.configuration.clientID,
        ]
        let header = base64(try JSONSerialization.data(withJSONObject: ["kid": "test", "alg": "RS256"]))
        func signed(_ claims: [String: Any]) throws -> String {
            let message = header + "." + base64(try JSONSerialization.data(withJSONObject: claims))
            let signature = try XCTUnwrap(
                SecKeyCreateSignature(
                    signer, .rsaSignatureMessagePKCS1v15SHA256, Data(message.utf8) as CFData, nil
                ))
            return message + "." + base64(signature as Data)
        }
        func verify(_ jwt: String) throws -> String {
            try OpenAIIdentity.verify(idToken: jwt, keys: keys, attempt: login, access: nil).sub
        }
        let jwt = try signed(claims)
        XCTAssertEqual(try verify(jwt), "subject")
        let pieces = jwt.split(separator: ".").map(String.init)
        let tampered = (pieces[2].first == "A" ? "B" : "A") + pieces[2].dropFirst()
        XCTAssertThrowsError(try verify(pieces[0] + "." + pieces[1] + "." + tampered))
        for field in ["nonce", "aud", "iss", "azp"] {
            var changed = claims
            changed[field] = "unexpected"
            let invalid = try signed(changed)
            XCTAssertThrowsError(try verify(invalid))
        }
        var expired = claims
        expired["iat"] = now - 60
        expired["exp"] = now - 30
        let invalid = try signed(expired)
        XCTAssertThrowsError(try verify(invalid))
    }
}
