import CryptoKit
import Foundation

/// The computer at home that `Tools/claude-bridge.py --home` runs on. It's paired once, and the pairing syncs to the
/// other phone through the household's own iCloud records, with its address and code. It speaks plain HTTP on the
/// home's Wi-Fi, so only addresses that can't leave a local network are ever used.
extension HomeSetup.Bridge {
    static let port = 8787

    /// From what the camera saw, or what was pasted or typed: the link in the code,
    /// or the address and the short code after each other, "mac-mini.local ABCD-EFGH-JKMN-PQRS".
    init?(pairing text: String) {
        let text = text.trimmed
        if let link = URLComponents(string: text), link.scheme?.lowercased() == "huushold" {
            guard link.host?.lowercased() == "pair" else { return nil }
            func value(_ name: String) -> String { link.queryItems?.first { $0.name == name }?.value?.trimmed ?? "" }
            self.init(name: value("name"), at: value("address"), code: value("token"))
        } else {
            let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count > 1 else { return nil }
            self.init(name: "", at: parts[0], code: parts.dropFirst().joined())
        }
    }

    private init?(name: String, at place: String, code: String) {
        guard let address = Self.address(place), let token = Self.token(code) else { return nil }
        self.init(name: String(name.prefix(60)), address: address, token: token)
    }

    /// Checked again each time it's used: the record comes from iCloud.
    var url: URL? { Self.address(address).flatMap { URL(string: $0) } }

    /// "mac-mini.local" as "http://mac-mini.local:8787/v1", or nil when it isn't an address in this home.
    static func address(_ typed: String) -> String? {
        let typed = typed.trimmed
        guard let parts = URLComponents(string: typed.contains("://") ? typed : "http://" + typed),
            parts.scheme?.lowercased() == "http", parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
            ["", "/", "/v1", "/v1/"].contains(parts.path),
            let host = parts.host?.lowercased(), isLocal(host)
        else { return nil }
        return "http://\(host):\(parts.port ?? port)/v1"
    }

    /// A name that only the local network answers to, an address from the private ranges, or this device.
    static func isLocal(_ host: String) -> Bool {
        if host == "localhost" { return true }
        if host.hasSuffix(".local") {
            let letters = Set("abcdefghijklmnopqrstuvwxyz0123456789-_")
            return host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0.allSatisfy(letters.contains) }
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part -> Int? in
            guard let number = UInt8(part), String(number) == part else { return nil }
            return Int(number)
        }
        guard parts.count == 4, numbers.count == 4 else { return false }
        switch (numbers[0], numbers[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, let second): return (16...31).contains(second)
        default: return false
        }
    }

    /// The code without its dashes. Letters that look like a number are read as one.
    static func token(_ typed: String) -> String? {
        var code = ""
        for letter in typed.uppercased() where letter != "-" && !letter.isWhitespace {
            switch letter {
            case "O": code.append("0")
            case "I", "L": code.append("1")
            case let other where "0123456789ABCDEFGHJKMNPQRSTVWXYZ".contains(other): code.append(other)
            default: return nil
            }
        }
        return (16...64).contains(code.count) ? code : nil
    }

    /// Shows that somebody knows the code without saying it. The phone asks for the computer's before it sends the code
    /// or anything about the home, so another device that answers to the same name on another Wi-Fi gets neither.
    static func proof(_ who: String, _ nonce: String, token: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data("\(who) \(nonce)".utf8), using: SymmetricKey(data: Data(token.utf8)))
            .map { String(format: "%02x", $0) }.joined()
    }
}

/// How the computer answered the last time it was tried.
enum HomeReach: Equatable {
    case awake
    /// Nothing answers there: it's asleep or off, or this iPhone is on another Wi-Fi.
    case silent
    /// This iPhone isn't on any Wi-Fi.
    case away
    /// The computer is there but doesn't accept this home's code.
    case refused
}

/// Who answers a question now, and why it isn't Claude at home.
enum HomeAnswer: Equatable {
    enum Reason: Equatable {
        /// No computer has been paired, or this iPhone was set to answer another way.
        case unpaired, chosen
        case silent, away, refused

        init?(_ reach: HomeReach) {
            switch reach {
            case .awake: return nil
            case .silent: self = .silent
            case .away: self = .away
            case .refused: self = .refused
            }
        }
    }
    case home
    case openAI(Reason)
    case phone(Reason)

    /// - `usesHome`: this iPhone asks the computer at home, which is how it is unless changed in Ask.
    /// - `spare`: OpenAI is allowed as the spare here and set up.
    /// - `own`: Ask uses the person's own OpenAI key or ChatGPT plan when there's no computer to ask.
    static func choose(paired: Bool, usesHome: Bool, reach: HomeReach, spare: Bool, own: Bool) -> HomeAnswer {
        guard paired else { return own ? .openAI(.unpaired) : .phone(.unpaired) }
        guard usesHome else { return own ? .openAI(.chosen) : .phone(.chosen) }
        guard let reason = Reason(reach) else { return .home }
        return spare ? .openAI(reason) : .phone(reason)
    }

    /// What an answer says about who gave it.
    var via: String {
        switch self {
        case .home: String(localized: "Claude at home")
        case .openAI(.silent): String(localized: "OpenAI, because the computer didn’t answer")
        case .openAI(.away): String(localized: "OpenAI, because you weren’t on the home’s Wi-Fi")
        case .openAI(.refused): String(localized: "OpenAI, because the computer needs pairing again")
        case .openAI(.unpaired), .openAI(.chosen): "OpenAI"
        case .phone: String(localized: "On this iPhone")
        }
    }

    var title: String {
        switch self {
        case .home: String(localized: "Claude at home answers")
        case .openAI: String(localized: "OpenAI answers")
        case .phone: String(localized: "Only simple answers now")
        }
    }

    var text: String {
        switch self {
        case .home: String(localized: "Straight from the computer, over the home’s Wi-Fi.")
        case .openAI(let reason): reason.text
        case .phone(let reason): "\(reason.text) \(String(localized: "This iPhone answers by itself."))"
        }
    }

    var icon: String {
        switch self {
        case .home: "desktopcomputer"
        case .openAI: "bubble.left"
        case .phone: "iphone"
        }
    }
}

extension HomeAnswer.Reason {
    var text: String {
        switch self {
        case .unpaired: String(localized: "No computer has been paired.")
        case .chosen: String(localized: "You chose this in Ask.")
        case .silent: String(localized: "The computer doesn’t answer. It may be asleep, or you’re on another Wi-Fi.")
        case .away: String(localized: "You’re not on the home’s Wi-Fi.")
        case .refused: String(localized: "The computer has a new code. Pair it again.")
        }
    }
}
