import SwiftUI

extension Color {
    fileprivate init(rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    // Paper · Dark (design.pen). Names are kept from the original palette so call sites read the same:
    // ink is the foreground and the fill of primary buttons, snow the page, mist and field the raised surfaces.
    static let ink = Color(rgb: 0xF5F2EB)
    static let paper = Color(rgb: 0x151514)
    static let violet = Color(rgb: 0xFFA17D)
    static let sun = Color(rgb: 0x50382E)
    static let butter = Color(rgb: 0x2A221E)
    static let mist = Color(rgb: 0x1F1F1D)
    static let field = Color(rgb: 0x272725)
    static let muted = Color(rgb: 0xABA9A2)
    static let snow = Color(rgb: 0x151514)
    static let hairline = Color(rgb: 0x343431)
    static let ring = Color(rgb: 0x6E6D68)
    static let raised = Color(rgb: 0x454542)
    static let check = Color(rgb: 0xFF906A)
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

/// Paper avatars: an initial on a tinted disc, warm for the first member and green for the second.
struct NestAvatar: View {
    @Environment(NestStore.self) private var store
    let name: String
    var size: CGFloat = 24

    var body: some View {
        let first = name == store.board.household.first
        Text(name.prefix(1).uppercased()).font(.nest(size * 0.46, .medium))
            .foregroundStyle(first ? Color(rgb: 0xFFC3A6) : Color(rgb: 0xB4DAC4))
            .frame(width: size, height: size)
            .background(first ? Color(rgb: 0x482E25) : Color(rgb: 0x243A31), in: Circle())
            .accessibilityElement(children: .ignore).accessibilityLabel(name)
    }
}

struct MemberPair: View {
    @Environment(NestStore.self) private var store
    var size: CGFloat = 32
    var body: some View {
        HStack(spacing: -size * 0.18) {
            NestAvatar(name: store.board.household.first, size: size)
            NestAvatar(name: store.board.household.second, size: size)
                .overlay(Circle().stroke(Color.snow, lineWidth: 2))
        }
    }
}

struct ProfileButton: View {
    @Environment(NestStore.self) private var store
    var body: some View {
        Button {
            store.showSettings = true
        } label: {
            MemberPair().frame(minHeight: 44)
        }
        .buttonStyle(.plain).accessibilityLabel("Household settings")
    }
}

/// A tab's title: a large serif word, an optional line under it, and trailing controls.
struct PageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.display(42)).tracking(-1).lineLimit(1).minimumScaleFactor(0.7)
                if let subtitle { Text(subtitle).font(.nest(14, .regular)).foregroundStyle(Color.muted) }
            }
            Spacer()
            HStack(spacing: 14) { trailing }.padding(.top, 6)
        }
        .padding(.top, 14).padding(.bottom, 10)
    }
}

extension PageHeader where Trailing == ProfileButton {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle) { ProfileButton() }
    }
}

struct PrimaryButton: View {
    let title: String
    let icon: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 15, weight: .medium)) }
                Text(title).font(.nest(16, .medium)).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Color.paper).background(Color.ink, in: Capsule())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.4)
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

struct LittleButton: View {
    let label: String
    var dark = false
    var action: () -> Void
    init(_ label: String, dark: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.dark = dark
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(label).font(.nest(14, .medium)).padding(.horizontal, 16).frame(minHeight: 38)
                .foregroundStyle(dark ? Color.paper : Color.ink)
                .background(dark ? Color.ink : .field, in: Capsule())
        }.buttonStyle(.plain)
    }
}

struct SheetTop: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var body: some View {
        HStack {
            Text(title).font(.display(36)).tracking(-0.8)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.ink).frame(width: 36, height: 36).background(Color.field, in: Circle())
            }.accessibilityLabel("Close")
        }
    }
}

/// A section title: plain sans, with an orange action on the right.
struct NestHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }
    var body: some View {
        HStack {
            Text(title).font(.nest(18, .medium))
            Spacer()
            trailing.font(.nest(15, .medium)).foregroundStyle(Color.violet).buttonStyle(.plain)
        }
        .frame(minHeight: 36)
    }
}

/// The orange "+ Add …" row that ends a Paper list.
struct AddRow: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "plus").font(.system(size: 17, weight: .regular)).frame(width: 22)
                Text(title).font(.nest(16, .regular))
                Spacer()
            }
            .foregroundStyle(Color.violet).frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// An orange text link with a leading icon, as in "Plan my day" or "Draft an email with Huushold".
struct AccentLink: View {
    let title: String
    let icon: String
    let action: () -> Void
    init(_ title: String, icon: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.nest(15, .medium)).foregroundStyle(Color.violet)
                .frame(minHeight: 40).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// A one-point line between rows, inset to start under the row's text.
struct Hairline: View {
    var inset: CGFloat = 0
    var body: some View {
        Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, inset)
    }
}

/// The ring at the start of a Paper checklist row, as a button.
struct TickButton: View {
    let checked: Bool
    let label: String
    let action: () -> Void
    init(_ checked: Bool, label: String, action: @escaping () -> Void) {
        self.checked = checked
        self.label = label
        self.action = action
    }
    var body: some View {
        Button(action: action) { Tick(checked).frame(width: 22, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// The text of a Paper row: a title, a muted line under it, and the owner on the right.
struct RowText: View {
    let title: String
    var detail: String = ""
    var owner: String?
    var done = false
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.nest(16, .regular)).foregroundStyle(done ? Color.muted : .ink)
                if !detail.isEmpty { Text(detail).font(.nest(13, .regular)).foregroundStyle(Color.muted) }
            }
            Spacer(minLength: 0)
            if let owner { NestAvatar(name: owner) }
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).contentShape(Rectangle())
    }
}

extension View {
    func panel(_ color: Color = .mist) -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.hairline))
    }
    func page() -> some View {
        padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
    }
}
