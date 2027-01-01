import CloudKit
import SwiftUI

/// The colors of the week's house, which the display borrows.
private enum Night {
    static let sky = Color(rgb: 0x1B1D27)
    static let hill = Color(rgb: 0x252832)
    static let wall = Color(rgb: 0x34323A)
    static let roof = Color(rgb: 0x45363A)
    static let lamp = Color(rgb: 0xFFC98A)
    static let tree = Color(rgb: 0x243A31)
    static let unlit = Color(rgb: 0x24252E)
}

/// The display's own sign, where an adult has an initial.
private struct DisplayMark: View {
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: "iphone").font(.system(size: size * 0.5)).foregroundStyle(Night.lamp)
            .frame(width: size, height: size).background(Night.sky, in: Circle()).accessibilityHidden(true)
    }
}

// MARK: Who's in this home

/// Who’s in this home.
struct MembersView: View {
    @Environment(NestStore.self) private var store
    @State private var adding = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Who’s in this home").font(.page).tracking(-0.9)
                VStack(spacing: 0) {
                    adult(store.me)
                    adult(store.partner)
                }
                VStack(alignment: .leading, spacing: 0) {
                    NestHeading("The home’s display") { EmptyView() }
                    if let display = store.board.setup?.display {
                        NavigationLink(value: Route.display) { row(display) }
                            .buttonStyle(.plain).accessibilityIdentifier("display.settings")
                    } else {
                        Text("An old iPhone in the kitchen can show the day to everyone at home.")
                            .font(.nest(15, .regular)).foregroundStyle(Color.muted).padding(.bottom, 6)
                        AddRow("Add a display") { adding = true }.accessibilityIdentifier("display.add")
                    }
                }
            }.page()
        }
        .sheet(isPresented: $adding) { DisplayAddView() }
    }

    private func adult(_ name: String) -> some View {
        HStack(spacing: 14) {
            NestAvatar(name: name, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(name).font(.nest(17))
                    if name == store.me { Text("(you)").font(.nest(17, .regular)).foregroundStyle(Color.muted) }
                }
                Text("Adult · sees and does everything").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
        }.frame(minHeight: 64)
    }

    private func row(_ display: HomeSetup.Display) -> some View {
        HStack(spacing: 14) {
            DisplayMark(size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("Kitchen").font(.nest(17)).foregroundStyle(Color.ink)
                Text(display.stage == .on ? "Display · connected" : "Invited, not opened yet")
                    .font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted)
                .accessibilityHidden(true)
        }.frame(minHeight: 64).contentShape(Rectangle())
    }
}

/// The three steps to put an old phone on the wall. Only the one whose iCloud the home is in can invite.
struct DisplayAddView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var share: CKShare?
    @State private var sharing = false
    @State private var invited = false
    @State private var working = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SheetTop(title: "Add a display")
                step(1, "Give the phone its own Apple account",
                    "Then neither one’s messages or photos are in the kitchen. The phone needs iOS 18: iPhone XS, XR or newer.")
                step(2, "Share the family calendar with it",
                    "In the iPhone’s Calendar app. Huushold doesn’t send calendars between phones.")
                step(3, "Send it the invitation",
                    "Open the invitation on the old phone and choose “Use as the home’s display”.")
                invitation
            }.page().padding(.top, 18)
        }
        .background(Color.snow)
        .presentationDragIndicator(.visible).presentationCornerRadius(31)
        .sheet(isPresented: $sharing, onDismiss: { if invited { dismiss() } }) {
            if let share {
                CloudShareView(share: share, container: store.cloud.container) {
                    invited = true
                    store.inviteDisplay()
                }
            }
        }
        .alert("iCloud", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: {
            Text(error ?? "")
        }
    }

    @ViewBuilder private var invitation: some View {
        if store.demo {
            quiet("Sample data stays on this iPhone. Create your own household to use iCloud.")
        } else if store.cloud.isParticipant {
            // The owner is always the household's first.
            quiet("Only \(store.partner) can send the invitation, because the home is in their iCloud. Ask them to do it on their own phone.")
                .accessibilityIdentifier("display.owner")
        } else if !store.cloud.isConfigured {
            quiet("Use an iCloud-enabled device build to share this household.")
        } else if !store.syncEnabled {
            quiet("Turn on iCloud sync first, so the display can see your home.")
            PrimaryButton("Household settings", icon: "icloud") {
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    store.showSettings = true
                }
            }
        } else {
            PrimaryButton("Invite the display", icon: "square.and.arrow.up", action: invite)
                .disabled(working || store.syncing).accessibilityIdentifier("display.invite")
        }
    }

    private func invite() {
        working = true
        Task {
            defer { working = false }
            guard await store.refresh() else {
                error = store.cloud.status
                return
            }
            do {
                share = try await store.cloud.makeShare()
                sharing = true
            } catch { self.error = error.localizedDescription }
        }
    }

    private func quiet(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.nest(15, .regular)).foregroundStyle(Color.muted).panel()
    }

    private func step(_ number: Int, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(verbatim: "\(number)").font(.nest(15)).frame(width: 28, height: 28).background(Color.field, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.nest(17))
                Text(text).font(.nest(15, .regular)).foregroundStyle(Color.muted)
            }
        }
    }
}

/// What the display shows.
struct DisplaySettingsView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var removing = false
    @State private var adding = false

    private var display: HomeSetup.Display { store.board.setup?.display ?? HomeSetup.Display() }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    DisplayMark(size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("The home’s display").font(.nest(17))
                        Text(display.stage == .on ? "Connected" : "Invited, not opened yet")
                            .font(.nest(13)).foregroundStyle(Color.muted)
                    }
                }
                Button("See what it shows") { store.full = .display }.accessibilityIdentifier("display.open")
                if display.stage == .invited {
                    Button("Show the steps and invite again") { adding = true }.accessibilityIdentifier("display.again")
                }
            }
            Section {
                toggle("The day’s events", icon: "calendar", \.events, id: "events")
                toggle("One small thing to clean", icon: "sparkles", \.cleaning, id: "cleaning")
                toggle("In progress now", icon: "clock", \.doing, id: "doing")
                toggle("Waiting for a reply", icon: "bubble.left", \.waiting, id: "waiting")
            } header: {
                Text("On the display")
            } footer: {
                Text("Chats, memory and what messages say are never shown. A line such as “Bring: library books” in an event’s notes shows under the event.")
            }
            if !store.board.duties.isEmpty { kept }
            Section {
                toggle("Dim at night", icon: "moon", \.dim, id: "dim")
            }
            Section {
                Button("Remove the display", role: .destructive) { removing = true }.accessibilityIdentifier("display.remove")
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Kitchen")
        .sheet(isPresented: $adding) { DisplayAddView() }
        .confirmationDialog("Remove the display from this home?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                store.removeDisplay()
                dismiss()
            }
        } message: {
            Text("The old phone stops showing your home once it’s online. If you no longer have it, also remove its Apple account in Household settings, where you manage sharing.")
        }
    }

    private func toggle(
        _ title: LocalizedStringKey, icon: String, _ value: WritableKeyPath<HomeSetup.Display, Bool> & Sendable, id: String
    ) -> some View {
        let shown = Binding<Bool>(
            get: { display[keyPath: value] },
            set: { on in store.changeDisplay { $0[keyPath: value] = on } })
        return Toggle(isOn: shown) { Label(title, systemImage: icon) }.accessibilityIdentifier("display.show.\(id)")
    }

    private var kept: some View {
        Section {
            ChipRows {
                ForEach(store.board.duties) { duty in chip(duty) }
            }
            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        } header: {
            Text("Not in the kitchen")
        } footer: {
            Text("Guests see the kitchen too. On your own phones you both still see everything.")
        }
    }

    private func chip(_ duty: Duty) -> some View {
        let off = display.hidden.contains(duty.id)
        return Button {
            store.changeDisplay { display in
                if off { display.hidden.removeAll { $0 == duty.id } } else { display.hidden.append(duty.id) }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: duty.icon).font(.system(size: 14))
                Text(duty.title).font(.nest(15, .regular)).lineLimit(1)
            }
            .padding(.horizontal, 15).frame(minHeight: 40)
            .foregroundStyle(off ? Color.paper : Color.ink).background(off ? Color.ink : Color.field, in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(off ? .isSelected : []).accessibilityIdentifier("display.hide")
    }
}

/// Capsules one after another, on as many rows as they need.
private struct ChipRows: Layout {
    var spacing: CGFloat = 8

    private func places(_ subviews: Subviews, width: CGFloat) -> (spots: [CGPoint], height: CGFloat) {
        var spots = [CGPoint]()
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            spots.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
        }
        return (spots, y + row)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 340
        return CGSize(width: width, height: places(subviews, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let spots = places(subviews, width: bounds.width).spots
        for (view, spot) in zip(subviews, spots) {
            view.place(
                at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y),
                proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

// MARK: On the old phone

/// The invitation, opened on the phone that becomes the display.
struct DisplayJoinView: View {
    @Environment(NestStore.self) private var store
    let invitation: CKShare.Metadata
    private var inviter: String { (invitation.ownerIdentity.nameComponents?.formatted() ?? "").trimmed }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    DisplayHouse(lit: [0, 2, 3, 5]).frame(width: 210).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("This phone becomes the home’s display").font(.page).tracking(-0.9)
                        Group {
                            if inviter.isEmpty {
                                Text("It shows the day to everyone at home and belongs to neither one.")
                            } else {
                                Text("Invited by \(inviter).")
                            }
                        }.font(.nest(17, .regular)).foregroundStyle(Color.muted)
                    }
                    line("house", "Shows the day", "What’s on, what to bring and what each is doing.")
                    line("checkmark.circle", "Anyone can tick", "It asks who did it.")
                    line("lock", "Keeps the rest away", "No chats, memory or messages on the screen.")
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Two things on this phone").font(.nest(16))
                        Text("Accept the family calendar invitation too, or the day stays empty. Then keep the phone on its charger.")
                            .font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    }.panel()
                    if store.started && !store.demo {
                        Text("This replaces the current household on this iPhone. A local recovery copy of your own board is kept. Sample data is discarded.")
                            .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                    }
                }.page().padding(.top, 18)
            }
            VStack(spacing: 6) {
                PrimaryButton("Start showing") { Task { await store.join(invitation, asDisplay: true) } }
                    .accessibilityIdentifier("display.start")
                Button { store.displayInvitation = nil } label: {
                    Text("Not now").font(.nest(15)).foregroundStyle(Color.muted).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("display.later")
            }
            .disabled(store.syncing).padding(.horizontal, 24).padding(.vertical, 10)
        }
        .background(Color.snow.ignoresSafeArea())
    }

    private func line(_ icon: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 19)).foregroundStyle(Color.violet).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.nest(17))
                Text(detail).font(.nest(15, .regular)).foregroundStyle(Color.muted)
            }
        }
    }
}

/// The way out of the display, behind a long press on its clock: its calendars, and being something else from now on.
private struct DisplayPhoneView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var stopping = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { CalendarPickerView() } label: { Label("Calendars on the display", systemImage: "calendar") }
                        .accessibilityIdentifier("display.calendars")
                } footer: {
                    Text("The day’s events come from this phone’s own calendars.")
                }
                Section("iCloud") {
                    Text(store.cloud.status)
                    Button("Sync now") { Task { await store.refresh() } }.disabled(store.syncing)
                }
                Section {
                    Button("Stop being the display", role: .destructive) { stopping = true }
                        .accessibilityIdentifier("display.stop")
                }
            }
            .scrollContentBackground(.hidden).background(Color.snow)
            .navigationTitle("This phone").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("What is this phone from now on?", isPresented: $stopping, titleVisibility: .visible) {
                Button("Not part of this home", role: .destructive) {
                    dismiss()
                    store.removeDisplay()
                }
                Button("\(store.me)’s own phone") {
                    dismiss()
                    store.becomeOwnPhone()
                }
            } message: {
                Text("Nothing changes on your other phones.")
            }
        }
        .font(.nest(16)).foregroundStyle(Color.ink).tint(.violet)
    }
}

/// Removed from the home on another phone, or here. It leaves the household by itself.
private struct DisplayRemoved: View {
    @Environment(NestStore.self) private var store
    var body: some View {
        VStack(spacing: 14) {
            Text("This phone is no longer the home’s display").font(.display(26)).multilineTextAlignment(.center)
            ProgressView()
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await store.leaveRemovedDisplay() }
    }
}

// MARK: The display

/// The home’s display, read from across the kitchen.
struct DisplayView: View {
    @Environment(NestStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var feed = CalendarFeed.shared
    @State private var now = Date.now
    /// Woken at night, until this.
    @State private var awake = Date.distantPast
    @State private var asking = false
    @State private var showsHow = false
    @State private var done: DisplayTick?
    @State private var settings = false
    /// Whether a sync has been tried since the app opened, so the first seconds don't look like a lost connection.
    @State private var tried = false
    /// The screen's brightness before the night, also after a restart. Zero when it isn't dimmed.
    @AppStorage("display.daylight") private var daylight = 0.0

    private var shows: HomeSetup.Display { store.board.setup?.display ?? HomeSetup.Display() }
    private var part: DisplayBoard.Part { DisplayBoard.part(at: now, dim: shows.dim && now >= awake) }
    private var removed: Bool { store.isDisplay && store.board.setup?.display == nil }
    private var lowLight: Bool { store.isDisplay && phase == .active && part == .night }
    private var events: [DayEvent] {
        let day = DisplayBoard.day(at: now)
        return feed.events(
            from: day.start, to: day.end, members: [store.board.household.first, store.board.household.second], sample: store.demo)
    }

    var body: some View {
        Group {
            if removed {
                DisplayRemoved()
            } else if part == .night {
                night
            } else {
                daytime
            }
        }
        .background(backdrop.ignoresSafeArea())
        .overlay(alignment: .topTrailing) { if !store.isDisplay { close } }
        .statusBarHidden(store.isDisplay).persistentSystemOverlays(store.isDisplay ? .hidden : .automatic)
        .sheet(isPresented: $settings) { DisplayPhoneView() }
        .task(id: phase) { await keepTime() }
        .task(id: phase) { await keepSynced() }
        .onChange(of: phase, initial: true) { stayOn(phase == .active) }
        .onChange(of: lowLight, initial: true) { dim(lowLight) }
        .onDisappear {
            stayOn(false)
            dim(false)
        }
    }

    @ViewBuilder private var backdrop: some View {
        if part == .night {
            Color.paper
        } else {
            LinearGradient(stops: [.init(color: Night.sky, location: 0), .init(color: .snow, location: 0.46)], startPoint: .top, endPoint: .bottom)
        }
    }

    private var close: some View {
        Button { store.full = nil } label: {
            Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
                .frame(width: 36, height: 36).background(Color.field, in: Circle())
        }
        .buttonStyle(.plain).padding(.trailing, 20).accessibilityLabel("Close").accessibilityIdentifier("display.close")
    }

    // MARK: The phone itself

    private func keepTime() async {
        guard phase == .active else { return }
        while !Task.isCancelled {
            now = .now
            if let done, !holds(done) { self.done = nil }
            try? await Task.sleep(for: .seconds(60 - Calendar.current.component(.second, from: now)))
        }
    }

    /// iCloud's own notices can be late or missed, so the display also asks.
    private func keepSynced() async {
        guard phase == .active, store.isDisplay else { return }
        while !Task.isCancelled {
            await store.refresh()
            // False while another sync is under way.
            if !store.syncing { tried = true }
            try? await Task.sleep(for: .seconds(300))
        }
    }

    private func stayOn(_ on: Bool) { UIApplication.shared.isIdleTimerDisabled = on && store.isDisplay }

    private func dim(_ on: Bool) {
        if on {
            if daylight == 0 { daylight = max(0.2, Double(UIScreen.main.brightness)) }
            UIScreen.main.brightness = 0.05
        } else if daylight > 0 {
            UIScreen.main.brightness = CGFloat(daylight)
            daylight = 0
        }
    }

    // MARK: By day

    private var daytime: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let old = oldNews {
                HStack(spacing: 8) {
                    Image(systemName: "wifi").font(.system(size: 16)).accessibilityHidden(true)
                    old
                }
                .font(.nest(16, .regular)).foregroundStyle(Night.lamp).padding(.horizontal, 24).padding(.top, 14)
                .accessibilityIdentifier("display.old")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if shows.events { eventSection }
                    if shows.cleaning {
                        section("One small thing") { cleaning }
                    }
                    if shows.doing { doing }
                    if shows.waiting { waiting }
                }
                .padding(.horizontal, 24).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text(now.formatted(.dateTime.hour().minute())).font(.display(84)).tracking(-2.5).monospacedDigit()
                Text("\(now.formatted(.dateTime.weekday(.wide)).sentenceCased) \(now.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.nest(22, .regular)).foregroundStyle(Color.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1) { if store.isDisplay { settings = true } }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Settings of this phone") { if store.isDisplay { settings = true } }
            .accessibilityIdentifier("display.clock")
            Spacer(minLength: 0)
            DisplayHouse(lit: DisplayBoard.lit(store.board, now: now)).frame(width: 130)
        }
        // Room for the button that closes it, on a phone that only looks.
        .padding(.horizontal, 24).padding(.top, store.isDisplay ? 20 : 50)
    }

    /// Nil while what's shown is fresh. A phone somebody only looks from has its own ways to tell.
    private var oldNews: Text? {
        guard store.isDisplay else { return nil }
        if store.cloud.householdGone { return Text("This home is no longer shared with this phone.") }
        guard tried, DisplayBoard.isStale(store.synced, at: now) else { return nil }
        guard let synced = store.synced else { return Text("No connection right now.") }
        if Calendar.current.isDate(synced, inSameDayAs: now) {
            return Text("No connection. Last updated at \(synced.formatted(.dateTime.hour().minute())).")
        }
        return Text("No connection. Last updated on \(synced.formatted(.dateTime.day().month(.abbreviated))).")
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.nest(16)).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func big(_ text: String) -> some View {
        Text(text).font(.nest(22, .regular)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Events

    private var eventSection: some View {
        let events = self.events
        return section(DisplayBoard.showsTomorrow(at: now) ? "Ready for tomorrow" : "Today") {
            if !feed.isSetUp(sample: store.demo) {
                Text("No calendar is chosen on this phone yet.").font(.nest(22, .regular)).foregroundStyle(Color.muted)
                if store.isDisplay {
                    LittleButton("Choose calendars") { settings = true }.accessibilityIdentifier("display.choose")
                }
            } else if events.isEmpty {
                Text("Nothing in the calendar.").font(.nest(22, .regular)).foregroundStyle(Color.muted)
            } else {
                ForEach(events) { eventRow($0) }
            }
        }
    }

    private func eventRow(_ event: DayEvent) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(event.allDay ? "" : event.start.formatted(.dateTime.hour().minute()))
                .font(.nest(22)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(Night.lamp).frame(width: 66, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                big(event.title)
                if let bring = DisplayBoard.bring(in: event.notes) { small(Text("Bring: \(bring)")) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) { ForEach(event.members, id: \.self) { NestAvatar(name: $0, size: 30) } }
        }.accessibilityElement(children: .combine)
    }

    private func small(_ text: Text) -> some View {
        text.font(.nest(17, .regular)).foregroundStyle(Color.muted).multilineTextAlignment(.leading)
    }

    // MARK: Cleaning

    private func holds(_ tick: DisplayTick) -> Bool {
        store.board.routines[id: tick.routine].map { tick.holds(for: $0, at: now) } ?? false
    }

    @ViewBuilder private var cleaning: some View {
        if let done, holds(done), let routine = store.board.routines[id: done.routine] {
            finished(routine, done)
        } else if let routine = DisplayBoard.cleaning(store.board, at: now) {
            if asking {
                who(routine)
            } else {
                todo(routine)
            }
        } else {
            Text("Nothing today. Enjoy.").font(.nest(22, .regular)).foregroundStyle(Color.muted)
        }
    }

    private func todo(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.snappy) { asking = true } } label: {
                HStack(spacing: 16) {
                    Circle().strokeBorder(Color.ring, lineWidth: 2).frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        big(routine.title)
                        small(Text("\(routine.room) · \(routine.minutes) min"))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18).padding(.vertical, 14).frame(minHeight: 84)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 24)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("display.clean")
            if let steps = routine.guide?.steps, !steps.isEmpty { how(steps) }
        }
    }

    private func how(_ steps: [GuideStep]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsHow {
                ForEach(steps) { step in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.nest(18, .regular))
                        if !step.how.isEmpty { Text(step.how).font(.nest(18, .regular)).foregroundStyle(Color.muted) }
                    }
                }
            }
            Button { withAnimation(.snappy) { showsHow.toggle() } } label: {
                Text(showsHow ? "Hide" : "With what and how?").font(.nest(16)).foregroundStyle(Color.violet).frame(minHeight: 44)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("display.how")
        }.padding(.horizontal, 4)
    }

    private func who(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Who did it?").font(.nest(22, .regular))
                Spacer()
                Button { withAnimation(.snappy) { asking = false } } label: {
                    Text("Cancel").font(.nest(16)).foregroundStyle(Color.muted).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("display.cancel")
            }
            HStack(spacing: 10) {
                person(store.board.household.first, routine)
                person(store.board.household.second, routine)
                answer(routine, by: nil, id: "both") {
                    MemberPair(size: 40)
                    Text("Together")
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 16)
        .background(Color.field, in: RoundedRectangle(cornerRadius: 24))
    }

    private func person(_ name: String, _ routine: Routine) -> some View {
        answer(routine, by: name, id: name) {
            NestAvatar(name: name, size: 40)
            Text(name)
        }
    }

    private func answer<Content: View>(
        _ routine: Routine, by name: String?, id: String, @ViewBuilder content: () -> Content
    ) -> some View {
        Button {
            withAnimation(.snappy) {
                done = store.finishOnDisplay(routine.id, by: name)
                asking = false
                showsHow = false
                // The tick is later than the last full minute.
                now = .now
            }
        } label: {
            VStack(spacing: 8) { content() }
                .font(.nest(17)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Color.ink)
                .padding(.horizontal, 4).padding(.vertical, 14).frame(maxWidth: .infinity)
                .background(Color.snow, in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("display.who.\(id)")
    }

    private func finished(_ routine: Routine, _ tick: DisplayTick) -> some View {
        HStack(spacing: 16) {
            Image(systemName: "checkmark").font(.system(size: 22, weight: .semibold)).foregroundStyle(Night.sky)
                .frame(width: 44, height: 44).background(Night.lamp, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                big(routine.title)
                if let who = tick.who {
                    small(Text("\(who) did it. Thank you!"))
                } else {
                    small(Text("Done together. Thank you!"))
                }
            }
            Spacer(minLength: 0)
            LittleButton("Undo") {
                withAnimation(.snappy) {
                    store.undoOnDisplay(tick)
                    done = nil
                }
            }.accessibilityIdentifier("display.undo")
        }
        .padding(.horizontal, 18).padding(.vertical, 14).frame(minHeight: 84)
        .background(Color.field, in: RoundedRectangle(cornerRadius: 24))
    }

    // MARK: What's open

    @ViewBuilder private var doing: some View {
        let tasks = DisplayBoard.doing(store.board, hidden: shows.hidden)
        if !tasks.isEmpty {
            section("In progress now") {
                ForEach(tasks) { task in
                    HStack(spacing: 12) {
                        NestAvatar(name: task.owner, size: 30)
                        big(task.title)
                    }.frame(minHeight: 34).accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        let waiting = DisplayBoard.waiting(store.board, hidden: shows.hidden, now: now)
        if !waiting.isEmpty {
            section("Waiting for a reply") {
                ForEach(waiting) { item in
                    HStack(spacing: 12) {
                        big(item.title)
                        Spacer(minLength: 0)
                        small(Text("\(item.days) d")).monospacedDigit().fixedSize()
                    }.frame(minHeight: 34)
                }
            }
        }
    }

    // MARK: At night

    /// Only the time and the first thing of the morning. A tap shows the rest for two minutes.
    private var night: some View {
        Button {
            now = .now
            awake = now.addingTimeInterval(120)
        } label: {
            VStack(spacing: 14) {
                Text(now.formatted(.dateTime.hour().minute())).font(.display(84)).tracking(-2.5).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                if shows.events, let first = events.first { nextLine(first).font(.nest(18, .regular)).multilineTextAlignment(.center) }
            }
            .foregroundStyle(Color.ink).opacity(0.38).padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("display.wake")
    }

    private func nextLine(_ event: DayEvent) -> Text {
        let day = DisplayBoard.showsTomorrow(at: now) ? String(localized: "Tomorrow") : String(localized: "Today")
        let time = event.allDay ? "" : " \(event.start.formatted(.dateTime.hour().minute()))"
        return Text(verbatim: "\(day)\(time) · \(event.title)")
    }
}

/// The week as a small house: a window is lit for each day something got done. Monday to Saturday on two floors, Sunday in
/// the attic.
private struct DisplayHouse: View {
    let lit: Set<Int>

    private static let size = CGSize(width: 380, height: 340)
    private static let windows: [CGPoint] = [
        CGPoint(x: 104, y: 164), CGPoint(x: 170, y: 164), CGPoint(x: 236, y: 164), CGPoint(x: 104, y: 234), CGPoint(x: 170, y: 234), CGPoint(x: 236, y: 234), CGPoint(x: 170, y: 94),
    ]
    private static let stars: [CGPoint] = [
        CGPoint(x: 30, y: 40), CGPoint(x: 76, y: 88), CGPoint(x: 58, y: 22), CGPoint(x: 320, y: 120), CGPoint(x: 352, y: 64), CGPoint(x: 128, y: 30), CGPoint(x: 262, y: 44), CGPoint(x: 24, y: 150), CGPoint(x: 358, y: 176),
    ]

    var body: some View {
        Canvas { context, size in
            var house = context
            house.scaleBy(x: size.width / Self.size.width, y: size.height / Self.size.height)
            draw(in: house)
        }
        .aspectRatio(Self.size, contentMode: .fit)
        .mask { LinearGradient(stops: [.init(color: .black, location: 0.84), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        .accessibilityHidden(true)
    }

    private func draw(in context: GraphicsContext) {
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: x, y: y, width: width, height: height) }
        func shape(_ corners: (CGFloat, CGFloat)...) -> Path {
            Path { path in
                path.addLines(corners.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
            }
        }
        /// From one edge to the other through these curves, and filled to the bottom.
        func hill(_ start: CGFloat, _ curves: [(to: CGPoint, control: CGPoint)]) -> Path {
            Path { path in
                path.move(to: CGPoint(x: 0, y: start))
                for curve in curves { path.addQuadCurve(to: curve.to, control: curve.control) }
                path.addLine(to: CGPoint(x: 380, y: 340))
                path.addLine(to: CGPoint(x: 0, y: 340))
                path.closeSubpath()
            }
        }
        for (index, star) in Self.stars.enumerated() {
            let radius: CGFloat = index % 3 == 0 ? 2 : 1.3
            let dot = Path(ellipseIn: box(star.x - radius, star.y - radius, radius * 2, radius * 2))
            context.fill(dot, with: .color(Color.ink.opacity(0.55)))
        }
        let moon = Path(ellipseIn: box(296.8, 34, 42, 42)).subtracting(Path(ellipseIn: box(308, 32, 37, 37)))
        context.fill(moon, with: .color(Color.ink.opacity(0.85)))
        let far = hill(280, [
            (to: CGPoint(x: 190, y: 260), control: CGPoint(x: 90, y: 234)),
            (to: CGPoint(x: 380, y: 244), control: CGPoint(x: 290, y: 286)),
        ])
        context.fill(far, with: .color(Night.hill.opacity(0.55)))
        for tree in [
            shape((40, 292), (60, 234), (80, 292)), shape((44, 268), (60, 222), (76, 268)),
            shape((318, 296), (335, 246), (352, 296)), shape((321, 274), (335, 234), (349, 274)),
        ] {
            context.fill(tree, with: .color(Night.tree))
        }
        let smoke = Path { path in
            path.move(to: CGPoint(x: 257, y: 62))
            path.addQuadCurve(to: CGPoint(x: 257, y: 42), control: CGPoint(x: 248, y: 51))
            path.addQuadCurve(to: CGPoint(x: 257, y: 22), control: CGPoint(x: 266, y: 33))
        }
        context.stroke(smoke, with: .color(Color.muted.opacity(0.35)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        context.fill(Path(box(246, 68, 22, 44)), with: .color(Night.roof))
        context.fill(Path(box(84, 146, 212, 150)), with: .color(Night.wall))
        context.fill(shape((190, 46), (66, 150), (314, 150)), with: .color(Night.roof))
        for (day, spot) in Self.windows.enumerated() {
            let pane = Path(roundedRect: box(spot.x, spot.y, 40, 44), cornerRadius: 5)
            if lit.contains(day) {
                let glow = Path(roundedRect: box(spot.x - 9, spot.y - 9, 58, 62), cornerRadius: 14)
                context.fill(glow, with: .color(Night.lamp.opacity(0.16)))
                context.fill(pane, with: .color(Night.lamp))
            } else {
                context.fill(pane, with: .color(Night.unlit))
                let curtain = Path { path in
                    path.move(to: CGPoint(x: spot.x + 4, y: spot.y + 4))
                    path.addLine(to: CGPoint(x: spot.x + 36, y: spot.y + 4))
                    for x in [spot.x + 13, spot.x + 27] {
                        path.move(to: CGPoint(x: x, y: spot.y + 4))
                        path.addLine(to: CGPoint(x: x, y: spot.y + 40))
                    }
                }
                context.stroke(curtain, with: .color(Color.ring.opacity(0.6)), lineWidth: 1.5)
            }
        }
        let near = hill(294, [
            (to: CGPoint(x: 200, y: 288), control: CGPoint(x: 110, y: 276)),
            (to: CGPoint(x: 380, y: 284), control: CGPoint(x: 290, y: 300)),
        ])
        context.fill(near, with: .color(Night.hill))
    }
}
