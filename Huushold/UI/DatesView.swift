import SwiftUI

/// "Looking ahead" on Today: at most two things a day, each one tap away from being someone's task.
struct AheadSection: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ahead.ai") private var tailored = false
    @AppStorage("ahead.aiOffered") private var offered = false
    @AppStorage("ahead.introduced") private var introduced = false
    @State private var adding = false
    @State private var consent = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var ahead: LookingAhead { store.ahead }
    private var showsIntro: Bool { !introduced && store.board.dates.isEmpty && ahead.suggestions.isEmpty }

    var body: some View {
        // A stack even when empty, so there's something for the work below to hang on.
        VStack(alignment: .leading, spacing: 0) {
            if !ahead.suggestions.isEmpty || ahead.writing || showsIntro {
                LinkHeading(title: "Looking ahead", route: .dates, identifier: "dates.open", addLabel: "Add a date") { adding = true }
                    .padding(.bottom, 8)
                if ahead.writing && ahead.suggestions.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Seeing what’s coming…").font(.nest(15, .regular)).foregroundStyle(Color.muted)
                    }.frame(minHeight: 44)
                }
                VStack(spacing: 12) { ForEach(ahead.suggestions) { AheadCard(suggestion: $0) } }
                if ahead.suggestions.isEmpty, !ahead.writing { intro }
                if route != nil, !tailored, !offered, !ahead.suggestions.isEmpty {
                    Button("Let AI fit these to us", systemImage: "sparkles") { consent = true }
                        .font(.nest(15, .medium)).foregroundStyle(Color.violet).frame(minHeight: 44).padding(.top, 4)
                }
            }
        }
        .animation(.snappy, value: ahead.suggestions)
        .task(id: stamp) { await store.lookAhead(route: tailored ? route : nil) }
        .sheet(isPresented: $adding) { DateEditor(item: KeyDate(title: "", day: Day.text(.now)), existing: false) }
        .modifier(AheadConsent(shown: $consent, service: route?.via == LocalClaude.via ? "Claude" : "OpenAI"))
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
        var day: String, dates: [KeyDate], memories: [Memory], tasks: [NestTask], calendar: Int, chosen: Set<String>, ai: String?
    }
    private var stamp: Stamp {
        Stamp(
            day: Day.text(.now), dates: store.board.dates, memories: store.board.memories, tasks: store.board.tasks,
            calendar: CalendarFeed.shared.revision, chosen: CalendarFeed.shared.selected, ai: tailored ? route?.via : nil)
    }
}

private struct AheadConsent: ViewModifier {
    @AppStorage("ahead.ai") private var tailored = false
    @AppStorage("ahead.aiOffered") private var offered = false
    @Binding var shown: Bool
    let service: String
    func body(content: Content) -> some View {
        content.alert("Let \(service) look ahead for you?", isPresented: $shown) {
            Button("Continue") { (tailored, offered) = (true, true) }
            Button("Not now", role: .cancel) { offered = true }
        } message: {
            Text(
                "Once a day, when you open Today, Huushold sends your shared tasks, notes, routines, areas, memory and dates, and the next four months of the calendars you chose, to \(service). Private items aren’t sent. You can turn this off under Dates."
            )
        }
    }
}

private struct AheadCard: View {
    @Environment(NestStore.self) private var store
    let suggestion: AheadSuggestion

    private var people: [String] {
        if suggestion.personal { return [store.me] }
        return suggestion.owner == store.partner ? [store.partner, store.me] : [store.me, store.partner]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: suggestion.kind.icon).font(.system(size: 17)).foregroundStyle(Color.violet).frame(width: 22, height: 24)
                VStack(alignment: .leading, spacing: 6) {
                    Text(suggestion.message).font(.nest(16, .regular)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                    if !suggestion.steps.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(suggestion.steps, id: \.self) { Text("• \($0)") }
                        }.font(.nest(13, .regular)).foregroundStyle(Color.muted)
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Remind me later", systemImage: "clock") { store.ahead.postpone(suggestion) }
                    Button("Not needed this time", systemImage: "xmark") { store.ahead.decline(suggestion, in: store) }
                    if let link = suggestion.link, store.exists(link) {
                        Button(link.kind == .date ? "Edit the date" : "Open where it’s from", systemImage: "arrow.up.right") { store.open(link) }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Color.muted).frame(width: 36, height: 28, alignment: .trailing)
                        .contentShape(Rectangle())
                }.accessibilityLabel("More about \(suggestion.title)").accessibilityIdentifier("ahead.more")
            }
            if !suggestion.personal {
                Text("Who takes it?").font(.nest(14, .medium)).foregroundStyle(Color.ink).padding(.leading, 34).padding(.bottom, -4)
            }
            HStack(spacing: 8) {
                ForEach(people, id: \.self) { name in
                    Button { store.ahead.take(suggestion, owner: name, in: store) } label: {
                        HStack(spacing: 8) {
                            NestAvatar(name: name, size: 22)
                            Text(suggestion.personal ? "I’ll take it" : name).font(.nest(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                        }
                        .padding(.leading, 8).padding(.trailing, 14).frame(minHeight: 38).background(Color.field, in: Capsule())
                    }
                    .buttonStyle(.plain).accessibilityLabel(suggestion.personal ? "I’ll take it" : "\(name) takes it")
                }
                Spacer(minLength: 0)
                if !suggestion.help.isEmpty {
                    Button("Get help", systemImage: "sparkles") { store.ask(prompt: suggestion.help) }
                        .font(.nest(14, .medium)).foregroundStyle(Color.violet).frame(minHeight: 38)
                        .accessibilityHint(suggestion.help)
                }
            }.padding(.leading, 34)
        }
        .panel()
        .accessibilityElement(children: .contain).accessibilityIdentifier("ahead.card")
    }

    private var detail: String {
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let own = suggestion.personal ? "Only you see this" : ""
        return ["“\(suggestion.task)” by \(suggestion.by.formatted(day))", suggestion.origin, own].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Everything Huushold keeps an eye on, soonest first.
struct DatesView: View {
    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    @AppStorage("ahead.ai") private var tailored = false
    @State private var edited: KeyDate?
    @State private var adding = false
    @State private var consent = false

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var service: String { route?.via == LocalClaude.via ? "Claude" : "OpenAI" }

    var body: some View {
        let coming = Horizon.all(store, events: Horizon.events(store))
        let past = store.board.dates.filter { $0.next() == nil }.sorted { $0.day > $1.day }
        ScrollView {
            VStack(alignment: .leading, spacing: .sectionGap) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dates").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    Text("Huushold brings these up on Today early enough to act on, at most two a day.")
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
                                line(item.kind.icon, item.title, "Change the date to use it again", item.date)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    if route != nil {
                        Toggle("Fit suggestions to us with \(service)", isOn: Binding(get: { tailored }, set: { $0 ? (consent = true) : (tailored = false) }))
                            .tint(.violet).accessibilityIdentifier("dates.ai")
                        if tailored, let problem = store.ahead.problem {
                            Text("The last try didn’t work, so suggestions come from the dates alone. \(problem)")
                                .font(.nest(13, .regular)).foregroundStyle(Color.muted)
                        }
                    }
                    Text(
                        route == nil
                            ? "Connect OpenAI in Household settings to have suggestions fitted to you, using your notes and memory."
                            : "It uses your shared notes, memory and calendar to word suggestions, add steps and find other things worth preparing for."
                    ).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
            }.page()
        }
        .foregroundStyle(Color.ink)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $edited) { DateEditor(item: $0, existing: true) }
        .sheet(isPresented: $adding) { DateEditor(item: KeyDate(title: "", day: Day.text(.now)), existing: false) }
        .modifier(AheadConsent(shown: $consent, service: service))
        .task(id: store.focusDate) {
            guard let id = store.focusDate else { return }
            store.focusDate = nil
            edited = store.board.dates[id: id]
        }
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
            case .date: item.skipped ? "Not needed this time" : ""
            case .memory: "From a memory"
            case .event: "From your calendar"
            }
        let age = item.turns.map { "Turns \($0)" } ?? ""
        let away = AheadSuggestion.distance(Day.between(.now, item.date))
        return line(
            item.kind.icon, item.title,
            [age, away.prefix(1).uppercased() + away.dropFirst(), item.personal ? "Only you" : "", origin].filter { !$0.isEmpty }.joined(separator: " · "),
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
    private static let leads = [(7, "1 week"), (14, "2 weeks"), (21, "3 weeks"), (30, "1 month"), (42, "6 weeks"), (60, "2 months"), (90, "3 months")]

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
                    .frame(minHeight: 48)
                if item.kind == .birthday {
                    Text("With the year of birth, Huushold also knows the age.").font(.nest(13, .regular)).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                }
                choice("Comes round") {
                    Picker("Comes round", selection: $item.years) {
                        Text("Once").tag(0)
                        Text("Every year").tag(1)
                        ForEach([2, 3, 5, 10], id: \.self) { Text("Every \($0) years").tag($0) }
                    }
                }
                choice("Bring it up") {
                    Picker("Bring it up", selection: $item.lead) {
                        ForEach(Self.leads, id: \.0) { Text("\($0.1) before").tag($0.0) }
                        if !Self.leads.contains(where: { $0.0 == item.lead }) { Text("\(item.lead) days before").tag(item.lead) }
                    }
                }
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
            } else {
                Toggle("Only me", isOn: $item.personal).tint(.violet)
            }
        }
    }

    private func choice(_ title: String, @ViewBuilder _ picker: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer()
            picker().labelsHidden().tint(Color.muted)
        }.frame(minHeight: 48)
    }
}
