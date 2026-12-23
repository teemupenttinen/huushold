import Foundation

/// A page on the web kept in Huushold: something to buy, a recipe, a booking page.
/// Price and details are what was known when it was found.
struct WebLink: Codable, Hashable, Identifiable {
    /// The address. The same page saved on two phones is one link.
    var id: String
    var title: String
    var price = ""
    /// A few short facts: size, condition, seller, place.
    var detail = ""
    var note = ""

    var url: URL? { URL(string: id) }
    /// Always shown, so a title can't pretend to be another site.
    var site: String { Self.site(url) }

    init?(_ address: String, title: String = "", price: String = "", detail: String = "", note: String = "") {
        guard let id = Self.clean(address) else { return nil }
        self.id = id
        let named = Self.line(title, 200)
        self.title = named.isEmpty ? Self.site(URL(string: id)) : named
        self.price = Self.line(price, 40)
        self.detail = Self.line(detail, 200)
        self.note = Self.line(note, 400)
    }

    /// Typed by hand, `prisma.fi/kengat` is enough.
    static func typed(_ text: String) -> WebLink? {
        let text = text.trimmed
        return WebLink(text.contains("://") ? text : "https://" + text)
    }

    private static func site(_ url: URL?) -> String {
        let host = url?.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Only ordinary web addresses, without tracking and safe inside a Markdown link.
    private static func clean(_ address: String) -> String? {
        let text = address.trimmed
        guard text.count <= 2000, !text.contains(where: \.isWhitespace), let url = URL(string: text),
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            ["http", "https"].contains(parts.scheme?.lowercased()), parts.user == nil, parts.password == nil,
            let host = parts.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }
        if let query = parts.percentEncodedQueryItems {
            let kept = query.filter { !$0.name.lowercased().hasPrefix("utm_") }
            if kept.count != query.count { parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept }
        }
        return parts.string?.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    private static func line(_ text: String, _ limit: Int) -> String {
        String(text.replacingOccurrences(of: "|", with: "/").components(separatedBy: .newlines).joined(separator: " ").trimmed.prefix(limit))
    }

    // MARK: In a chat reply

    /// One line of a reply: `[Title](https://…) | 52 € | size 27 · new | why it fits`.
    var markdown: String {
        (["[\(ReplyLink.escaped(title))](\(id))"] + [price, detail, note].filter { !$0.isEmpty }).joined(separator: " | ")
    }

    /// Reads a line that is a web link, with or without details after it. Nil for a link inside a sentence.
    init?(line: String) {
        if line.wholeMatch(of: /https?:\/\/\S+/) != nil {
            self.init(line)
            return
        }
        guard let match = line.wholeMatch(of: /\[((?:\\.|[^\]\\])+)\]\((https?:\/\/[^\s)]+)\)[.,;]?(?:\s*([|·–—:-])\s*(.+))?/),
            match.4?.contains("](") != true
        else { return nil }
        let title = String(match.1).replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression)
        let rest = match.4.map(String.init) ?? ""
        var parts = rest.components(separatedBy: match.3 == "|" ? "|" : "·").map(\.trimmed).filter { !$0.isEmpty }
        let price = parts.first.map(Self.isPrice) == true ? parts.removeFirst() : ""
        self.init(
            String(match.2), title: title, price: price, detail: parts.first ?? "",
            note: parts.dropFirst().joined(separator: " · "))
    }

    private static func isPrice(_ text: String) -> Bool {
        guard text.count <= 40 else { return false }
        if ["free", "ilmainen", "annetaan"].contains(text.lowercased()) { return true }
        if text.wholeMatch(of: /\d[\d\s.,]*/) != nil { return true }
        return text.contains(where: \.isNumber) && text.firstMatch(of: /[€$£]|\b(?:eur|euros?|usd|gbp|sek|nok|dkk|kr)\b/.ignoresCase()) != nil
    }
}
