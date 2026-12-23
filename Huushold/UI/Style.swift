import SwiftUI

extension Color {
    fileprivate init(rgb: Int) {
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

extension Font {
    /// The title of a screen.
    static var page: Font { .display(38) }
    /// The title of a sheet.
    static var sheet: Font { .display(32) }
    /// The title of a section. Serif names the content; what describes it or acts on it is small, muted sans.
    static var heading: Font { .display(22) }
}

extension CGFloat {
    /// The space above a section, clearly more than the space between its heading and its rows.
    static let sectionGap: CGFloat = 36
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

/// Huushold's own action for a page: a sparkle right after its title.
struct PageSparkle {
    let label: String
    let identifier: String
    let action: () -> Void
}

/// A tab's title: a large serif word, an optional line under it, and trailing controls.
struct PageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    var sparkle: PageSparkle?
    @ViewBuilder var trailing: Trailing
    init(_ title: String, subtitle: String? = nil, sparkle: PageSparkle? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.sparkle = sparkle
        self.trailing = trailing()
    }
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2) {
                    Text(title).font(.page).tracking(-0.9).lineLimit(1).minimumScaleFactor(0.7)
                    if let sparkle {
                        Button(action: sparkle.action) {
                            Image(systemName: "sparkles").font(.system(size: 21)).foregroundStyle(Color.violet)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(sparkle.label).accessibilityIdentifier(sparkle.identifier)
                    }
                }
                if let subtitle { Text(subtitle).font(.nest(14, .regular)).foregroundStyle(Color.muted) }
            }
            Spacer()
            HStack(spacing: 14) { trailing }.padding(.top, 6)
        }
        .padding(.top, 14).padding(.bottom, 10)
    }
}

extension PageHeader where Trailing == ProfileButton {
    init(_ title: String, subtitle: String? = nil, sparkle: PageSparkle? = nil) {
        self.init(title, subtitle: subtitle, sparkle: sparkle) { ProfileButton() }
    }
}

extension View {
    /// A tab's scrolling content: hidden behind the clock, and faded out above the tab bar.
    func tabEdges() -> some View {
        overlay(alignment: .top) { Color.snow.ignoresSafeArea(edges: .top).frame(height: 0) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Color.snow.opacity(0), .snow], startPoint: .top, endPoint: .bottom)
                    .frame(height: 24).allowsHitTesting(false)
            }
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
            Text(title).font(.sheet).tracking(-0.7).lineLimit(2).minimumScaleFactor(0.75)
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

/// A section title, the step between the page's title and its rows, with a quiet action on the right.
struct NestHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.heading).tracking(-0.3).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing.font(.nest(14, .medium)).foregroundStyle(Color.muted).buttonStyle(.plain)
        }
        .frame(minHeight: 40)
    }
}

/// A section title that opens the whole thing, with + on the right for a new one.
struct LinkHeading: View {
    let title: String
    let route: Route
    let identifier: String
    let addLabel: String
    var addIdentifier = ""
    let add: () -> Void
    var body: some View {
        HStack {
            NavigationLink(value: route) {
                HStack(spacing: 7) {
                    Text(title).font(.heading).tracking(-0.3).foregroundStyle(Color.ink)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium))
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(title).accessibilityIdentifier(identifier)
            Spacer()
            Button(action: add) {
                Image(systemName: "plus").font(.system(size: 16)).frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }.accessibilityLabel(addLabel).accessibilityIdentifier(addIdentifier)
        }
        .foregroundStyle(Color.muted).buttonStyle(.plain)
    }
}

/// The quiet "+ Add …" row that ends a Paper list.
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
            .foregroundStyle(Color.muted).frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// A text link with a leading icon, as in "Open in Apple Calendar".
struct ActionLink: View {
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
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Color.muted).frame(width: 22)
                Text(title).font(.nest(16, .regular)).foregroundStyle(Color.ink)
            }
            .frame(minHeight: 46).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// A choice between a few views of the same thing, as plain words: the chosen one is bright.
struct Segments<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    let selected: Value
    var enabled: (Value) -> Bool = { _ in true }
    let choose: (Value) -> Void

    var body: some View {
        HStack(spacing: 22) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selected
                Button {
                    choose(option.value)
                } label: {
                    Text(option.title).font(.nest(16, .medium)).lineLimit(1)
                        .foregroundStyle(on ? Color.ink : .faint)
                        .animation(.snappy(duration: 0.25), value: on)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!enabled(option.value))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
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
                Text(title).font(.nest(17, .regular)).foregroundStyle(done ? Color.muted : .ink)
                if !detail.isEmpty { Text(detail).font(.nest(13, .regular)).foregroundStyle(Color.muted) }
            }
            Spacer(minLength: 0)
            if let owner { NestAvatar(name: owner) }
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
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
