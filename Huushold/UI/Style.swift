import SwiftUI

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
        InitialDisc(name: name, first: name == store.board.household.first, size: size)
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
                Text(title).font(.page).tracking(-0.9).lineLimit(1).minimumScaleFactor(0.7)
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

/// Give disabled actions a muted label without dimming the entire button a second time.
struct CapsuleActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(enabled ? (primary ? Color.paper : Color.ink) : Color.muted)
            .background(enabled && primary ? Color.ink : Color.field, in: Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

struct PrimaryButton: View {
    let title: LocalizedStringKey
    let icon: String?
    let action: () -> Void
    init(_ title: LocalizedStringKey, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 15, weight: .medium)) }
                Text(title).font(.nest(16, .medium))
            }
        }
        .buttonStyle(CapsuleActionStyle(primary: true))
    }
}

struct LittleButton: View {
    let label: LocalizedStringKey
    var dark = false
    var action: () -> Void
    init(_ label: LocalizedStringKey, dark: Bool = false, action: @escaping () -> Void) {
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
    var title: LocalizedStringKey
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
    let title: LocalizedStringKey
    @ViewBuilder var trailing: Trailing
    init(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> Trailing) {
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

/// The same cue for headings that open a list here or in another tab.
struct SectionLinkLabel: View {
    let title: LocalizedStringKey
    var body: some View {
        HStack(spacing: 7) {
            Text(title).font(.heading).tracking(-0.3).foregroundStyle(Color.ink)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).accessibilityHidden(true)
        }.frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// A section title that opens the whole thing, with + on the right for a new one.
struct LinkHeading: View {
    let title: LocalizedStringKey
    let route: Route
    let identifier: String
    let addLabel: LocalizedStringKey
    var addIdentifier = ""
    var showAddLabel = false
    let add: () -> Void
    var body: some View {
        HStack {
            NavigationLink(value: route) { SectionLinkLabel(title: title) }
                .accessibilityLabel(title).accessibilityIdentifier(identifier)
            Spacer()
            Button(action: add) {
                HStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: showAddLabel ? 13 : 16))
                    if showAddLabel { Text(addLabel).font(.nest(14, .medium)) }
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
            }.accessibilityLabel(addLabel).accessibilityIdentifier(addIdentifier)
        }
        .foregroundStyle(Color.muted).buttonStyle(.plain)
    }
}

/// The quiet "+ Add …" row that ends a Paper list.
struct AddRow: View {
    let title: LocalizedStringKey
    let action: () -> Void
    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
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
    let title: LocalizedStringKey
    let icon: String
    let action: () -> Void
    init(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) {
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

struct ChoiceButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.nest(15, selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.ink : Color.muted)
                .multilineTextAlignment(.center).padding(.horizontal, 6).padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(selected ? Color.raised : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The ring at the start of a Paper checklist row, as a button.
struct TickButton: View {
    let checked: Bool
    let label: LocalizedStringKey
    let action: () -> Void
    init(_ checked: Bool, label: LocalizedStringKey, action: @escaping () -> Void) {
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
    var trailing: String?
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.nest(17, .regular)).foregroundStyle(done ? Color.muted : .ink)
                if !detail.isEmpty { Text(detail).font(.nest(13, .regular)).foregroundStyle(Color.muted) }
            }
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing).font(.nest(14)).foregroundStyle(Color.muted).monospacedDigit()
            }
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

/// Small things side by side, on as many lines as they need.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let places = arrange(subviews, width: bounds.width)
        for (subview, point) in zip(subviews, places.points) {
            subview.place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var (x, y, line, widest): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}
