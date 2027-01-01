import SwiftUI

// The colors, type and small marks the app and its widgets share.

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    // Paper · Dark (design.pen). Names are kept from the original palette so call sites read the same:
    // ink is the foreground and the fill of primary buttons, snow the page, mist and field the raised surfaces.
    // violet is the one accent. It marks what is current or needs you (today, overdue, done, the open tab) and
    // Huushold itself; ordinary actions such as Add and Edit are muted.
    static let ink = Color(rgb: 0xF5F2EB)
    static let paper = Color(rgb: 0x151514)
    static let violet = Color(rgb: 0xFFA17D)
    static let sun = Color(rgb: 0x50382E)
    static let butter = Color(rgb: 0x2A221E)
    static let mist = Color(rgb: 0x1F1F1D)
    static let field = Color(rgb: 0x272725)
    static let muted = Color(rgb: 0xABA9A2)
    /// The quietest text: hints next to something already muted.
    static let faint = Color(rgb: 0x8C8A84)
    static let snow = Color(rgb: 0x151514)
    static let hairline = Color(rgb: 0x343431)
    static let ring = Color(rgb: 0x6E6D68)
    static let raised = Color(rgb: 0x454542)
    static let check = Color(rgb: 0xFF906A)
    // The house at night, in the week and the briefings. `lamp` is the light in its windows.
    static let night = Color(rgb: 0x1B1D27)
    static let hill = Color(rgb: 0x252832)
    static let wall = Color(rgb: 0x34323A)
    static let roof = Color(rgb: 0x45363A)
    static let tree = Color(rgb: 0x243A31)
    static let lamp = Color(rgb: 0xFFC98A)
    static let unlit = Color(rgb: 0x24252E)
    static let fluff = Color(rgb: 0xB5AEA2)
}

extension Font {
    static func nest(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        let w = weight == .regular ? 400 : weight == .medium ? 500 : weight == .semibold ? 600 : 700
        return .custom("DMSans\(w)", size: size, relativeTo: .body)
    }
    /// Paper's headings are a light editorial serif; New York is the system serif.
    static func display(_ size: CGFloat) -> Font {
        .system(size: UIFontMetrics(forTextStyle: .title2).scaledValue(for: size), weight: .regular, design: .serif)
    }
}

/// An initial on a tinted disc, warm for the first member and green for the second.
struct InitialDisc: View {
    let name: String
    let first: Bool
    var size: CGFloat = 24

    var body: some View {
        Text(name.prefix(1).uppercased()).font(.nest(size * 0.46, .medium))
            .foregroundStyle(first ? Color(rgb: 0xFFC3A6) : Color(rgb: 0xB4DAC4))
            .frame(width: size, height: size)
            .background(first ? Color(rgb: 0x482E25) : Color(rgb: 0x243A31), in: Circle())
            .accessibilityElement(children: .ignore).accessibilityLabel(name)
    }
}

struct Tick: View {
    let checked: Bool
    init(_ checked: Bool) { self.checked = checked }
    var body: some View {
        ZStack {
            Circle().strokeBorder(checked ? Color.check : Color.ring, lineWidth: 1.5)
            if checked {
                Circle().fill(Color.check)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.paper)
            }
        }.frame(width: 22, height: 22).contentShape(Rectangle()).accessibilityLabel(checked ? "Complete" : "Incomplete")
    }
}
