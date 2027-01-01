import SwiftUI

// Every day something got done lights a window. Any number of days will do, even one: it shows what there was, without a
// goal. After a week with nothing done it stays quiet, and it never compares the two.

/// What's remembered of the weeks on this phone only.
enum WeekShown {
    /// The Monday of the latest week opened from Home, as in `Day.text`.
    static let key = "week.opened"
}

extension WeekDone {
    /// "Lights were on for 3 days"
    static func litText(_ count: Int) -> String {
        count == 1 ? String(localized: "A light was on for one day") : String(localized: "Lights were on for \(count) days")
    }
}

/// On Home after a week with anything done, until it's been opened on this phone.
struct WeekHome: View {
    @Environment(NestStore.self) private var store
    @AppStorage(WeekShown.key) private var opened = ""

    var body: some View {
        if let monday = WeekDone.offered(), opened < Day.text(monday) {
            let week = WeekDone.week(store.board, from: monday)
            if !week.lit.isEmpty {
                Button { store.full = .week(week.id) } label: { card(week) }
                    .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("recap.open")
            }
        }
    }

    private func card(_ week: WeekDone) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your week").font(.display(24)).foregroundStyle(Color.ink)
                Text(WeekDone.litText(week.lit.count)).font(.nest(15, .regular)).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            WeekHouse(lit: week.lit).frame(width: 124)
        }
        .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 16)
        .background(Color.night, in: RoundedRectangle(cornerRadius: 22))
        .contentShape(RoundedRectangle(cornerRadius: 22))
    }
}

/// Earlier weeks.
struct WeeksView: View {
    @Environment(NestStore.self) private var store
    private let columns = [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)]

    var body: some View {
        let weeks = WeekDone.weeks(store.board)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Our weeks").font(.page).tracking(-0.9)
                    Text("A new house for every week.").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                }
                if weeks.isEmpty {
                    Text("When a week with anything done is over, its house appears here.")
                        .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                        ForEach(weeks) { week in
                            Button { store.full = .week(week.id) } label: { WeekTile(week: week) }
                                .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("weeks.week")
                        }
                    }
                }
            }.page()
        }
    }
}

private struct WeekTile: View {
    let week: WeekDone

    private var detail: String {
        let days = week.lit.count == 1 ? String(localized: "1 day") : String(localized: "\(week.lit.count) days")
        return [days, week.moment].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            WeekHouse(lit: week.lit).padding(8)
                .background(Color.night, in: RoundedRectangle(cornerRadius: 18)).padding(.bottom, 6)
            Text("Week \(week.number)").font(.nest(15))
            Text(detail).font(.nest(13, .regular)).foregroundStyle(Color.muted).lineLimit(3)
        }
        .multilineTextAlignment(.leading).contentShape(Rectangle())
    }
}

/// A week as a house with a lit window for each day something got done, and what came of it page by page.
struct WeekView: View {
    @Environment(NestStore.self) private var store
    let monday: String

    var body: some View {
        let start = Day.date(monday) ?? WeekDone.start(of: .now)
        let week = WeekDone.week(store.board, from: start)
        WeekPages(week: week, moments: week.moments(events(from: start)))
    }

    private func events(from start: Date) -> [DayEvent] {
        CalendarFeed.shared.events(
            from: start, to: WeekDone.end(of: start), members: [store.me, store.partner], sample: store.demo)
    }
}

private struct WeekPages: View {
    private enum Page { case house, dust, gone, moment, card }

    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(WeekShown.key) private var opened = ""
    let week: WeekDone
    let moments: [String]
    @State private var index = 0
    @State private var picked: Int?
    /// What's chosen or written here. Nil until then, so what the other one kept shows.
    @State private var typed: String?

    private var moment: String { typed ?? week.moment }
    private var pages: [Page] {
        var pages = [Page.house]
        if !week.cleaned.isEmpty { pages.append(.dust) }
        if !week.gone.isEmpty { pages.append(.gone) }
        return pages + [.moment, .card]
    }

    var body: some View {
        let pages = self.pages
        // The other one may undo something meanwhile, and a page goes away.
        let at = min(index, pages.count - 1)
        VStack(spacing: 0) {
            progress(at, of: pages.count)
            HStack {
                Text("Your week").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                Spacer()
                NightClose { dismiss() }
            }.padding(.horizontal, 24).padding(.top, 10)
            GeometryReader { space in
                ScrollView {
                    page(pages[at])
                        .padding(.horizontal, 24).padding(.vertical, 16)
                        .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively).scrollBounceBehavior(.basedOnSize)
            }
            .id(at).transition(.opacity)
            bottom(at, last: at == pages.count - 1)
        }
        .background(LinearGradient(colors: [.night, .snow], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.72)).ignoresSafeArea())
        .onAppear { opened = max(opened, week.id) }
    }

    private func progress(_ at: Int, of count: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { number in
                Capsule().fill(number <= at ? Color.lamp : Color.ring.opacity(0.45)).frame(height: 3)
            }
        }.padding(.horizontal, 24).padding(.top, 8).accessibilityHidden(true)
    }

    private func bottom(_ at: Int, last: Bool) -> some View {
        HStack(spacing: 10) {
            if at > 0 {
                Button { move(to: at - 1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .medium)).frame(width: 52, height: 52)
                        .background(Color.field, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Back").accessibilityIdentifier("recap.back")
            }
            Group {
                if last {
                    PrimaryButton("Keep this week", icon: "bookmark") { keep() }
                } else {
                    PrimaryButton("Continue") { move(to: at + 1) }
                }
            }.accessibilityIdentifier("recap.next")
        }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 12)
    }

    private func move(to page: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { index = page }
    }

    private func keep() {
        store.keep(week, moment: moment)
        store.tab = .household
        store.path = [.weeks]
        dismiss()
    }

    @ViewBuilder private func page(_ page: Page) -> some View {
        switch page {
        case .house: WeekHousePage(week: week, picked: $picked)
        case .dust: WeekDustPage(week: week)
        case .gone: WeekGonePage(week: week)
        case .moment: WeekMomentPage(moments: moments, moment: Binding(get: { moment }, set: { typed = $0 }))
        case .card: WeekCardPage(week: week, moment: moment.trimmed)
        }
    }
}

/// A large line and what it means under it.
private struct WeekWords: View {
    let title: String
    var text: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.display(30)).tracking(-0.6).accessibilityAddTraits(.isHeader)
            if let text { Text(text).font(.nest(17, .regular)).foregroundStyle(Color.muted) }
        }.fixedSize(horizontal: false, vertical: true)
    }
}

/// Closes what fills the whole screen.
struct NightClose: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 36, height: 36)
                .background(Color.field, in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Close").accessibilityIdentifier("close")
    }
}

private struct WeekHousePage: View {
    let week: WeekDone
    @Binding var picked: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            WeekHouse(lit: week.lit, icons: week.icons, animated: true, picked: picked) { day in
                picked = picked == day ? nil : day
            }
            .padding(.horizontal, -24)
            if let picked { day(picked) } else { WeekWords(title: WeekDone.litText(week.lit.count), text: hint) }
        }
    }

    private var hint: String {
        week.lit.count == 1
            ? String(localized: "Even one window shows in the dark. Tap it.")
            : String(localized: "Each window is a day when you got something done. Tap one.")
    }

    private func day(_ day: Int) -> some View {
        let deeds = week.deeds(on: day)
        return VStack(alignment: .leading, spacing: 10) {
            WeekWords(
                title: week.date(of: day).formatted(.dateTime.weekday(.wide)).sentenceCased,
                text: !deeds.isEmpty
                    ? nil
                    : week.lit.contains(day)
                        ? String(localized: "Something got done that day.") : String(localized: "A day off. Those are part of the week too."))
            ForEach(deeds) { deed in
                HStack(spacing: 12) {
                    Image(systemName: deed.icon).font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22)
                        .accessibilityHidden(true)
                    Text(deed.title).font(.nest(17, .regular)).frame(maxWidth: .infinity, alignment: .leading)
                    WeekDoers(names: deed.who)
                }.frame(minHeight: 36).accessibilityElement(children: .combine)
            }
        }
    }
}

/// Who did it. Nobody is shown when it isn't known.
private struct WeekDoers: View {
    let names: [String]

    var body: some View {
        if names.count > 1 { MemberPair(size: 24) } else if let name = names.first { NestAvatar(name: name) }
    }
}

private struct WeekDustPage: View {
    @Environment(NestStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let week: WeekDone
    @State private var came = false
    @State private var filled = false

    private var packed: Bool { (week.fresh?.with ?? 1) >= 0.8 }

    private var words: String {
        switch week.starts(of: store.me) {
        case 0: String(localized: "The home was looked after this week.")
        case 1: String(localized: "You got started once. That’s the hardest part.")
        case let count: String(localized: "You got started \(count) times. That’s the hardest part.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            WeekBunny(packed: packed, hop: came || reduceMotion ? 1 : 0).frame(width: 260).frame(maxWidth: .infinity)
            WeekWords(
                title: packed ? String(localized: "The dust bunny packed its bags") : String(localized: "The dust bunny made some room"),
                text: words)
            VStack(alignment: .leading, spacing: 8) {
                if let fresh = week.fresh { bar(fresh) }
                let minutes = week.cleaned.reduce(0) { $0 + ($1.minutes ?? 0) }
                Text("\(minutes) minutes of cleaning in all, a little at a time.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
        }
        .onAppear {
            withAnimation(.linear(duration: 1.5)) { came = true }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 1.4).delay(0.5)) { filled = true }
        }
    }

    private func bar(_ fresh: WeekDone.Fresh) -> some View {
        let from = Int((fresh.without * 100).rounded())
        let to = Int((fresh.with * 100).rounded())
        return VStack(spacing: 8) {
            HStack {
                Text("Fresh home").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                Spacer()
                Text(verbatim: "\(from) → \(to) %").font(.nest(15)).monospacedDigit()
            }
            GeometryReader { space in
                Capsule().fill(Color.field)
                Capsule().fill(Color.lamp).frame(width: space.size.width * (filled ? fresh.with : fresh.without))
            }.frame(height: 10).accessibilityHidden(true)
        }.accessibilityElement(children: .combine)
    }
}

private struct WeekGonePage: View {
    @Environment(NestStore.self) private var store
    let week: WeekDone

    var body: some View {
        let gone = week.gone
        VStack(alignment: .leading, spacing: 28) {
            WeekWords(
                title: String(localized: "You can forget these now"),
                text: String(localized: "Taken care of, so nobody has to keep them in mind."))
            VStack(spacing: 0) {
                ForEach(gone) { deed in
                    row(deed)
                    Color.hairline.frame(height: 1)
                }
            }
            if gone.contains(where: { $0.who.contains(store.partner) && store.isThanked($0, in: week) }) {
                Text("\(store.partner) will see your thanks.").font(.nest(17, .regular)).foregroundStyle(Color.muted)
            }
        }
    }

    private func row(_ deed: WeekDeed) -> some View {
        HStack(spacing: 14) {
            Tick(true)
            Text(deed.title).font(.nest(17, .regular)).frame(maxWidth: .infinity, alignment: .leading)
            WeekDoers(names: deed.who)
            if deed.who.contains(store.partner) {
                let on = store.isThanked(deed, in: week)
                Button { store.thank(deed, in: week, !on) } label: {
                    Image(systemName: on ? "heart.fill" : "heart").font(.system(size: 19))
                        .foregroundStyle(on ? Color.violet : Color.muted).frame(width: 32, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Thank \(store.partner)").accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("recap.thank")
            } else {
                Color.clear.frame(width: 32, height: 1)
            }
        }.padding(.vertical, 7).frame(minHeight: 58)
    }
}

private struct WeekMomentPage: View {
    let moments: [String]
    @Binding var moment: String

    private var own: Binding<String> {
        Binding(get: { moments.contains(moment) ? "" : moment }, set: { moment = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            WeekWords(
                title: String(localized: "What stayed with you?"), text: String(localized: "Pick one moment for the week’s card."))
            VStack(spacing: 10) {
                ForEach(moments, id: \.self) { choice($0) }
                TextField(moments.isEmpty ? "Write it in your own words" : "Or write your own", text: own, axis: .vertical)
                    .font(.nest(17, .regular)).lineLimit(2...6).listFieldStyle().accessibilityIdentifier("recap.own")
            }
        }
    }

    private func choice(_ text: String) -> some View {
        let on = moment == text
        return Button { moment = on ? "" : text } label: {
            Text(text).font(.nest(17, .regular)).multilineTextAlignment(.leading)
                .padding(.horizontal, 18).padding(.vertical, 14).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.lamp, lineWidth: on ? 2 : 0))
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("recap.moment")
    }
}

private struct WeekCardPage: View {
    @Environment(NestStore.self) private var store
    let week: WeekDone
    let moment: String
    @State private var picture: Image?

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            WeekCard(week: week, moment: moment).shadow(color: .black.opacity(0.45), radius: 25, y: 14)
            HStack(alignment: .center, spacing: 16) {
                Text("Next week just needs one small thing at a time.").font(.nest(17, .regular)).foregroundStyle(Color.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let picture { share(picture) }
            }
        }
        .task(id: moment) { picture = draw() }
    }

    private func share(_ picture: Image) -> some View {
        ShareLink(item: picture, preview: SharePreview(Text("Week \(week.number)"), image: picture)) {
            Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44)
                .background(Color.field, in: Circle())
        }.buttonStyle(.plain).accessibilityLabel("Share").accessibilityIdentifier("recap.share")
    }

    /// The same card as a picture.
    private func draw() -> Image? {
        let card = WeekCard(week: week, moment: moment).frame(width: 345).padding(24).background(Color.snow)
            .foregroundStyle(Color.ink).environment(store)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// The week to keep or send: its house, a moment and the two of them.
private struct WeekCard: View {
    @Environment(NestStore.self) private var store
    let week: WeekDone
    let moment: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WeekHouse(lit: week.lit, icons: week.icons)
            VStack(alignment: .leading, spacing: 6) {
                Text("Week \(week.number)").font(.nest(13, .regular)).foregroundStyle(Color.muted)
                Text(moment.isEmpty ? WeekDone.litText(week.lit.count) : moment).font(.display(26)).tracking(-0.4)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    MemberPair(size: 24)
                    Text("\(store.board.household.first) & \(store.board.household.second)")
                        .font(.nest(14, .regular)).foregroundStyle(Color.muted)
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.night, in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Color.hairline))
        .accessibilityElement(children: .combine)
    }
}

// MARK: The house

/// Monday to Saturday on two floors and Sunday in the attic. With `pick` the windows answer to a tap.
struct WeekHouse: View {
    static let size = CGSize(width: 380, height: 340)
    /// Each window's corner, Monday first.
    private static let spots: [CGPoint] = [
        CGPoint(x: 104, y: 164), CGPoint(x: 170, y: 164), CGPoint(x: 236, y: 164),
        CGPoint(x: 104, y: 234), CGPoint(x: 170, y: 234), CGPoint(x: 236, y: 234), CGPoint(x: 170, y: 94),
    ]

    let lit: [Int]
    var icons: [Int: String] = [:]
    /// The windows light up one after another.
    var animated = false
    var picked: Int? = nil
    var pick: ((Int) -> Void)? = nil

    var body: some View {
        GeometryReader { space in
            let scale = space.size.width / Self.size.width
            ZStack(alignment: .topLeading) {
                WeekHouseWalls()
                ForEach(0..<7, id: \.self) { day in
                    window(day, scale)
                        // The glow reaches nine points over each side.
                        .offset(x: (Self.spots[day].x - 9) * scale, y: (Self.spots[day].y - 9) * scale)
                }
            }
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
        .accessibilityElement(children: .contain).accessibilityHidden(pick == nil)
    }

    @ViewBuilder private func window(_ day: Int, _ scale: CGFloat) -> some View {
        let pane = WeekWindow(
            icon: icons[day], turn: lit.firstIndex(of: day), animated: animated, picked: picked == day, scale: scale)
        if let pick {
            Button { pick(day) } label: { pane }
                .buttonStyle(.plain).accessibilityLabel(Self.name(of: day)).accessibilityAddTraits(picked == day ? .isSelected : [])
                .accessibilityIdentifier("recap.window")
        } else {
            pane
        }
    }

    /// "Monday"
    private static func name(of day: Int) -> String {
        let symbols = Calendar.current.standaloneWeekdaySymbols
        return symbols[(day + 1) % 7].sentenceCased
    }
}

/// One day's window: lit with what was done behind it, or dark with its curtains.
private struct WeekWindow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var icon: String?
    /// Which one in the order they light up. Nil when it stays dark.
    var turn: Int?
    var animated: Bool
    var picked: Bool
    var scale: CGFloat
    @State private var on = false

    var body: some View {
        let light = on || !animated || reduceMotion ? 1.0 : 0.0
        ZStack {
            if turn != nil {
                RoundedRectangle(cornerRadius: 14 * scale).fill(Color.lamp).opacity(0.16 * light)
            }
            pane.fill(Color.unlit).frame(width: 40 * scale, height: 44 * scale)
            if turn != nil {
                pane.fill(Color.lamp).frame(width: 40 * scale, height: 44 * scale).opacity(light)
                if let icon {
                    Image(systemName: icon).font(.system(size: 16 * scale, weight: .semibold)).foregroundStyle(Color.roof).opacity(light)
                }
            } else {
                WeekCurtain().stroke(Color.ring.opacity(0.6), lineWidth: 1.5 * scale).frame(width: 32 * scale, height: 36 * scale)
            }
            if picked {
                pane.stroke(Color.ink, lineWidth: 3 * scale).frame(width: 40 * scale, height: 44 * scale)
            }
        }
        .frame(width: 58 * scale, height: 62 * scale).contentShape(Rectangle())
        .onAppear {
            guard animated, !reduceMotion, let turn else { return }
            withAnimation(.easeOut(duration: 0.7).delay(0.35 + Double(turn) * 0.28)) { on = true }
        }
    }

    private var pane: RoundedRectangle { RoundedRectangle(cornerRadius: 5 * scale) }
}

private struct WeekCurtain: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            for part in [0.28, 0.72] {
                let x = rect.minX + rect.width * part
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
        }
    }
}

/// Everything around the windows: the night sky, the hills, and the house itself.
private struct WeekHouseWalls: View {
    private static let stars: [CGPoint] = [
        CGPoint(x: 30, y: 40), CGPoint(x: 76, y: 88), CGPoint(x: 58, y: 22), CGPoint(x: 320, y: 120), CGPoint(x: 352, y: 64),
        CGPoint(x: 128, y: 30), CGPoint(x: 262, y: 44), CGPoint(x: 24, y: 150), CGPoint(x: 358, y: 176),
    ]

    var body: some View {
        Canvas { context, size in
            let scale = size.width / WeekHouse.size.width
            context.scaleBy(x: scale, y: scale)
            Self.sky(context)
            context.fill(Self.farHill, with: .color(.hill.opacity(0.55)))
            context.fill(Self.trees, with: .color(.tree))
            context.stroke(
                Self.smoke, with: .color(.muted.opacity(0.35)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.fill(Path(CGRect(x: 246, y: 68, width: 22, height: 44)), with: .color(.roof))
            context.fill(Path(CGRect(x: 84, y: 146, width: 212, height: 150)), with: .color(.wall))
            context.fill(Self.triangle(190, 46, 66, 150, 314, 150), with: .color(.roof))
            context.fill(Self.nearHill, with: .color(.hill))
        }
        // The ground fades into what's under it.
        .mask {
            LinearGradient(
                stops: [.init(color: .black, location: 0.84), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }

    private static func sky(_ context: GraphicsContext) {
        for (index, star) in stars.enumerated() {
            context.fill(circle(star.x, star.y, index.isMultiple(of: 3) ? 2 : 1.3), with: .color(.ink.opacity(0.55)))
        }
        context.fill(circle(317.8, 55, 21).subtracting(circle(326.5, 50.5, 18.6)), with: .color(.ink.opacity(0.85)))
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private static func triangle(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x3: CGFloat, _ y3: CGFloat) -> Path {
        Path { path in
            path.addLines([CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2), CGPoint(x: x3, y: y3)])
            path.closeSubpath()
        }
    }

    private static var trees: Path {
        var path = triangle(60, 234, 40, 292, 80, 292)
        path.addPath(triangle(60, 222, 44, 268, 76, 268))
        path.addPath(triangle(335, 246, 318, 296, 352, 296))
        path.addPath(triangle(335, 234, 321, 274, 349, 274))
        return path
    }

    private static func hill(_ start: CGFloat, _ one: CGPoint, _ middle: CGPoint, _ two: CGPoint, _ end: CGFloat) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: start))
            path.addQuadCurve(to: middle, control: one)
            path.addQuadCurve(to: CGPoint(x: 380, y: end), control: two)
            path.addLine(to: CGPoint(x: 380, y: 340))
            path.addLine(to: CGPoint(x: 0, y: 340))
            path.closeSubpath()
        }
    }
    private static var farHill: Path {
        hill(280, CGPoint(x: 90, y: 234), CGPoint(x: 190, y: 260), CGPoint(x: 290, y: 286), 244)
    }
    private static var nearHill: Path {
        hill(294, CGPoint(x: 110, y: 276), CGPoint(x: 200, y: 288), CGPoint(x: 290, y: 300), 284)
    }

    private static var smoke: Path {
        Path { path in
            path.move(to: CGPoint(x: 257, y: 62))
            path.addQuadCurve(to: CGPoint(x: 257, y: 42), control: CGPoint(x: 248, y: 51))
            path.addQuadCurve(to: CGPoint(x: 257, y: 22), control: CGPoint(x: 266, y: 33))
        }
    }
}

/// The dust bunny, leaving with its suitcase when the home got fresh. `hop` takes it in from the left.
private struct WeekBunny: View, Animatable {
    let packed: Bool
    var hop: Double

    nonisolated var animatableData: Double {
        get { hop }
        set { hop = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 240
            context.scaleBy(x: scale, y: scale)
            context.fill(Path(ellipseIn: CGRect(x: 40, y: 149, width: 144, height: 14)), with: .color(.paper.opacity(0.5)))
            context.fill(Self.ear(88, 38, -14), with: .color(.fluff))
            context.fill(Self.ear(124, 36, 12), with: .color(.fluff))
            context.fill(Self.fluff, with: .color(.fluff))
            for x in [92.0, 122.0] {
                context.fill(Path(ellipseIn: CGRect(x: x - 5, y: 89, width: 10, height: 10)), with: .color(.paper))
            }
            let pen = StrokeStyle(lineWidth: 3, lineCap: .round)
            context.stroke(Self.smile, with: .color(.paper), style: pen)
            if packed {
                let suitcase = Path(roundedRect: CGRect(x: 164, y: 112, width: 52, height: 38), cornerRadius: 7)
                context.fill(suitcase, with: .color(.roof))
                context.stroke(suitcase, with: .color(.violet), lineWidth: 3)
                context.stroke(Self.handle, with: .color(.violet), style: pen)
            }
        }
        .aspectRatio(240.0 / 170, contentMode: .fit)
        .offset(x: -90 * (1 - hop), y: -lift)
        .accessibilityHidden(true)
    }

    /// Two hops, the second one lower.
    private var lift: Double {
        let height = hop < 0.5 ? 26.0 : 18.0
        return abs(sin(hop * 2 * Double.pi)) * height
    }

    private static func ear(_ x: CGFloat, _ y: CGFloat, _ degrees: Double) -> Path {
        let turn = CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180)
        return Path(ellipseIn: CGRect(x: -12, y: -34, width: 24, height: 68)).applying(turn)
    }

    /// A circle with fluff all around its edge.
    private static var fluff: Path {
        var path = Path(ellipseIn: CGRect(x: 56, y: 52, width: 100, height: 100))
        for tuft in 0..<22 {
            let angle = Double(tuft) / 22 * 2 * .pi
            path.addEllipse(in: CGRect(x: 106 + 47 * cos(angle) - 9, y: 102 + 47 * sin(angle) - 9, width: 18, height: 18))
        }
        return path
    }

    private static var smile: Path {
        Path { path in
            path.move(to: CGPoint(x: 100, y: 110))
            path.addQuadCurve(to: CGPoint(x: 114, y: 110), control: CGPoint(x: 107, y: 116))
        }
    }

    private static var handle: Path {
        Path { path in
            path.move(to: CGPoint(x: 180, y: 112))
            path.addLine(to: CGPoint(x: 180, y: 104))
            path.addQuadCurve(to: CGPoint(x: 185, y: 99), control: CGPoint(x: 180, y: 99))
            path.addLine(to: CGPoint(x: 195, y: 99))
            path.addQuadCurve(to: CGPoint(x: 200, y: 104), control: CGPoint(x: 200, y: 99))
            path.addLine(to: CGPoint(x: 200, y: 112))
            path.move(to: CGPoint(x: 164, y: 130))
            path.addLine(to: CGPoint(x: 216, y: 130))
        }
    }
}
