import CloudKit
import Observation
import UIKit

enum Tab: String, CaseIterable {
    case home = "Home"
    case lists = "Notes"
    case household = "Household"
    case ask = "Ask"
    var name: String {
        switch self {
        case .home: String(localized: "Home")
        case .lists: String(localized: "Notes")
        case .household: String(localized: "Household")
        case .ask: String(localized: "Ask")
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"
        case .lists: "note.text"
        case .household: "person.2"
        case .ask: "bubble.left"
        }
    }
}

enum Route: Hashable {
    case list(UUID)
    case task(UUID)
    case memory, tasks, dates, archive
    case event(DayEvent)
    case calendar
    case duties, duty(UUID)
    case letters, letter(UUID)
    case plan, laundry, weeks, homeDetails, members, display, homeAI
}

/// A view over the whole screen, tab bar included.
enum FullScreen: Hashable, Identifiable {
    /// Speaking everything out, hands free.
    case dump
    case briefing(Briefing)
    /// The week that started on this Monday, as in `Day.text`.
    case week(String)
    /// What the phone on the wall shows.
    case display
    var id: Self { self }
}

enum Briefing: String, Hashable, CaseIterable { case morning, evening }

struct ChatContext: Identifiable {
    var id = UUID()
    var list: UUID?
    var task: UUID?
    /// A general chat of its own, beside the first one.
    var topic: UUID?
    var prompt: String = ""
}

struct RemovedNote: Identifiable {
    let id = UUID()
    var note: NestList
    var deleted: Bool
    var index = 0
    /// The notes linked to it, as they were.
    var linked: [NestList] = []
}

struct RemovedTask: Identifiable {
    let id = UUID()
    var task: NestTask
    var index: Int
}

@MainActor @Observable
final class NestStore: CloudReplica {
    static let shared = NestStore()
    let cloud = CloudService()
    var tab = Tab.home
    var path: [Route] = []
    var chat: ChatContext?
    /// Unsent text and attachments stay in memory for this household only.
    private(set) var chatDrafts = ChatDrafts()
    var showSettings = false
    /// A note just started. It joins the board once something is written in it.
    var newNote: NestList?
    /// A message just started, the same way.
    var newLetter: Letter?
    /// The note just archived or deleted, for Undo.
    private(set) var removedNote: RemovedNote?
    /// The task just deleted, for Undo.
    private(set) var removedTask: RemovedTask?
    var showCapture = false
    var showWeekly = false
    /// What's heavy this week, and what the other one could take.
    var showWeekHelp = false
    var full: FullScreen?
    /// The task just finished here, for Undo.
    private(set) var finished: NestTask?
    var message: String?
    /// A short, dismissible note, for example when both partners changed the same thing.
    var notice: String?
    var incoming: CKShare.Metadata?
    /// An invitation opened to make this phone the home's display.
    var displayInvitation: CKShare.Metadata?
    var showConnection = false
    /// Shared from other apps and not reviewed yet.
    private(set) var shared: [SharedItem] = []
    /// The shared thing on screen.
    var reviewing: SharedItem?
    /// Suggestions already made for them, kept while the app runs.
    @ObservationIgnored var suggested: [UUID: (drafts: [SharedDraft], via: String)] = [:]
    /// The same for what came of emptying the head.
    @ObservationIgnored var sorted: [UUID: [DumpItem]] = [:]
    /// A locked recording on its way to `DumpView`.
    @ObservationIgnored var dictated: Dictated?
    /// What was said earlier, on its way there from Home.
    @ObservationIgnored var emptied: SharedItem?
    /// What was just saved from emptying the head, for Undo.
    var savedDump: SavedDump?
    @ObservationIgnored let inbox: SharedInbox?
    /// Set when the chat opens a routine or memory; the screen showing it picks it up.
    var focusRoutine: UUID?
    var focusMemory: UUID?
    var focusDate: UUID?
    var focusAffair: UUID?
    @ObservationIgnored let ahead: LookingAhead
    @ObservationIgnored let helping: Helping
    private(set) var demo = false
    private(set) var started = false {
        didSet {
            guard started != oldValue else { return }
            if !started { chatDrafts = ChatDrafts() }
            Reminders.shared.update(self)
            WidgetFeed.update(self)
        }
    }
    private(set) var syncing = false
    /// This phone is the home's display rather than either one's own. It gets no reminders and no tasks.
    var isDisplay = false {
        didSet {
            if !ephemeral { UserDefaults.standard.set(isDisplay, forKey: "home.display") }
            Reminders.shared.update(self)
            WidgetFeed.update(self)
        }
    }
    private(set) var syncEnabled = false
    /// When this phone last had everything from iCloud. The display says how old its day is.
    private(set) var synced = UserDefaults.standard.object(forKey: "home.synced") as? Date
    private(set) var loadError: String?
    var me: String { cloud.isParticipant ? board.household.second : board.household.first }
    var partner: String { cloud.isParticipant ? board.household.first : board.household.second }
    /// Set while the AI changes the board, so History shows who made the change.
    var actor: String?
    var board = Board() {
        didSet {
            if board.household.first != oldValue.household.first || board.household.second != oldValue.household.second {
                chatDrafts = ChatDrafts()
            }
            if !restoring && board != oldValue { save() }
            // Also for changes from iCloud, so a task the partner adds or finishes counts.
            if board.tasks != oldValue.tasks || board.household != oldValue.household || board.routines != oldValue.routines
                || board.laundry != oldValue.laundry
            { Reminders.shared.update(self) }
            if started && board != oldValue { WidgetFeed.update(self) }
        }
    }

    @ObservationIgnored private var disk: LocalStore?
    @ObservationIgnored private var rows: [SyncRow] = []
    @ObservationIgnored private var restoring = false
    /// Undo for calendar events. Replaced in tests.
    @ObservationIgnored var removeEvent: (String) -> Bool = { CalendarFeed.shared.remove(eventID: $0) }
    let ephemeral: Bool

    init(ephemeral: Bool = ProcessInfo.processInfo.arguments.contains("-uitest")) {
        self.ephemeral = ephemeral
        isDisplay = !ephemeral && UserDefaults.standard.bool(forKey: "home.display")
        inbox = ephemeral
            ? SharedInbox(folder: FileManager.default.temporaryDirectory.appending(path: "Shared-\(UUID())")) : SharedInbox.shared
        ahead = LookingAhead(file: ephemeral ? nil : .applicationSupportDirectory.appending(path: "LookingAhead.json"))
        helping = Helping(defaults: ephemeral ? nil : UserDefaults.standard)
        if !ephemeral { Self.removeOldRecoveryCopies() }
        do {
            let storage = try LocalStore(memoryOnly: ephemeral)
            disk = storage
            rows = try storage.read()
            if !ephemeral && cloud.isJoining {
                // A restart may fall between accepting the invitation and replacing the
                // previous household, or midway through downloading the new one.
                beginImport()
                syncEnabled = true
            } else if !rows.isEmpty && !hasHousehold {
                syncEnabled = !ephemeral && UserDefaults.standard.bool(forKey: "syncEnabled")
            } else if !rows.isEmpty {
                restoring = true
                board = try BoardCodec.decode(rows)
                restoring = false
                demo = !ephemeral && UserDefaults.standard.bool(forKey: "exampleBoard")
                started = true
                syncEnabled =
                    !demo && !ephemeral && UserDefaults.standard.bool(forKey: "syncEnabled")
            } else if ephemeral {
                start(.example(), demo: true)
                #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-uitestClash") { simulateClash() }
                    if ProcessInfo.processInfo.arguments.contains("-uitestActions") { simulateActions() }
                    if ProcessInfo.processInfo.arguments.contains("-uitestFinds") { simulateFinds() }
                    if ProcessInfo.processInfo.arguments.contains("-uitestShared") { simulateShared() }
                    if ProcessInfo.processInfo.arguments.contains("-uitestDusty") {
                        for index in board.routines.indices { board.routines[index].lastDone = nil }
                    }
                #endif
            }
        } catch {
            loadError =
                String(localized: "Huushold couldn’t open the local household. Your stored data hasn’t been replaced. \(error.localizedDescription)")
        }
    }

    /// Recovery copies written before joining a household are kept for 30 days.
    private static func removeOldRecoveryCopies() {
        let folder = URL.applicationSupportDirectory
        guard
            let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.creationDateKey])
        else { return }
        let limit = Date().addingTimeInterval(-30 * 24 * 3600)
        for file in files where file.lastPathComponent.hasPrefix("Household-before-join-") {
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if created < limit { try? FileManager.default.removeItem(at: file) }
        }
    }

    func start(_ newBoard: Board, demo: Bool) {
        guard !started, !syncing, let disk else { return }
        do {
            let initial = try BoardCodec.encode(newBoard, previous: rows.filter { !$0.isHousehold })
            try disk.commit(initial)
            self.demo = demo
            if !ephemeral { UserDefaults.standard.set(demo, forKey: "exampleBoard") }
            replace(with: newBoard, rows: initial)
            started = true
            showConnection = !demo
        } catch { message = error.localizedDescription }
    }

    func restore() async {
        guard !started, !syncing, !ephemeral, cloud.isConfigured else { return }
        // Download everything from the start: earlier downloads may have been discarded.
        cloud.stop(forget: true)
        syncEnabled = true
        let ok = await refresh()
        if ok, hasHousehold, let household = try? BoardCodec.decode(rows) {
            replace(with: household, rows: rows)
            started = true
            UserDefaults.standard.set(false, forKey: "exampleBoard")
            setCloud(true)
        } else {
            syncEnabled = false
            cloud.stop(forget: true)
            if ok {
                message =
                    String(localized: "No household was found in this iCloud account. Create one here or open your partner’s invitation.")
            }
        }
    }

    private var hasHousehold: Bool { rows.contains { $0.id == "home-settings" && $0.payload != nil } }

    func leaveDemo() {
        guard demo, !syncing, let disk else { return }
        do {
            let kept = rows.filter { !$0.isHousehold }
            try disk.commit(kept)
            rows = kept
            started = false
            demo = false
            path = []
            tab = .home
            showSettings = false
            if !ephemeral { UserDefaults.standard.removeObject(forKey: "exampleBoard") }
        } catch { message = error.localizedDescription }
    }

    private func replace(with value: Board, rows: [SyncRow]) {
        restoring = true
        self.rows = rows
        board = value
        restoring = false
    }

    private func save() {
        guard let disk, started else { return }
        do {
            var updated = try BoardCodec.encode(board, previous: rows)
            // Record who changed what. History entries are records too, so encode again.
            let history = History.record(from: rows, to: updated, board: board, author: actor ?? me)
            if history != board.history {
                restoring = true
                board.history = history
                restoring = false
                updated = try BoardCodec.encode(board, previous: rows)
            }
            try disk.commit(updated)
            let before = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            rows = updated
            if syncEnabled { cloud.queue(updated.filter { before[$0.id] != $0 }) }
        } catch {
            if let previous = try? BoardCodec.decode(rows) { replace(with: previous, rows: rows) }
            message = String(localized: "Couldn’t save this change. \(error.localizedDescription)")
        }
    }

    func ask(list: UUID? = nil, task: UUID? = nil, prompt: String = "") {
        chat = ChatContext(list: list, task: task, prompt: prompt)
    }

    /// Open an empty note, ready for its title.
    func startNote(pinned: Bool = false) {
        let note = NestList(title: "", pinned: pinned)
        newNote = note
        path.append(.list(note.id))
    }

    func archive(_ id: UUID) {
        guard let note = board.lists[id: id], note.archived == nil else { return }
        board.lists[id: id]?.archived = .now
        offerUndo(RemovedNote(note: note, deleted: false))
    }

    func unarchive(_ id: UUID) {
        board.lists[id: id]?.archived = nil
        removedNote = nil
    }

    /// Linked notes stay, without their link.
    func deleteNote(_ id: UUID) {
        guard let index = board.lists.firstIndex(where: { $0.id == id }) else { return }
        var lists = board.lists
        let note = lists.remove(at: index)
        let linked = lists.filter { $0.linkedID == id }
        for index in lists.indices where lists[index].linkedID == id {
            lists[index].linkedID = nil
            for row in lists[index].items.indices { lists[index].items[row].linkedItemID = nil }
        }
        board.lists = lists
        offerUndo(RemovedNote(note: note, deleted: true, index: index, linked: linked))
    }

    /// Brings back the note just archived or deleted, with its links. Other changes made since stay.
    func undoRemovedNote() {
        guard let last = removedNote else { return }
        removedNote = nil
        guard last.deleted else {
            board.lists[id: last.note.id]?.archived = nil
            return
        }
        guard board.lists[id: last.note.id] == nil else { return }
        var lists = board.lists
        lists.insert(last.note, at: min(last.index, lists.count))
        for old in last.linked {
            guard var now = lists[id: old.id], now.linkedID == nil else { continue }
            now.linkedID = old.linkedID
            for row in now.items.indices { now.items[row].linkedItemID = old.items[id: now.items[row].id]?.linkedItemID }
            lists[id: old.id] = now
        }
        board.lists = lists
    }

    /// For a few seconds, whichever page is open.
    private func offerUndo(_ removed: RemovedNote) {
        removedNote = removed
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.removedNote?.id == removed.id { self?.removedNote = nil }
        }
    }

    func deleteTask(_ id: UUID) {
        guard let index = board.tasks.firstIndex(where: { $0.id == id }) else { return }
        let removed = RemovedTask(task: board.tasks[index], index: index)
        board.tasks.remove(at: index)
        removedTask = removed
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.removedTask?.id == removed.id { self?.removedTask = nil }
        }
    }

    /// Brings back the task just deleted. Other changes made since stay.
    func undoRemovedTask() {
        guard let last = removedTask else { return }
        removedTask = nil
        guard board.tasks[id: last.task.id] == nil else { return }
        board.tasks.insert(last.task, at: min(last.index, board.tasks.count))
    }

    /// The Ask page in the tab bar. `ask` opens a chat about something over the page it's on.
    func showAsk() {
        path = []
        tab = .ask
    }

    /// `quietly` leaves out the Undo bar, for a task finished outside the app. Without a name, this person did it.
    func complete(_ task: NestTask, by name: String? = nil, at date: Date = .now, quietly: Bool = false) {
        guard var current = board.tasks[id: task.id], current.completed == nil else { return }
        current.finish(by: name ?? me, at: date)
        // Together, so it's saved and undone as one change.
        var tasks = board.tasks
        tasks[id: task.id] = current
        if let next = current.next(after: date), tasks[id: next.id] == nil { tasks.append(next) }
        board.tasks = tasks
        guard !quietly else { return }
        finished = task
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.finished?.id == task.id { self?.finished = nil }
        }
    }

    /// Reopen a task and untick the steps that completing it ticked. Works on the
    /// current version of the task, so a partner's later edits are kept.
    /// Put back the version from before a change (or remove an addition).
    func restore(_ entry: HistoryEntry) {
        var next = board
        if History.restore(entry, in: &next) {
            board = next
        } else {
            message = String(localized: "This version can’t be restored.")
        }
    }

    /// Whether a change in the chat still has something to open.
    func exists(_ link: AgentLog.Link) -> Bool {
        switch link.kind {
        case .task: board.tasks[id: link.id] != nil
        case .list: board.lists[id: link.id] != nil
        case .memory: board.memories[id: link.id] != nil
        case .routine: board.routines[id: link.id] != nil
        case .area: false
        case .date: board.dates[id: link.id] != nil
        case .duty: board.duties[id: link.id] != nil
        case .letter: board.letters[id: link.id] != nil
        case .affair: board.affairs[id: link.id] != nil
        case .person: board.people[id: link.id] != nil
        case .weekNote: board.weekNotes[id: link.id] != nil
        case .laundry: board.laundry != nil
        }
    }

    /// A reply can describe an event even when it isn't on this phone's selected calendars.
    func current(_ event: DayEvent) -> DayEvent? {
        CalendarFeed.shared.occurrence(matching: event, members: [me, partner], sample: demo)
    }

    /// Close what's on top, then show the item.
    func open(_ link: AgentLog.Link) {
        guard exists(link) else { return }
        show { self.showPage(link) }
    }

    func open(_ event: DayEvent) {
        show { self.path = [.event(event)] }
    }

    /// Work out what's worth bringing up today. With a route, the AI fits it to the household once a day,
    /// and again when the app is `opened` with new tasks.
    func lookAhead(route: OpenAIRoute?, opened: Bool = false) async {
        // On its own, so a change on Home while the AI is reading doesn't cut it off.
        await Task {
            var write: ((AheadInput) async throws -> AheadAnswer)? = route.map { route in
                { input in try await AheadWriter.write(input, store: self, route: route) }
            }
            #if DEBUG
                if ephemeral, ProcessInfo.processInfo.arguments.contains("-uitestIdeas") { write = sampleIdeas }
            #endif
            await ahead.update(self, opened: opened, write: write)
        }.value
    }

    /// Look for things shared since. A new one opens by itself, unless something else is open.
    func checkShared() {
        guard started, !isDisplay, let inbox else { return }
        shared = inbox.items()
        // Saved as notes in the share sheet, so there's nothing to review.
        let notes = shared.filter { $0.note == true }.compactMap { saveNote($0) }
        guard reviewing == nil, chat == nil,
            !showCapture, !showSettings, !showWeekly, !showConnection, !showWeekHelp, full == nil
        else { return }
        if let new = shared.first(where: { !$0.seen }) { review(new) } else if let note = notes.last { open(note) }
    }

    /// Keep something shared as a note. The note has the shared item's ID, so it can't be saved twice.
    @discardableResult func saveNote(_ item: SharedItem) -> AgentLog.Link? {
        guard item.personal != true else { return nil }
        if board.lists[id: item.id] == nil { board.lists.insert(ListPlanning.note(from: item), at: 0) }
        finishShared(item)
        return AgentLog.Link(kind: .list, id: item.id)
    }

    /// A tap on the notification of something shared.
    func openShared(_ id: UUID) {
        guard started, let inbox else { return }
        shared = inbox.items()
        guard let item = shared.first(where: { $0.id == id }), reviewing?.id != id else { return }
        show { self.review(item) }
    }

    /// What was said goes to the connected AI, or becomes suggestions to approve without one. Closed before it’s dealt with, it waits on Home like anything shared.
    func review(spoken text: String) {
        let item = SharedItem(text: text, spoken: true)
        try? inbox?.add(item)
        shared = inbox?.items() ?? []
        review(item)
    }

    /// Said on the watch, but the AI couldn't deal with it. It waits like anything shared.
    func keepSpoken(_ item: SharedItem) {
        try? inbox?.add(item)
        shared = inbox?.items() ?? []
    }

    /// Taken back from Home, to try it again from the watch.
    func forgetShared(_ id: UUID) {
        if reviewing?.id == id { reviewing = nil }
        inbox?.remove(id)
        shared.removeAll { $0.id == id }
    }

    /// Emptying the head saves as it goes, so nothing said is lost. Left unsorted, it waits on Home.
    func keep(_ item: SharedItem) {
        var item = item
        item.seen = true
        do {
            try inbox?.keep(item)
            shared = inbox?.items() ?? []
        } catch {
            message = String(localized: "This couldn’t be saved. \(error.localizedDescription)")
        }
    }

    private func review(_ item: SharedItem) {
        inbox?.markSeen(item)
        openWaiting(item)
    }

    /// Something that waits on Home.
    func openWaiting(_ item: SharedItem) {
        guard item.dump == true else {
            reviewing = item
            return
        }
        emptied = item
        full = .dump
    }

    /// Added or discarded: it leaves this iPhone.
    func finishShared(_ item: SharedItem) {
        inbox?.remove(item.id)
        suggested[item.id] = nil
        sorted[item.id] = nil
        shared.removeAll { $0.id == item.id }
    }

    /// A tap on a widget.
    func open(_ url: URL) {
        guard started else { return }
        if case .record(let link) = ReplyLink(url) {
            open(link)
        } else if url == WidgetBoard.todayURL {
            show {
                self.path = []
                self.tab = .home
            }
        } else if url == WidgetBoard.calendarURL {
            open(Route.calendar)
        }
    }

    /// Close what's on top, then open a page from Household, or a view over the whole screen.
    func open(_ route: Route) { show { self.path = [route] } }
    func open(_ view: FullScreen) { show { self.full = view } }

    private func show(_ page: @escaping @MainActor () -> Void) {
        chat = nil
        showCapture = false
        showSettings = false
        showWeekly = false
        showWeekHelp = false
        full = nil
        reviewing = nil
        Task {
            // Let the sheet finish closing before showing another one.
            try? await Task.sleep(for: .milliseconds(450))
            page()
        }
    }

    private func showPage(_ link: AgentLog.Link) {
            switch link.kind {
            case .task: path = [.task(link.id)]
            case .list: path = [.list(link.id)]
            case .memory:
                focusMemory = link.id
                tab = .household
                path = [.memory]
            case .date:
                focusDate = link.id
                path = [.dates]
            case .routine:
                path = []
                tab = .household
                focusRoutine = link.id
            case .duty: path = [.duties, .duty(link.id)]
            case .letter: path = [.letters, .letter(link.id)]
            case .affair:
                focusAffair = link.id
                path = [.homeDetails]
            case .person: path = [.homeDetails]
            case .laundry: path = [.laundry]
            case .weekNote: showWeekHelp = true
            case .area: break
            }
    }

    /// Undo everything one AI reply changed. Records edited again since are kept.
    func undoActions(of messageID: UUID) {
        guard let log = board.messages[id: messageID]?.actions, log.undone != true else { return }
        revert(log) { $0.messages[id: messageID]?.actions?.undone = true }
    }

    /// Puts back what a reply or a suggestion changed. What someone changed since stays. False when nothing was put back.
    @discardableResult func revert(_ log: AgentLog, also mark: (inout Board) -> Void = { _ in }) -> Bool {
        var next = board
        var kept = 0
        for change in log.changes.reversed() where !AgentLog.revert(change, in: &next) { kept += 1 }
        mark(&next)
        board = next
        let left = (log.events ?? []).filter { !removeEvent($0) }.count
        if left > 0 {
            message = left == 1
                ? String(localized: "A calendar event wasn’t found on this iPhone. If still there, delete it in the Calendar app on the phone that added it.")
                : String(localized: "\(left) calendar events weren’t found on this iPhone. If still there, delete them in the Calendar app on the phone that added them.")
        } else if kept > 0 {
            message = kept == 1
                ? String(localized: "One item was changed again since, so it was left as it is.")
                : String(localized: "\(kept) items were changed again since, so they were left as they are.")
        }
        return kept < log.changes.count
    }

    func reopen(_ id: UUID) {
        if finished?.id == id { finished = nil }
        guard var current = board.tasks[id: id], current.completed != nil else { return }
        let ticked = Set(current.autoDone ?? [])
        for index in current.steps.indices where ticked.contains(current.steps[index].id) {
            current.steps[index].tick(false, by: me)
        }
        var tasks = board.tasks
        // Its next round goes away again, unless someone has touched it.
        if let next = current.next(after: current.completed!), tasks[id: next.id] == next { tasks[id: next.id] = nil }
        current.completed = nil
        current.completedBy = nil
        current.thankedBy = nil
        current.autoDone = nil
        tasks[id: id] = current
        board.tasks = tasks
    }

    func thank(_ id: UUID) {
        guard board.tasks[id: id]?.canThank(partner) == true else { return }
        board.tasks[id: id]?.thankedBy = me
    }

    /// Pause every routine at once, for travelling, illness or a hard week. Resuming leaves those paused one by one.
    func pauseRoutines(_ on: Bool, at now: Date = .now) {
        var routines = board.routines
        for index in routines.indices where on || routines[index].pausedTogether == true {
            routines[index].pause(on, together: true, at: now)
        }
        board.routines = routines
    }

    func finishRoutine(_ routine: Routine, at date: Date = .now) {
        var changed = routine
        changed.lastDone = date
        if let helping = changed.helping {
            // Taken for this time only, so the next turn is theirs whose it was.
            (changed.owner, changed.helping) = (helping, nil)
        } else if changed.alternating {
            changed.owner = changed.owner == me ? partner : me
        }
        changed.heavy = nil
        board.routines[id: routine.id] = changed
    }

    func setCloud(_ enabled: Bool) {
        guard !demo, !ephemeral, cloud.isConfigured else { return }
        syncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "syncEnabled")
        if enabled {
            UIApplication.shared.registerForRemoteNotifications()
            Task { await refresh() }
        } else {
            cloud.stop()
        }
    }

    /// Start iCloud sync if needed, download what changed and upload what's waiting.
    /// The engine also syncs by itself after edits and on push notifications.
    @discardableResult
    func refresh() async -> Bool {
        guard disk != nil, syncEnabled, !demo, cloud.isConfigured, !ephemeral else { return false }
        if syncing { return false }
        syncing = true
        defer { syncing = false }
        do {
            try await cloud.start(self)
            try await cloud.refresh()
            removeExpiredMarkers()
            // A joined household appears with its first download.
            if !started, hasHousehold, let household = try? BoardCodec.decode(rows) {
                replace(with: household, rows: rows)
                path = []
                chat = nil
                finished = nil
                try cloud.finishJoining()
                started = true
                displayJoined()
            }
            synced = .now
            UserDefaults.standard.set(synced, forKey: "home.synced")
            return true
        } catch {
            if !Task.isCancelled && (cloud.isJoining || showSettings) { message = error.localizedDescription }
            return false
        }
    }

    /// Sync, but give up waiting after a while. The sync itself goes on.
    func refresh(within limit: Duration) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var waiting = true
            func finish() {
                guard waiting else { return }
                waiting = false
                continuation.resume()
            }
            Task { await refresh(); finish() }
            Task { try? await Task.sleep(for: limit); finish() }
        }
    }

    // MARK: CloudReplica

    func cloudPaused(_ reason: String) {
        syncEnabled = false
        UserDefaults.standard.set(false, forKey: "syncEnabled")
        message = reason
    }

    var cloudRows: [SyncRow] { rows.filter(\.isHousehold) }

    func cloudChanged(_ changes: [String: SyncRow?], clashes: [BoardCodec.Clash]) {
        guard let disk else { return }
        var byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, row) in changes where id.hasPrefix("home-") && row?.isHousehold != false { byID[id] = row }
        let next = Array(byID.values)
        do {
            try disk.commit(next)
            // Before a joined or restored household has arrived there is nothing to show yet.
            guard started, let updated = try? BoardCodec.decode(next) else {
                rows = next
                return
            }
            replace(with: updated, rows: next)
            note(clashes)
        } catch {
            message = String(localized: "Couldn’t save changes from iCloud. \(error.localizedDescription)")
        }
    }

    /// Both partners changed the same field: say so, and keep the version that
    /// wasn't kept in History so it can be put back.
    private func note(_ clashes: [BoardCodec.Clash]) {
        var found = [(entry: HistoryEntry, notice: String)]()
        for clash in clashes {
            guard let row = rows.first(where: { $0.id == clash.record }),
                let result = History.clash(clash, merged: row, me: me, partner: partner)
            else { continue }
            found.append(result)
        }
        guard !found.isEmpty else { return }
        board.history.insert(contentsOf: found.map(\.entry), at: 0)  // Saved and synced like any change.
        guard !isDisplay else { return }  // Nobody here to tell. It's in History.
        notice = found.count == 1
            ? found[0].notice
            : String(localized: "You and \(partner) changed \(found.count) things at the same time. The versions that weren’t kept are in History.")
    }

    #if DEBUG
    /// UI tests: the partner renames the first task while this device renames it too.
    /// An AI reply as if OpenAI had made changes, for UI tests without a network.
    private func simulateActions() {
        let run = AgentRun(store: self)
        _ = run.context(question: "", attachedList: nil, attachedTask: nil)
        _ = run.perform("create_task", arguments: #"{"title":"Book winter tyres"}"#)
        _ = run.perform("remember", arguments: #"{"text":"Tyres are stored at the shop","topic":"Car"}"#)
        _ = run.perform("create_routine", arguments: #"{"title":"Descale kettle","room":"Kitchen"}"#)
        board.messages.append(
            ChatLine(author: me, text: "Sort out the tyres"))
        board.messages.append(
            ChatLine(
                author: "Huushold", text: "Done.", assistant: true, via: "Via your OpenAI key",
                actions: run.log()))
    }

    /// A task's chat with an answer from the web, for UI tests without a network.
    private func simulateFinds() {
        let task = NestTask(title: "Buy winter shoes", owner: me, notes: "Size 27")
        board.tasks.insert(task, at: 0)
        let question = ChatLine(author: me, text: "Find some, new or used", taskID: task.id)
        let pages = [
            WebLink("https://www.prisma.fi/tuotteet/110880322", title: "Kuoma Lumi winter boots", price: "64,95 €", detail: "size 27 · new · Prisma", note: "Warm lining from size 27 up."),
            WebLink("https://ninyes.fi/en/products/reima-vikkela", title: "Reima Vikkelä winter shoes, amber", price: "12,50 €", detail: "size 27 · used · price not checked"),
            WebLink("https://www.tori.fi/recommerce/forsale/search?q=talvikengat+27", title: "Tori: talvikengät 27", detail: "Second-hand, current listings"),
        ].compactMap { $0?.markdown }
        board.messages.append(question)
        board.messages.append(
            ChatLine(
                author: "Huushold", text: "I’d start with the used pair: it’s the cheapest.\n" + pages.joined(separator: "\n"),
                assistant: true, via: "Via your OpenAI key", created: question.created.addingTimeInterval(1),
                taskID: task.id, replyTo: question.id))
    }

    /// An AI's answer for the sample household, read like a real one.
    private func sampleIdeas(_ input: AheadInput) throws -> AheadAnswer {
        let run = AgentRun(store: self)
        let known = AheadWriter.known(input)
        _ = AheadWriter.prompt(input, store: self, known: known, run: run)
        func ref(_ kind: AgentLog.Change.Kind, _ id: UUID?) -> String { id.flatMap { run.ref(for: AgentLog.Link(kind: kind, id: $0)) } ?? "" }
        let groceries = ref(.list, board.openLists.first { $0.kind == .groceries }?.id)
        let meeting = ref(.task, board.tasks.first { $0.completed == nil }?.id)
        let dinner = input.events.first { $0.title.contains("Dinner") }.map(run.ref(event:)) ?? ""
        func change(_ kind: String, _ ref: String, items: String = "", due: String = "") -> String {
            #"{"change":"\#(kind)","ref":"\#(ref)","title":"","owner":"","due":"\#(due)","items":[\#(items)],"days":0}"#
        }
        func idea(_ ref: String, _ date: String, _ message: String, task: String = "", by: String = "", options: [String] = []) -> String {
            let options = options.map { #"{"changes":[\#($0)]}"# }.joined(separator: ",")
            return #"{"ref":"\#(ref)","date":"\#(date)","message":"\#(message)","task":"\#(task)","by":"\#(by)","owner":"","steps":[],"options":[\#(options)]}"#
        }
        let later = Day.text(Day.calendar.date(byAdding: .day, value: 3, to: input.now)!)
        let ideas = [
            idea(groceries, "", "Pancakes are planned for Sunday, and the flour and jam have run out.", options: [change("add_items", groceries, items: #""Flour","Strawberry jam""#)]),
            idea(meeting, "", "Booking the daycare meeting has been put off three times.", options: [change("move_task", meeting, due: later), change("delete_task", meeting)]),
            idea(dinner, "", "Dinner at Liisa’s is in two days and nobody has the dessert yet.", task: "Make a dessert for Liisa’s", by: later),
        ]
        return try AheadWriter.decode(
            #"{"suggestions":[\#(ideas.joined(separator: ","))],"covered":[]}"#, input: input, known: known, run: run, store: self)
    }

    /// A school message shared from another app.
    private func simulateShared() {
        let calendar = Calendar.current
        func day(_ days: Int) -> String {
            let parts = calendar.dateComponents([.day, .month, .year], from: calendar.date(byAdding: .day, value: days, to: .now)!)
            return "\(parts.day!).\(parts.month!).\(parts.year!)"
        }
        try? inbox?.add(
            SharedItem(
                title: "News from school",
                text: "Dear parents,\nThe spring concert is on \(day(20)) at 17:30-19:00 in the gym.\nPlease return the photo form by \(day(6))."))
    }

    private func simulateClash() {
        guard let original = board.tasks.first else { return }
        board.tasks[0].title = "Pick up the skis"
        var theirs = board
        theirs.tasks[0] = original
        theirs.tasks[0].title = "Return the skis"
        guard
            let server = try? BoardCodec.encode(theirs, previous: [], now: .now.addingTimeInterval(5))
                .first(where: { $0.id == "home-task-\(original.id)" }),
            let local = rows.first(where: { $0.id == server.id })
        else { return }
        let (row, clash) = RowSync.receive(server, cloud: Data([1]), local: local)
        cloudChanged([row.id: row], clashes: clash.map { [$0] } ?? [])
    }
    #endif

    /// Deletion markers every device has seen are deleted from iCloud, so they
    /// stop taking space and downloading.
    private func removeExpiredMarkers() {
        guard let disk else { return }
        let (delete, drop) = RowSync.expired(cloudRows)
        guard !drop.isEmpty else { return }
        let gone = Set(drop)
        let kept = rows.filter { !gone.contains($0.id) }
        do {
            try disk.commit(kept)
            rows = kept
            cloud.delete(delete)
        } catch {}
    }

    /// Leave the household someone else shares, for example after they stopped
    /// sharing it. Legacy records stay isolated. With `keepCopy`, the household as it
    /// is on this iPhone becomes this person's own and syncs to their own iCloud;
    /// without it, it's removed from this iPhone.
    func leaveHousehold(keepCopy: Bool) async {
        guard cloud.isParticipant, !syncing, let disk else { return }
        syncing = true
        defer { syncing = false }
        // Read before leaving: afterwards this person counts as the owner.
        let (me, partner) = (self.me, self.partner)
        do {
            try await cloud.leave()
            if keepCopy {
                chatDrafts = ChatDrafts()
                let (household, copy) = try BoardCodec.ownCopy(of: rows, me: me, partner: partner)
                try disk.commit(copy)
                replace(with: household, rows: copy)
            } else {
                let personal = rows.filter { !$0.isHousehold }
                try disk.commit(personal)
                rows = personal
                started = false
                path = []
                chat = nil
                finished = nil
            }
            showSettings = false
            if syncEnabled { Task { await refresh() } }
        } catch {
            message = String(localized: "Couldn’t leave the household. \(error.localizedDescription)")
        }
    }

    /// Restart an incomplete import from the beginning. No household rows from
    /// before the switch can be offered to the new household's sync engine.
    private func beginImport() {
        cloud.stop(forget: true)
        started = false
        replace(with: Board(), rows: rows.filter { !$0.isHousehold })
        path = []
        chat = nil
        finished = nil
        removedTask = nil
        removedNote = nil
        newNote = nil
        newLetter = nil
        demo = false
        UserDefaults.standard.set(false, forKey: "exampleBoard")
    }

    /// As the other adult, or as the home's display, which is nobody.
    func join(_ metadata: CKShare.Metadata, asDisplay: Bool = false) async {
        guard !syncing, let disk, !ephemeral else { return }
        let before = isDisplay
        syncing = true
        defer { syncing = false }
        do {
            // Keep a local recovery copy before switching households.
            // It holds private data, so it stays out of device backups and is
            // removed after 30 days (see `removeOldRecoveryCopies`).
            if started && !demo {
                var url = URL.applicationSupportDirectory.appending(path: "Household-before-join-\(UUID()).json")
                try JSONEncoder().encode(board).write(to: url, options: [.atomic, .completeFileProtection])
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try url.setResourceValues(values)
            }
            // Before accepting, so a restart midway doesn't turn a display into an adult.
            isDisplay = asDisplay
            try await cloud.accept(metadata)
            if cloud.isJoining {
                beginImport()
                try disk.commit(rows)
            }
            showSettings = false
            full = nil
            incoming = nil
            displayInvitation = nil
            // Only when this home was already on the phone. Otherwise after its first download.
            displayJoined()
            setCloud(true)
        } catch {
            if !cloud.isJoining { isDisplay = before }
            message = error.localizedDescription
        }
    }
}
