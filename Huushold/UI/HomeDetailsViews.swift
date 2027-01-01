import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Insurance, bills, contracts and people’s facts.
struct HomeDetailsView: View {
    private enum Part: Hashable { case money, people }
    @Environment(NestStore.self) private var store
    @State private var part = Part.money
    @State private var sheet: DetailsSheet?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("The home’s details").font(.page).tracking(-0.9).accessibilityAddTraits(.isHeader)
                    Picker("The home’s details", selection: $part) {
                        Text("Payments").tag(Part.money)
                        Text("Family").tag(Part.people)
                    }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("homefile.part")
                }
                switch part {
                case .money: AffairsPart(sheet: $sheet)
                case .people: PeoplePart(sheet: $sheet)
                }
                DetailsPermission()
            }.page()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.snow).foregroundStyle(Color.ink)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $sheet) { DetailsSheetPage(sheet: $0) }
        .task(id: store.focusAffair) {
            guard let id = store.focusAffair else { return }
            store.focusAffair = nil
            part = .money
            if let affair = store.board.affairs[id: id] { sheet = .edit(affair) }
        }
    }
}

/// What can open over the home's details.
enum DetailsSheet: Identifiable {
    case new(Affair.Group)
    case edit(Affair)
    case scan
    case person
    case fact(UUID)

    var id: String {
        switch self {
        case .new(let group): "new-\(group.rawValue)"
        case .edit(let affair): "edit-\(affair.id)"
        case .scan: "scan"
        case .person: "person"
        case .fact(let person): "fact-\(person)"
        }
    }
}

private struct DetailsSheetPage: View {
    @Environment(NestStore.self) private var store
    let sheet: DetailsSheet
    var body: some View {
        switch sheet {
        case .new(let group): AffairEditor(new: Affair(group: group, title: "", owner: store.me))
        case .edit(let affair): AffairEditor(editing: affair)
        case .scan: AffairScan()
        case .person: PersonAdder()
        case .fact(let person): FactAdder(person: person)
        }
    }
}

// MARK: Payments

private struct AffairsPart: View {
    @Environment(NestStore.self) private var store
    @Binding var sheet: DetailsSheet?

    var body: some View {
        if store.board.affairs.isEmpty { empty } else { all }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Start with one, such as the home insurance. You’ll be reminded a month before it ends.")
                .font(.nest(16, .regular)).foregroundStyle(Color.muted)
            PrimaryButton("Add the first", icon: "plus") { sheet = .new(.insurance) }.accessibilityIdentifier("homefile.first")
            scan
        }
    }

    private var all: some View {
        VStack(alignment: .leading, spacing: 24) {
            total
            scan
            soon
            ForEach(Affair.Group.allCases) { section($0) }
        }
    }

    private var total: some View {
        let month = store.board.monthlyCosts
        return VStack(alignment: .leading, spacing: 4) {
            Text("Altogether a month").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            Text(Euros.rounded(month)).font(.page).tracking(-0.9).monospacedDigit()
            Text("\(Euros.rounded(month * 12)) a year").font(.nest(15, .regular)).foregroundStyle(Color.muted)
        }
        .panel().accessibilityElement(children: .combine).accessibilityIdentifier("homefile.total")
    }

    private var scan: some View {
        Button { sheet = .scan } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.viewfinder").font(.system(size: 15, weight: .medium))
                Text("Add from a photo").font(.nest(16, .medium))
            }
        }.buttonStyle(CapsuleActionStyle(primary: false)).accessibilityIdentifier("homefile.scan")
    }

    @ViewBuilder private var soon: some View {
        let ending = store.board.affairsEndingSoon()
        if !ending.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                NestHeading("Worth a look now") { EmptyView() }
                ForEach(ending) { EndingAffairRow(affair: $0) }
            }
        }
    }

    private func section(_ group: Affair.Group) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NestHeading("\(group.name)") { EmptyView() }
            ForEach(store.board.affairs.filter { $0.group == group }) { affair in
                Button { sheet = .edit(affair) } label: {
                    RowText(title: affair.title, detail: affair.summary(), owner: affair.owner)
                }.buttonStyle(.plain).accessibilityIdentifier("homefile.thing")
            }
            AddRow("Add") { sheet = .new(group) }.accessibilityIdentifier("homefile.add.\(group.rawValue)")
        }
    }
}

/// One that ends soon, with a task to make of it.
private struct EndingAffairRow: View {
    @Environment(NestStore.self) private var store
    let affair: Affair

    var body: some View {
        let task = affair.offerTask()
        let made = task.map { store.board.tasks[id: $0.id] != nil } ?? false
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(affair.title).font(.nest(17, .regular))
                if let end = affair.next() {
                    Text(Affair.ends(in: Day.between(.now, end))).font(.nest(13, .regular)).foregroundStyle(Color.muted)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if made {
                Label("Task added", systemImage: "checkmark").font(.nest(15, .regular)).foregroundStyle(Color.muted)
            } else if let task {
                LittleButton("Make a task") { store.board.tasks[id: task.id] = task }.accessibilityIdentifier("homefile.task")
            }
        }
        .padding(.vertical, 10).frame(minHeight: 62)
        .overlay(alignment: .bottom) { Color.hairline.frame(height: 1) }
    }
}

/// Whether the AI that answers may read these.
private struct DetailsPermission: View {
    @Environment(NestStore.self) private var store
    var body: some View {
        let on = store.board.sharesDetails
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { store.board.sharesDetails }, set: { store.board.sharesDetails = $0 })) {
                Label("The AI may use these", systemImage: "sparkles").font(.nest(16, .regular))
            }
            .tint(.violet).padding(.horizontal, 16).padding(.vertical, 11)
            .background(Color.mist, in: RoundedRectangle(cornerRadius: 24))
            .accessibilityIdentifier("homefile.ai")
            Text(
                on
                    ? "When you ask something, these details can go to the AI that answers."
                    : "Both of you see these. Only the name and end day go to the AI you use, like other dates to remember. Don’t save passwords or card numbers here."
            )
            .font(.nest(13, .regular)).foregroundStyle(Color.muted).padding(.horizontal, 16)
        }
    }
}

/// What came of reading a paper, for the one checking it.
struct PaperReading {
    var affair: Affair
    /// Why it was read on this iPhone and not by the AI.
    var problem: String? = nil
}

struct AffairEditor: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var affair: Affair
    @State private var price: String
    /// As it was when the sheet opened. Nil for a new one.
    private let original: Affair?
    private let paper: PaperReading?

    init(new affair: Affair) { self.init(affair, original: nil, paper: nil) }
    init(read paper: PaperReading) { self.init(paper.affair, original: nil, paper: paper) }
    init(editing affair: Affair) {
        // The day it ends next, as on the page.
        var affair = affair
        if let next = affair.next() { affair.due = Day.text(next) }
        self.init(affair, original: affair, paper: nil)
    }
    private init(_ affair: Affair, original: Affair?, paper: PaperReading?) {
        _affair = State(initialValue: affair)
        _price = State(initialValue: Euros.plain(affair.price))
        self.original = original
        self.paper = paper
    }

    private var heading: LocalizedStringKey { original != nil ? "Edit" : paper != nil ? "Check these" : "New" }
    private var unclearPrice: Bool { !price.trimmed.isEmpty && Euros.read(price) == nil }

    var body: some View {
        LibrarySheetFrame(heading: heading, action: "Save", disabled: affair.title.trimmed.isEmpty || unclearPrice) {
            save()
        } content: {
            if let paper { PaperNote(paper: paper) }
            names
            cost
            ending
            owner
            TextField("Good to know", text: $affair.notes, axis: .vertical).lineLimit(2...6).listFieldStyle()
                .accessibilityIdentifier("affair.notes")
            if original != nil {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    store.board.removeAffair(affair.id)
                    dismiss()
                }.font(.nest(15, .medium)).foregroundStyle(.red).accessibilityIdentifier("affair.delete")
            }
        }
    }

    @ViewBuilder private var names: some View {
        HStack {
            Text("What kind")
            Spacer()
            Picker("What kind", selection: $affair.group) {
                ForEach(Affair.Group.allCases) { Label($0.name, systemImage: $0.icon).tag($0) }
            }.labelsHidden().tint(Color.muted).accessibilityIdentifier("affair.group")
        }.frame(minHeight: 48)
        TextField(affair.group.example, text: $affair.title).listFieldStyle().accessibilityIdentifier("affair.title")
        TextField("Which company?", text: $affair.company).listFieldStyle().accessibilityIdentifier("affair.company")
    }

    private var cost: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Price in euros", text: $price).keyboardType(.decimalPad).listFieldStyle().accessibilityIdentifier("affair.price")
            if unclearPrice {
                Text("Write the price in numbers, such as 264,50.").font(.nest(14, .regular)).foregroundStyle(Color.violet)
            }
            Picker("Price in euros", selection: $affair.yearly) {
                Text("A month").tag(false)
                Text("A year").tag(true)
            }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("affair.per")
        }
    }

    private var ending: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Ends or renews on a day", isOn: Binding(get: { affair.due != nil }, set: { affair.due = $0 ? Self.inTwoMonths() : nil }))
                .frame(minHeight: 40).accessibilityIdentifier("affair.renews")
            if let due = affair.due {
                DatePicker(
                    "Day", selection: Binding(get: { Day.date(due) ?? .now }, set: { affair.due = Day.text($0) }), displayedComponents: .date
                ).frame(minHeight: 48).accessibilityIdentifier("affair.due")
                Text("Comes up on Home a month before.").font(.nest(14)).foregroundStyle(Color.violet)
            }
            Toggle("Paid automatically", isOn: $affair.auto).frame(minHeight: 40).accessibilityIdentifier("affair.auto")
        }
    }

    private var owner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Who looks after it?").font(.nest(13, .regular)).foregroundStyle(Color.muted)
            Picker("Who looks after it?", selection: $affair.owner) {
                Text(store.me).tag(store.me)
                Text(store.partner).tag(store.partner)
            }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("affair.owner")
        }
    }

    private static func inTwoMonths() -> String { Day.text(Day.calendar.date(byAdding: .day, value: 60, to: .now) ?? .now) }

    private func save() {
        var edited = affair
        edited.title = edited.title.trimmed
        edited.company = edited.company.trimmed
        edited.notes = edited.notes.trimmed
        // An untouched price keeps its exact value.
        if price != Euros.plain(affair.price) { edited.price = Euros.read(price) }
        store.board.save(edited, from: original)
    }
}

private struct PaperNote: View {
    let paper: PaperReading
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "doc.viewfinder").font(.system(size: 18)).foregroundStyle(Color.violet).frame(width: 22)
            VStack(alignment: .leading, spacing: 6) {
                Text("Filled in from the paper. Nothing is saved yet.")
                let missing = paper.affair.missing
                if !missing.isEmpty { Text("Not on the paper: \(missing.formatted(.list(type: .and))).") }
                if let problem = paper.problem { Text(problem).foregroundStyle(Color.muted) }
            }
            .font(.nest(15, .regular)).fixedSize(horizontal: false, vertical: true)
        }.panel().accessibilityIdentifier("affair.read")
    }
}

// MARK: From a photo

/// A photo, a scan or a PDF of a paper fills the details in. Nothing is saved before it has been checked, and the paper isn't kept.
struct AffairScan: View {
    private enum Stage {
        case pick, reading, failed
        case check(PaperReading)
        case write
    }
    private enum Way { case camera, photos, file }

    @Environment(NestStore.self) private var store
    @Environment(OpenAIKey.self) private var apiKey
    @Environment(ChatGPTAccount.self) private var account
    @AppStorage("ask.source") private var source = "local"
    /// The AI may already be used with everything, or for papers alone.
    @AppStorage("ask.agentAgreed") private var agreed = false
    @AppStorage("details.papersAgreed") private var papersAgreed = false
    @AppStorage("details.papersHome") private var papersHome = false
    @State private var stage = Stage.pick
    @State private var asking: Way?
    @State private var consent = false
    /// Said no to the AI this time.
    @State private var onDevice = false
    @State private var scanning = false
    @State private var choosing = false
    @State private var importing = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var work: Task<Void, Never>?

    private var route: OpenAIRoute? { OpenAIRoute.current(key: apiKey, account: account, source: source) }
    private var service: String { route?.service ?? "OpenAI" }
    private var usingHome: Bool { route?.atHome == true }
    /// Each company is allowed by itself.
    private var allowed: Bool { usingHome ? HomeClaude.shared.agreed || papersHome : agreed || papersAgreed }

    var body: some View {
        switch stage {
        case .check(let paper): AffairEditor(read: paper)
        case .write: AffairEditor(new: Affair(group: .contract, title: "", owner: store.me))
        case .pick, .reading, .failed: page
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SheetTop(title: "From a photo")
                switch stage {
                case .reading: reading
                case .failed: failed
                default: pick
                }
            }.page()
        }
        .padding(.top, 16).background(Color.snow).foregroundStyle(Color.ink)
        .alert("Let \(service) read this?", isPresented: $consent) {
            Button("Continue") {
                if usingHome { papersHome = true } else { papersAgreed = true }
                proceed()
            }
            Button("Only on this iPhone", role: .cancel) {
                onDevice = true
                proceed()
            }
        } message: {
            Text("Huushold sends the paper to \(service), which fills in the details. Nothing else from your home goes with it. Cover your personal identity code and account numbers first.")
        }
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { pages in
                scanning = false
                read(pages.compactMap { $0.jpegData(compressionQuality: 0.9) })
            }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $choosing, selection: $picked, maxSelectionCount: AffairPaper.maxPages, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            load(items)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { load(url) } else { stage = .failed }
        }
        .onDisappear { work?.cancel() }
    }

    // MARK: Parts

    @ViewBuilder private var pick: some View {
        PaperSketch()
        Text("Photograph a bill, a policy or a contract. Huushold fills in the details and you check them.")
            .font(.nest(16, .regular)).foregroundStyle(Color.muted)
        ways(camera: "Take a photo")
        Text(
            route == nil || onDevice
                ? "The text is read on this iPhone, and the photo isn’t kept. Cover your personal identity code and account numbers."
                : "The photo goes to the AI you use. Huushold doesn’t keep it. Cover your personal identity code and account numbers."
        )
        .font(.nest(13, .regular)).foregroundStyle(Color.muted)
    }

    @ViewBuilder private var reading: some View {
        PaperSketch()
        HStack(spacing: 10) {
            ProgressView()
            Text("Reading the details…").font(.nest(16, .regular)).foregroundStyle(Color.muted)
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var failed: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("The text wasn’t clear enough").font(.nest(17, .regular))
            Text("Put the paper on a table in good light and fit all of it in the picture.").font(.nest(15, .regular)).foregroundStyle(Color.muted)
        }.panel().accessibilityIdentifier("scan.failed")
        ways(camera: "Take a new photo")
        Button { stage = .write } label: {
            Text("Fill it in yourself").font(.nest(16, .medium)).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("scan.write")
    }

    private func ways(camera: LocalizedStringKey) -> some View {
        VStack(spacing: 6) {
            if VNDocumentCameraViewController.isSupported {
                PrimaryButton(camera, icon: "doc.viewfinder") { start(.camera) }.accessibilityIdentifier("scan.photo")
            }
            Menu {
                Button("Photos", systemImage: "photo.on.rectangle") { start(.photos) }
                Button("PDF file", systemImage: "doc.plaintext") { start(.file) }
            } label: {
                Text("Choose a photo or PDF").font(.nest(16, .medium)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 52).background(Color.field, in: Capsule())
            }.accessibilityIdentifier("scan.file")
        }
    }

    // MARK: Steps

    private func start(_ way: Way) {
        asking = way
        if route != nil, !allowed, !onDevice { consent = true } else { proceed() }
    }

    private func proceed() {
        switch asking {
        case .camera: scanning = true
        case .photos: choosing = true
        case .file: importing = true
        case nil: break
        }
        asking = nil
    }

    private func load(_ items: [PhotosPickerItem]) {
        stage = .reading
        work = Task {
            var photos: [Data] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) { photos.append(data) }
            }
            await fill(AffairPaper(pages: photos))
        }
    }

    private func load(_ url: URL) {
        stage = .reading
        work = Task {
            let paper = await Task.detached { AffairPaper.pdf(at: url) }.value
            await fill(paper ?? AffairPaper())
        }
    }

    private func read(_ photos: [Data]) {
        // Closed without a photo.
        guard !photos.isEmpty else { return }
        stage = .reading
        work = Task { await fill(AffairPaper(pages: photos)) }
    }

    /// Reads the text on this iPhone first. The connected AI then gets that and the photos, unless they show an identity code or an account number.
    private func fill(_ paper: AffairPaper) async {
        var found = paper.text
        if found.isEmpty { found = await SharedFinder.read(paper.pages) }
        let text = PrivateNumbers.drop(from: found)
        var problem: String?
        guard !Task.isCancelled else { return }
        if let route, allowed, !onDevice, !(text.trimmed.isEmpty && paper.pages.isEmpty) {
            let pages = PrivateNumbers.found(in: found) ? [] : paper.pages
            let photos = await Task.detached { pages.compactMap(AskRunner.prepare) }.value
            do {
                let affair = try await AffairReader.affair(text: text, photos: photos, owner: store.me, route: route)
                guard !Task.isCancelled else { return }
                stage = .check(PaperReading(affair: affair))
                return
            } catch is AffairReader.Unclear {
                // What this iPhone finds may still do.
            } catch {
                problem = String(localized: "\(error.localizedDescription) This was read on your iPhone instead.")
            }
        }
        guard !Task.isCancelled else { return }
        if let affair = AffairFinder.affair(in: text, owner: store.me) {
            stage = .check(PaperReading(affair: affair, problem: problem))
        } else {
            stage = .failed
        }
    }
}

/// A paper as an example of what to photograph.
private struct PaperSketch: View {
    var body: some View {
        let calendar = Day.calendar
        let style = Date.FormatStyle.dateTime.day().month(.defaultDigits).year()
        let start = calendar.date(byAdding: .day, value: -291, to: .now) ?? .now
        let end = calendar.date(byAdding: .day, value: 74, to: .now) ?? .now
        VStack(alignment: .leading, spacing: 13) {
            Text("Electricity contract").font(.nest(14, .bold))
            line(85)
            line(154)
            line(123)
            Text(verbatim: "\(start.formatted(style)) – \(end.formatted(style))").font(.nest(12, .regular))
            line(108)
            line(62)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.paper).padding(.horizontal, 18).padding(.vertical, 22)
        .frame(width: 190, height: 240, alignment: .topLeading)
        .background(Color.ink, in: RoundedRectangle(cornerRadius: 6)).rotationEffect(.degrees(-2))
        .frame(maxWidth: .infinity).dynamicTypeSize(.large).accessibilityHidden(true)
    }

    private func line(_ width: CGFloat) -> some View {
        Capsule().fill(Color.paper.opacity(0.18)).frame(width: width, height: 6)
    }
}

// MARK: People

private struct PeoplePart: View {
    @Environment(NestStore.self) private var store
    @Binding var sheet: DetailsSheet?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if store.board.people.isEmpty {
                Text("Birthdays, allergies, passports and sizes, where both of you find them.")
                    .font(.nest(16, .regular)).foregroundStyle(Color.muted)
                PrimaryButton("Add a person", icon: "plus") { sheet = .person }.accessibilityIdentifier("person.add")
            } else {
                ForEach(store.board.people) { PersonFacts(person: $0, sheet: $sheet) }
                AddRow("Add a person") { sheet = .person }.accessibilityIdentifier("person.add")
            }
            Text("To be reminded of a birthday or a passport in good time, add it to Dates to remember.")
                .font(.nest(13, .regular)).foregroundStyle(Color.muted)
        }
    }
}

private struct PersonFacts: View {
    @Environment(NestStore.self) private var store
    let person: Person
    @Binding var sheet: DetailsSheet?
    @State private var removing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(person.name).font(.heading).tracking(-0.3).accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Button("Delete the details of \(person.name)", systemImage: "trash", role: .destructive) { removing = true }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Color.muted)
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }.accessibilityLabel("Options for \(person.name)").accessibilityIdentifier("person.more")
            }
            ForEach(person.facts) { fact in
                FactRow(person: person.id, fact: fact)
                    .swipeToDelete(fact.id) { store.board.people[id: person.id]?.facts[id: fact.id] = nil }
                Color.hairline.frame(height: 1)
            }
            AddRow("Add a detail") { sheet = .fact(person.id) }.accessibilityIdentifier("fact.add")
        }
        .confirmationDialog("Delete the details of \(person.name)?", isPresented: $removing, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { store.board.people[id: person.id] = nil }
        }
    }
}

/// A fact's name, and its value to write in place. It's saved when the keyboard leaves, as one change.
private struct FactRow: View {
    @Environment(NestStore.self) private var store
    let person: UUID
    let fact: Person.Fact
    @State private var text: String
    /// What the value was when `text` was last taken from it or saved.
    @State private var known: String
    @FocusState private var focused: Bool

    init(person: UUID, fact: Person.Fact) {
        self.person = person
        self.fact = fact
        _text = State(initialValue: fact.value)
        _known = State(initialValue: fact.value)
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(fact.name).font(.nest(16, .regular)).frame(maxWidth: .infinity, alignment: .leading)
            TextField("Add", text: $text).font(.nest(16, .regular)).foregroundStyle(Color.muted).multilineTextAlignment(.trailing)
                .focused($focused).submitLabel(.done).onSubmit { save() }
                .frame(maxWidth: 190).accessibilityLabel(fact.name).accessibilityIdentifier("fact.value")
        }
        .frame(minHeight: 52).contentShape(Rectangle()).onTapGesture { focused = true }
        .onChange(of: focused) { if !focused { save() } }
        .onChange(of: fact.value) { if !focused { save() } }
        .onDisappear { save() }
    }

    private func save() {
        guard let current = store.board.people[id: person]?.facts[id: fact.id]?.value else { return }
        let written = text.trimmed
        // Only what was written here is saved. Otherwise the other one's words show.
        let value = written == known ? current : written
        if value != current { store.board.people[id: person]?.facts[id: fact.id]?.value = value }
        text = value
        known = value
    }
}

private struct PersonAdder: View {
    @Environment(NestStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var child = true

    var body: some View {
        let members = store.board.membersWithoutFacts
        LibrarySheetFrame(heading: "Add a person", action: "Add", icon: "plus", disabled: name.trimmed.isEmpty) {
            store.board.people.append(.new(name.trimmed, child: child))
        } content: {
            if !members.isEmpty {
                HStack(spacing: 8) {
                    ForEach(members, id: \.self) { member in
                        Button {
                            store.board.people.append(.new(member, child: false))
                            dismiss()
                        } label: {
                            HStack(spacing: 8) {
                                NestAvatar(name: member, size: 22)
                                Text(member).font(.nest(14, .medium)).lineLimit(1)
                            }
                            .padding(.leading, 8).padding(.trailing, 14).frame(minHeight: 38).background(Color.field, in: Capsule())
                        }.buttonStyle(.plain).accessibilityIdentifier("person.member")
                    }
                }
            }
            TextField("Name", text: $name).listFieldStyle().accessibilityIdentifier("person.name")
            Picker("Child or adult", selection: $child) {
                Text("A child").tag(true)
                Text("An adult").tag(false)
            }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("person.kind")
        }.presentationDetents([.medium, .large])
    }
}

private struct FactAdder: View {
    @Environment(NestStore.self) private var store
    let person: UUID
    @State private var name = ""
    @State private var value = ""

    var body: some View {
        LibrarySheetFrame(heading: "Add a detail", action: "Add", icon: "plus", disabled: name.trimmed.isEmpty) {
            store.board.people[id: person]?.facts.append(Person.Fact(name: name.trimmed, value: value.trimmed))
        } content: {
            TextField("What, like shoe size", text: $name).listFieldStyle().accessibilityIdentifier("fact.name")
            TextField("Detail", text: $value).listFieldStyle().accessibilityIdentifier("fact.new")
        }.presentationDetents([.medium, .large])
    }
}
