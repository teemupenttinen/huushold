import SwiftUI

/// How dusty the app itself looks, from the freshness of every room together.
struct Dust: Equatable {
    /// From 0, spotless, to 1.
    let amount: Double

    init(amount: Double) { self.amount = amount }

    /// Routines kept on time average about half fresh, so dust only starts below 70% and stays light at 50%.
    init(freshness: Double?) {
        amount = freshness.map { min(1, max(0, (0.7 - $0) / 0.6)) } ?? 0
    }

    /// Dust bunnies on the tab bar. The first one comes when the home is well behind.
    var bunnies: Int { amount < 0.5 ? 0 : amount < 0.7 ? 1 : amount < 0.9 ? 2 : 3 }
    var cobweb: Double { min(1, max(0, (amount - 0.55) / 0.3)) }

    /// Whether this iPhone shows dust. Chosen in household settings.
    static let shownKey = "dust.shown"
}

extension Color {
    fileprivate static let dust = Color(rgb: 0xB5AEA2)
}

/// A window above the app, so dust also settles on sheets and full-screen pages. It takes no touches.
@MainActor
final class DustOverlay {
    static let shared = DustOverlay()
    private var window: UIWindow?

    func attach(to scene: UIWindowScene) {
        let host = UIHostingController(rootView: DustLayer().environment(NestStore.shared))
        host.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        // Under the feedback notes, which are half a level higher.
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 0.5)
        window.isUserInteractionEnabled = false
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.isHidden = false
        self.window = window
    }
}

/// Dust that settles over the whole app as the home gets less fresh. It lies on top of every page, mostly near the
/// edges, and is swept aside when a routine is done.
private struct DustLayer: View {
    @Environment(NestStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Freshness depends on the date, so the dust is drawn again on a new day, also when the app was asleep at midnight.
    @State private var newDays = 0
    @AppStorage(Dust.shownKey) private var shown = true

    var body: some View {
        let _ = newDays
        let dust = Dust(freshness: shown ? store.board.routines.freshness : nil)
        GeometryReader { space in
            // The calendar scrolls beneath this separate window. Only real event dots belong on its grid.
            // The home's display is read from afar, so it stays clean.
            if store.path.last != .calendar && !store.isDisplay && store.full != .display {
                DustOnGlass(dust: dust, top: space.safeAreaInsets.top).ignoresSafeArea()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            newDays += 1
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.4), value: dust)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The dust that gathers along the top of the tab bar, with the bunnies that live in it.
struct DustOnBar: View {
    @Environment(NestStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @AppStorage(Dust.shownKey) private var shown = true

    var body: some View {
        let _ = phase
        let dust = Dust(freshness: shown ? store.board.routines.freshness : nil)
        DustPile(dust: dust)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.4), value: dust)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The same numbers every time, so dust stays where it settled.
private struct SteadyRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// One fleck, hair or tangle of lint, in fractions of the screen.
private struct Speck {
    let x, y, size, shade, turn: Double
    /// The amount of dust at which it lands.
    let lands: Double
    /// None for a fleck, one for a hair, a few for lint.
    let hairs: Int

    static let all: [Speck] = {
        var random = SteadyRandom(state: 7)
        func unit() -> Double { .random(in: 0..<1, using: &random) }
        /// Pushes most of the dust out towards the edges, where nobody wipes.
        func edge() -> Double {
            let from = pow(unit(), 1.9) / 2
            return unit() < 0.5 ? from : 1 - from
        }
        return (0..<640).map { index in
            let across = unit() < 0.6
            return Speck(
                x: across ? edge() : unit(), y: across ? unit() : edge(), size: unit(), shade: unit(),
                turn: unit() * 2 * .pi, lands: unit() * 0.9, hairs: index % 40 == 0 ? 4 : index % 16 == 0 ? 1 : 0)
        }
    }()
}

struct DustOnGlass: View, Animatable {
    var dust: Dust { Dust(amount: amount) }
    var amount: Double
    let top: CGFloat

    init(dust: Dust, top: CGFloat) {
        amount = dust.amount
        self.top = top
    }

    nonisolated var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard amount > 0 else { return }
            // A film in the corners.
            for (x, y, strength) in [(0.0, 1.0, 0.2), (1.0, 0.0, 0.16), (0.0, 0.1, 0.1), (1.0, 0.85, 0.16)] {
                let center = CGPoint(x: size.width * x, y: size.height * y)
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .radialGradient(
                        Gradient(colors: [.dust.opacity(strength * amount), .clear]), center: center, startRadius: 0,
                        endRadius: size.width * 0.75))
            }
            for speck in Speck.all where speck.lands < amount {
                let settled = min(1, (amount - speck.lands) * 6)
                // Swept to the side as it goes.
                let x = size.width * speck.x + 26 * (1 - settled)
                let y = size.height * speck.y - 8 * (1 - settled)
                let shade = GraphicsContext.Shading.color(.dust.opacity(settled * (0.14 + 0.3 * speck.shade)))
                if speck.hairs > 0 {
                    var hair = context
                    hair.translateBy(x: x, y: y)
                    let length = speck.hairs > 1 ? 7 + 4 * speck.size : 9 + 12 * speck.size
                    let curl = Path {
                        $0.move(to: CGPoint(x: -length / 2, y: 0))
                        $0.addQuadCurve(
                            to: CGPoint(x: length / 2, y: 0), control: CGPoint(x: 0, y: length * (speck.shade - 0.3)))
                    }
                    for _ in 0..<speck.hairs {
                        hair.rotate(by: .radians(speck.turn + 1))
                        hair.stroke(curl, with: shade, style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
                    }
                } else {
                    let width = 0.9 + 2 * speck.size * speck.size
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: width, height: width)), with: shade)
                }
            }
            if dust.cobweb > 0 { cobweb(in: context, corner: CGPoint(x: size.width, y: top)) }
        }
    }

    /// In the corner under the clock, thin enough to see through.
    private func cobweb(in context: GraphicsContext, corner: CGPoint) {
        let threads: [(CGFloat, CGFloat)] = [(-74, 0), (-66, 24), (-44, 46), (-20, 60), (0, 78)]
        let web = Path { path in
            for thread in threads {
                path.move(to: corner)
                path.addLine(to: CGPoint(x: corner.x + thread.0, y: corner.y + thread.1))
            }
            for reach in [0.3, 0.55, 0.82] {
                for (from, to) in zip(threads, threads.dropFirst()) {
                    path.move(to: CGPoint(x: corner.x + from.0 * reach, y: corner.y + from.1 * reach))
                    // Each strand sags a little towards the corner.
                    path.addQuadCurve(
                        to: CGPoint(x: corner.x + to.0 * reach, y: corner.y + to.1 * reach),
                        control: CGPoint(
                            x: corner.x + (from.0 + to.0) / 2 * reach * 0.84,
                            y: corner.y + (from.1 + to.1) / 2 * reach * 0.84))
                }
            }
        }
        context.stroke(web, with: .color(.dust.opacity(0.38 * dust.cobweb)), lineWidth: 0.8)
    }
}

struct DustPile: View {
    let dust: Dust
    /// Where the bunnies sit: mostly in the margins, clear of text and of the round button in the middle.
    private static let spots: [(x: CGFloat, size: CGFloat)] = [(0.93, 20), (0.045, 15), (0.74, 16)]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            Drift(amount: dust.amount).fill(Color.dust.opacity(0.42))
            ForEach(0..<dust.bunnies, id: \.self) { index in
                let spot = Self.spots[index]
                DustBunny(seed: Double(index) * 1.7).frame(width: spot.size, height: spot.size * 1.4)
                    .position(x: space.size.width * spot.x, y: space.size.height - spot.size * 0.7 - 1)
                    .transition(
                        reduceMotion ? .opacity : .offset(x: spot.x < 0.5 ? -120 : 60, y: -4).combined(with: .opacity))
            }
        }.frame(height: 32)
    }
}

/// An uneven line of dust, deepest at the ends of the bar.
private struct Drift: Shape {
    var amount: Double
    nonisolated var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        guard amount > 0 else { return Path() }
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            for x in stride(from: 0, through: rect.width, by: 3) {
                let across = Double(x / rect.width)
                let ends = pow(abs(across - 0.5) * 2, 1.6)
                let bumps = 0.65 + 0.25 * sin(across * 23) + 0.2 * sin(across * 61 + 1)
                path.addLine(to: CGPoint(x: rect.minX + x, y: rect.maxY - 9 * amount * ends * bumps))
            }
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// A ball of fluff with ears that blinks now and then.
private struct DustBunny: View {
    let seed: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 1 : timeline.date.timeIntervalSinceReferenceDate + seed
            Canvas { context, size in
                let radius = size.width / 2
                let center = CGPoint(x: radius, y: size.height - radius)
                for side in [-1.0, 1.0] {
                    var ear = context
                    ear.translateBy(x: center.x + side * radius * 0.36, y: center.y - radius * 0.7)
                    ear.rotate(by: .degrees(side * (14 + 4 * sin(time * 1.6))))
                    ear.fill(
                        Path(
                            ellipseIn: CGRect(
                                x: -radius * 0.2, y: -radius * 0.9, width: radius * 0.4, height: radius * 1.2)),
                        with: .color(.dust))
                }
                let fluff = Path { path in
                    path.addLines(
                        (0..<44).map { step in
                            let angle = Double(step) / 44 * 2 * .pi
                            let reach = radius * (step % 2 == 0 ? 0.98 : 0.86)
                            return CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach)
                        })
                    path.closeSubpath()
                }
                context.fill(fluff, with: .color(.dust))
                let blinking = time.truncatingRemainder(dividingBy: 3.7) < 0.16
                for side in [-1.0, 1.0] {
                    let height = radius * (blinking ? 0.08 : 0.34)
                    context.fill(
                        Path(
                            ellipseIn: CGRect(
                                x: center.x + side * radius * 0.34 - radius * 0.13, y: center.y - height / 2,
                                width: radius * 0.26, height: height)), with: .color(.paper))
                }
            }
        }
    }
}
