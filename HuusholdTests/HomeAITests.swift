import XCTest

@testable import Huushold

final class HomeAITests: XCTestCase {
    func testTheCodeOfTheComputerIsRead() throws {
        let link = "huushold://pair?name=Anna%27s%20Mac&address=Mac-mini.local%3A8787&token=ABCDEFGHJKMNPQRS"
        let scanned = try XCTUnwrap(HomeSetup.Bridge(pairing: link))
        XCTAssertEqual(scanned.name, "Anna's Mac")
        XCTAssertEqual(scanned.address, "http://mac-mini.local:8787/v1")
        XCTAssertEqual(scanned.token, "ABCDEFGHJKMNPQRS")
        XCTAssertEqual(scanned.url?.absoluteString, "http://mac-mini.local:8787/v1")

        let typed = try XCTUnwrap(HomeSetup.Bridge(pairing: " mac-mini.local:9000  abcd-efgh-jkmn-pqrs\n"))
        XCTAssertEqual(typed.name, "")
        XCTAssertEqual(typed.address, "http://mac-mini.local:9000/v1")
        XCTAssertEqual(typed.token, "ABCDEFGHJKMNPQRS")
        XCTAssertEqual(HomeSetup.Bridge(pairing: "192.168.1.20 OIL0 2345 6789 ABCD")?.token, "011023456789ABCD", "look-alike letters")
    }

    func testOtherCodesAreRefused() {
        for text in [
            "", "mac-mini.local", "https://example.com", "huushold://task/123", "huushold://pair?name=x",
            "huushold://pair?name=x&address=mac-mini.local&token=short",
            "huushold://pair?name=x&address=example.com&token=ABCDEFGHJKMNPQRS",
            "huushold://pair?name=x&address=https%3A%2F%2Fmac-mini.local&token=ABCDEFGHJKMNPQRS",
            "mac-mini.local ABCD-EFGH-JKMN-PQR!",
        ] {
            XCTAssertNil(HomeSetup.Bridge(pairing: text), text)
        }
    }

    func testOnlyAddressesInsideTheHomeAreUsed() {
        for host in ["localhost", "huushold.local", "127.0.0.1", "10.0.0.5", "172.16.0.1", "172.31.255.1", "192.168.1.20", "169.254.3.4"] {
            XCTAssertTrue(HomeSetup.Bridge.isLocal(host), host)
        }
        for host in [
            "example.com", "local", ".local", "a..local", "huushold.local.example.com", "8.8.8.8", "172.15.0.1", "172.32.0.1", "192.169.1.1",
            "10.0.0", "10.0.0.256", "010.0.0.1", "10.0.0.1.example.com",
        ] {
            XCTAssertFalse(HomeSetup.Bridge.isLocal(host), host)
        }
        XCTAssertNil(HomeSetup.Bridge.address("http://anna@example.com"))
        XCTAssertNil(HomeSetup.Bridge.address("http://mac.local@example.com/v1"))
        XCTAssertNil(HomeSetup.Bridge.address("http://mac.local/other"))
        // What arrives through iCloud is checked as well.
        XCTAssertNil(HomeSetup.Bridge(name: "x", address: "http://example.com/v1", token: "ABCDEFGHJKMNPQRS").url)
    }

    /// The same values as `proof` in Tools/claude-bridge.py gives.
    func testBothSidesProveTheCodeAlike() {
        XCTAssertEqual(
            HomeSetup.Bridge.proof("phone", "1234567890abcdef", token: "ABCDEFGHJKMNPQRS"),
            "f625ecdcf9648d4be31215e7b2112b5b8e48492a7d34c8b671548120543d3463")
        XCTAssertEqual(
            HomeSetup.Bridge.proof("computer", "1234567890abcdef", token: "ABCDEFGHJKMNPQRS"),
            "cbbde940522a87029487f5e9b9e8f4f00f97eeba3b58bac17b75cf8ed4c6d763")
    }

    func testWhoAnswers() {
        func who(_ reach: HomeReach, paired: Bool = true, usesHome: Bool = true, spare: Bool = false, own: Bool = false) -> HomeAnswer {
            .choose(paired: paired, usesHome: usesHome, reach: reach, spare: spare, own: own)
        }
        XCTAssertEqual(who(.awake, spare: true, own: true), .home)
        XCTAssertEqual(who(.silent, spare: true), .openAI(.silent))
        XCTAssertEqual(who(.away, spare: true), .openAI(.away))
        XCTAssertEqual(who(.refused, spare: true), .openAI(.refused))
        XCTAssertEqual(who(.silent, own: true), .phone(.silent), "OpenAI gets nothing in its place unless it's allowed to")
        // Without a computer everything is as before, and the spare means nothing.
        XCTAssertEqual(who(.awake, paired: false, own: true), .openAI(.unpaired))
        XCTAssertEqual(who(.awake, paired: false, spare: true), .phone(.unpaired))
        XCTAssertEqual(who(.awake, usesHome: false, own: true), .openAI(.chosen))
        XCTAssertEqual(who(.awake, usesHome: false, spare: true), .phone(.chosen))
    }

    func testAnswersSayWhoGaveThem() {
        XCTAssertEqual(HomeAnswer.home.via, "Claude at home")
        XCTAssertEqual(HomeAnswer.openAI(.silent).via, "OpenAI, because the computer didn’t answer")
        XCTAssertEqual(HomeAnswer.phone(.silent).via, "On this iPhone")
    }

    /// A turn that has begun keeps its AI, whatever happens to the computer.
    @MainActor func testADecidedRouteIsNotDecidedAgain() async throws {
        let url = try XCTUnwrap(URL(string: "http://mac-mini.local:8787/v1"))
        let other = OpenAIRoute(via: "Other", model: "gpt", keyed: true, token: { _ in "key" })
        let home = OpenAIRoute(via: "Claude at home", model: "claude", keyed: true, token: { _ in "code" }, base: url, atHome: true, spare: [other])
        let settled = try await home.settled()
        XCTAssertEqual(settled.via, "Claude at home")
        XCTAssertTrue(settled.atHome)
        XCTAssertEqual(home.service, "Claude")
        XCTAssertEqual(other.service, "OpenAI")
        XCTAssertTrue(home.withoutSpare.spare.isEmpty)
        XCTAssertEqual(home.explain(ChatFailure.unauthorised).localizedDescription, HomeFailure(.refused).localizedDescription)
    }
}
