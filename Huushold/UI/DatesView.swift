import SwiftUI

/// Asks for new suggestions in the background when the app is opened, whichever page it opens on.
struct SuggestionRunner: ViewModifier {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.scenePhase) private var phase
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ahead.ai") private var openAITailored = false

    private struct Opening: Hashable { var active: Bool, started: Bool, ai: String? }

    func body(content: Content) -> some View {
        let current = OpenAIRoute.current(key: apiKey, account: account, source: source)
        let tailored = current?.atHome == true ? HomeClaude.shared.ahead == true : openAITailored
        let route = tailored ? current : nil
        content.task(id: Opening(active: phase == .active, started: store.started, ai: route?.via)) {
            guard phase == .active, store.started, !store.isDisplay else { return }
            if store.syncEnabled {
                // The partner's new tasks come first, so they don't need another round.
                try? await Task.sleep(for: .seconds(1))
                for _ in 0..<30 where store.syncing && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(500)) }
                guard !Task.isCancelled else { return }
            }
            await store.lookAhead(route: route, opened: true)
        }
    }
}

/// "Suggestions" at the end of Home: a few things a day, each one tap away from being someone's task or already done.
struct AheadSection: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ahead.ai") private var openAITailored = false
    @AppStorage("ahead.aiOffered") private var openAIOffered = false
    @AppStorage("ahead.introduced") private var introduced = false
    @State private var adding = false
    @State private var consent = false
    /// Only a refresh asked for here says that it failed.
    @State private var refreshed = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    /// Each company is allowed by itself.
    private var tailored: Bool { route?.atHome == true ? HomeClaude.shared.ahead == true : openAITailored }
    private var offered: Bool { route?.atHome == true ? HomeClaude.shared.ahead != nil : openAIOffered }
    private var ahead: LookingAhead { store.ahead }
    private var showsIntro: Bool { !introduced && !tailored && store.board.dates.isEmpty && ahead.suggestions.isEmpty }
    private var offersAI: Bool { route != nil && !tailored && !offered }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NestHeading("Suggestions") { refresh }
            if let done = ahead.done { AheadDone(text: done.text) { ahead.undo(in: store) } }
            HelpSuggestions()
            if ahead.suggestions.isEmpty && store.helpful.isEmpty && store.heavyRoutines.isEmpty {
                if ahead.writing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Seeing what’s coming…").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    }.frame(minHeight: 44)
                } else {
                    Text("No suggestions").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).accessibilityIdentifier("ahead.empty")
                }
            }
            VStack(spacing: 4) { ForEach(ahead.suggestions) { AheadCard(suggestion: $0) } }
            if refreshed, tailored, !ahead.writing, let problem = ahead.problem {
                Text("The last try didn’t work. \(problem)").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            }
            if showsIntro, !ahead.writing { intro.padding(.top, 8) }
            if offersAI {
                Button("Let AI suggest things for us", systemImage: "sparkles") { consent = true }
                    .font(.nest(15, .medium)).foregroundStyle(Color.violet).frame(minHeight: 44).padding(.top, 4)
            }
        }
        .animation(.snappy, value: ahead.suggestions)
        .animation(.snappy, value: ahead.done?.text)
        .onDisappear {
            ahead.clearDone()
            store.helping.clearDone()
        }
        .task(id: stamp) { await store.lookAhead(route: tailored ? route : nil) }
        .sheet(isPresented: $adding) { DateEditor(item: KeyDate(title: "", day: Day.text(.now)), existing: false) }
        .modifier(AheadConsent(shown: $consent, service: route?.service ?? "OpenAI", atHome: route?.atHome == true))
    }

    private var refresh: some View {
        Button {
            refreshed = true
            ahead.again()
            Task { await store.lookAhead(route: tailored ? route : nil) }
        } label: {
            HStack(spacing: 6) {
                if !ahead.writing { Image(systemName: "arrow.clockwise").font(.system(size: 13)) }
                Text(ahead.writing ? "Looking…" : "Refresh")
            }
            .foregroundStyle(ahead.writing ? Color.muted : Color.violet).frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(ahead.writing).accessibilityLabel("Refresh suggestions").accessibilityIdentifier("ahead.refresh")
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save birthdays, the car inspection, insurance renewals and passports. Huushold brings each one up early enough to act on.")
                .font(.nest(15, .regular)).foregroundStyle(Color.muted)
            HStack {
                LittleButton("Add a date", dark: true) { adding = true }
                LittleButton("Not now") { introduced = true }
            }
        }.panel()
    }

    /// When any of this changes, there may be something else to show.
    private struct Stamp: Hashable {
        var day: String, dates: [KeyDate], memories: [Memory], tasks: [NestTask], lists: [NestList], routines: [Routine]
        var calendar: Int, chosen: Set<String>, ai: String?
    }
    private var stamp: Stamp {
        Stamp(
            day: Day.text(.now), dates: store.board.dates, memories: store.board.memories, tasks: store.board.tasks,
            lists: store.board.lists, routines: store.board.routines, calendar: CalendarFeed.shared.revision, chosen: CalendarFeed.shared.selected, ai: tailored ? route?.via : nil)
    }
}

private struct AheadConsent: ViewModifier {
    @AppStorage("ahead.ai") private var tailored = false
    @AppStorage("ahead.aiOffered") private var offered = false
    @Binding var shown: Bool
    let service: String
    let atHome: Bool
    func body(content: Content) -> some View {
        content.alert("Let \(service) suggest things for you?", isPresented: $shown) {
            Button("Continue") {
                if atHome { HomeClaude.shared.ahead = true } else { (tailored, offered) = (true, true) }
            }
            Button("Not now", role: .cancel) {
                if !atHome { offered = true } else if HomeClaude.shared.ahead == nil { HomeClaude.shared.ahead = false }
            }
        } message: {
            Text(
                "Once a day and when you open the app with new tasks, Huushold sends \(service) your tasks, notes, archived notes, routines, memory and dates. It also sends how often tasks were put off and groceries bought, which suggestions you took or turned down, and the next four months of the calendars you chose. Nothing changes until you tap a suggestion. You can turn this off under Dates to remember."
            )
        }
    }
}

private struct AheadCard: View {
    @Environment(NestStore.self) private var store
    let suggestion: AheadSuggestion

    private var people: [String] {
        suggestion.owner == store.partner ? [store.partner, store.me] : [store.me, store.partner]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: suggestion.options?.first?.first?.icon ?? suggestion.kind.icon).font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22, height: 24)
                VStack(alignment: .leading, spacing: 6) {
                    Text(suggestion.message).font(.nest(16, .regular)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    ForEach(details, id: \.self) {
                        Text($0).font(.nest(13, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    if !suggestion.steps.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(suggestion.steps, id: \.self) { Text("• \($0)") }
                        }.font(.nest(13, .regular)).foregroundStyle(Color.muted)
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Remind me later", systemImage: "clock") { store.ahead.postpone(suggestion) }
                    Button(suggestion.options == nil ? "Not needed this time" : "No thanks", systemImage: "xmark") { store.ahead.decline(suggestion, in: store) }
                    if let link = suggestion.link, store.exists(link) {
                        Button(link.kind == .date ? "Edit the date" : "Open where it’s from", systemImage: "arrow.up.right") { store.open(link) }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Color.muted).frame(width: 36, height: 28, alignment: .trailing)
                        .contentShape(Rectangle())
                }.accessibilityLabel("More about \(suggestion.title)").accessibilityIdentifier("ahead.more")
            }
            if let options = suggestion.options {
                // Side by side when they fit.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { choices(options) }
                    VStack(alignment: .leading, spacing: 8) { choices(options) }
                }.padding(.leading, 36)
            } else {
                Text("Create a task for").font(.nest(14, .medium)).foregroundStyle(Color.ink).padding(.leading, 36).padding(.bottom, -4)
                HStack(spacing: 8) {
                    ForEach(people, id: \.self) { name in
                        Button { store.ahead.take(suggestion, owner: name, in: store) } label: {
                            HStack(spacing: 8) {
                                NestAvatar(name: name, size: 22)
                                Text(name).font(.nest(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                            }
                            .padding(.leading, 8).padding(.trailing, 14).frame(minHeight: 38).background(Color.field, in: Capsule())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Create a task for \(name)")
                    }
                }.padding(.leading, 36)
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain).accessibilityIdentifier("ahead.card")
    }

    private func choices(_ options: [[IdeaChange]]) -> some View {
        ForEach(Array(options.enumerated()), id: \.offset) { index, option in
            Button { store.ahead.choose(option, of: suggestion, in: store) } label: {
                Text(option.count > 1 && options.count == 1 ? String(localized: "Do it") : option[0].label).font(.nest(14, .medium)).foregroundStyle(Color.ink)
                    .lineLimit(1).padding(.horizontal, 16).frame(minHeight: 38).background(Color.field, in: Capsule())
            }
            .buttonStyle(.plain).accessibilityHint(option.map(\.summary).joined(separator: ", ")).accessibilityIdentifier("ahead.option.\(index)")
        }
    }

    /// What a tap does, for each choice, then where it's from.
    private var details: [String] {
        if let options = suggestion.options {
            return options.map { $0.map(\.summary).joined(separator: ". ") }
        }
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let by = suggestion.timed == true ? IdeaChange.when(suggestion.by) : suggestion.by.formatted(day)
        return [[String(localized: "“\(suggestion.task)” by \(by)"), suggestion.origin].filter { !$0.isEmpty }.joined(separator: " · ")]
    }
}

/// What the last tap did, while Home stays open.
private struct AheadDone: View {
    let text: String
    let undo: () -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.muted).frame(width: 22)
            Text(text).font(.nest(15, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Undo", action: undo).font(.nest(15, .medium)).foregroundStyle(Color.violet).frame(minHeight: 44)
                .accessibilityIdentifier("ahead.undo")
        }.padding(.bottom, 12)
    }
}

/// Everything Huushold keeps an eye on, soonest first.
struct DatesView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ahead.ai") private var openAITailored = false
    @State private var edited: KeyDate?
    @State private var adding = false
    @State private var consent = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    /// Each company is allowed by itself.
    private var tailored: Bool { route?.atHome == true ? HomeClaude.shared.ahead == true : openAITailored }
    private var service: String { route?.service ?? "OpenAI" }

    var body: some View {
        let coming = Horizon.all(store, events: Horizon.events(store))
        let past = store.board.dates.filter { $0.next() == nil }.sorted { $0.day > $1.day }
        ScrollView {
            VStack(alignment: .leading, spacing: .sectionGap) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dates").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    Text("Huushold brings these up on Home early enough to act on.")
                        .font(.nest(14, .regular)).foregroundStyle(Color.muted)
                }
                VStack(spacing: 0) {
                    ForEach(coming) { item in
                        Button { open(item) } label: { row(item) }.buttonStyle(.plain)
                    }
                    AddRow("Add a date") { adding = true }.accessibilityIdentifier("dates.add")
                }
                if !past.isEmpty {
                    VStack(spacing: 0) {
                        NestHeading("Passed") { EmptyView() }
                        ForEach(past) { item in
                            Button { edited = item } label: {
                                line(item.kind.icon, item.title, String(localized: "Change the date to use it again"), item.date)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    if route != nil {
                        Toggle("Daily suggestions from \(service)", isOn: Binding(get: { tailored }, set: { setTailored($0) }))
                            .tint(.violet).accessibilityIdentifier("dates.ai")
                        if tailored, let problem = store.ahead.problem {
                            Text("The last try didn’t work. \(problem)")
                                .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                        }
                        if tailored {
                            HStack(spacing: 10) {
                                LittleButton(store.ahead.writing ? "Looking…" : "Look again now") {
                                    store.ahead.again()
                                    Task { await store.lookAhead(route: route) }
                                }.disabled(store.ahead.writing).accessibilityIdentifier("dates.again")
                                if store.ahead.writing { ProgressView() }
                            }
                        }
                    }
                    Text(
                        route == nil
                            ? "Connect OpenAI in Household settings to get suggestions of things to add or do, from your notes, tasks and calendar."
                            : "Once a day Huushold checks your tasks, notes, memory and calendar for what’s missing, what’s stuck and what’s coming up. You get up to three suggestions a day. Nothing changes until you tap one."
                    ).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
            }.page()
        }
        .foregroundStyle(Color.ink)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $edited) { DateEditor(item: $0, existing: true) }
        .sheet(isPresented: $adding) { DateEditor(item: KeyDate(title: "", day: Day.text(.now)), existing: false) }
        .modifier(AheadConsent(shown: $consent, service: service, atHome: route?.atHome == true))
        .task(id: store.focusDate) {
            guard let id = store.focusDate else { return }
            store.focusDate = nil
            edited = store.board.dates[id: id]
        }
    }

    private func setTailored(_ on: Bool) {
        if on { consent = true } else if route?.atHome == true { HomeClaude.shared.ahead = false } else { openAITailored = false }
    }

    private func open(_ item: Coming) {
        switch item.source {
        case .date(let id): edited = store.board.dates[id: id]
        case .memory(let id):
            store.focusMemory = id
            store.path.append(.memory)
        case .event(let id):
            if let event = Horizon.events(store).first(where: { $0.id == id }) { store.path.append(.event(event)) }
        }
    }

    private func row(_ item: Coming) -> some View {
        let origin: String =
            switch item.source {
            case .date: item.skipped ? String(localized: "Not needed this time") : ""
            case .memory: String(localized: "From a memory")
            case .event: String(localized: "From your calendar")
            }
        let age = item.turns.map { String(localized: "Turns \($0)") } ?? ""
        let away = AheadSuggestion.distance(Day.between(.now, item.date))
        return line(
            item.kind.icon, item.title,
            [age, away.prefix(1).uppercased() + away.dropFirst(), origin].filter { !$0.isEmpty }.joined(separator: " · "),
            item.date)
    }

    private func line(_ icon: String, _ title: String, _ detail: String, _ date: Date) -> some View {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let thisYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        return HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Color.muted).frame(width: 22)
            RowText(title: title, detail: detail)
            Text(date.formatted(thisYear ? style : style.year())).font(.nest(14, .regular)).foregroundStyle(Color.muted)
        }
    }
}

struct DateEditor: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var item: KeyDate
    let existing: Bool
    private static let leads: [(Int, LocalizedStringKey)] = [
        (7, "1 week before"), (14, "2 weeks before"), (21, "3 weeks before"), (30, "\(30) days before"), (42, "6 weeks before"),
        (60, "\(60) days before"), (90, "\(90) days before"),
    ]

    var body: some View {
        LibrarySheetFrame(heading: existing ? "Edit date" : "New date", action: "Save date", disabled: item.title.trimmed.isEmpty) {
            item.title = item.title.trimmed
            item.notes = item.notes.trimmed
            if existing { store.board.dates[id: item.id] = item } else { store.board.dates.append(item) }
        } content: {
            VStack(spacing: 0) {
                choice("What") {
                    Picker("What", selection: $item.kind) { ForEach(KeyDate.Kind.allCases) { Label($0.name, systemImage: $0.icon).tag($0) } }
                        .accessibilityIdentifier("date.kind")
                }
                .onChange(of: item.kind) { _, kind in (item.lead, item.years) = (kind.lead, kind.years) }
            }
            TextField(item.kind.example, text: $item.title).listFieldStyle().accessibilityIdentifier("date.title")
            VStack(spacing: 0) {
                DatePicker(item.kind == .birthday ? "Birthday" : "Date", selection: $item.date, displayedComponents: .date)
                    .frame(minHeight: 48).accessibilityIdentifier("date.day")
                if item.kind == .birthday {
                    Text("With the year of birth, Huushold also knows the age.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                }
                choice("Comes round") {
                    Picker("Comes round", selection: $item.years) {
                        Text("Once").tag(0)
                        Text("Every year").tag(1)
                        ForEach([2, 3, 5, 10], id: \.self) { Text("Every \($0) years").tag($0) }
                    }.accessibilityIdentifier("date.repeat")
                }
                choice("Show on Home") {
                    Picker("Show on Home", selection: $item.lead) {
                        ForEach(Self.leads, id: \.0) { Text($0.1).tag($0.0) }
                        if !Self.leads.contains(where: { $0.0 == item.lead }) { Text("\(item.lead) days before").tag(item.lead) }
                    }.accessibilityIdentifier("date.lead")
                }
                Text(preview(at: .now))
                    .font(.nest(14)).foregroundStyle(Color.violet)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("date.preview")
            }
            TextField("Good to know, like sizes and wishes", text: $item.notes, axis: .vertical).lineLimit(2...6).listFieldStyle()
            if existing {
                if let skipped = item.skipped, skipped == item.next().map(Day.text) {
                    Button("Bring it up this time after all", systemImage: "arrow.uturn.backward") {
                        store.ahead.reopen(item.id, in: store)
                        item.skipped = nil
                    }.font(.nest(15, .medium)).foregroundStyle(Color.violet)
                }
                Button("Delete date", systemImage: "trash", role: .destructive) {
                    store.board.dates[id: item.id] = nil
                    dismiss()
                }.font(.nest(15, .medium)).foregroundStyle(.red)
            }
        }
    }

    private func preview(at now: Date) -> LocalizedStringKey {
        guard let next = item.occurrence(from: now), let start = next.suggestionStart else {
            return "Change the date to use it again"
        }
        if next.skipped { return "Not needed this time" }
        if next.isBirthday(of: store.me) { return "You won’t get a suggestion for your own birthday." }
        let day = start.formatted(.dateTime.day().month(.defaultDigits).year())
        if next.isTime(now) { return "A suggestion can appear today (from \(day))." }
        return "A suggestion can appear from \(day)."
    }

    private func choice(_ title: LocalizedStringKey, @ViewBuilder _ picker: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer()
            picker().labelsHidden().tint(Color.muted)
        }.frame(minHeight: 48)
    }
}
