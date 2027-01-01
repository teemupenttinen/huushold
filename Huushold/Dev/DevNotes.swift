import Foundation
import Observation
import UIKit

/// A note written while trying the app, to paste to whoever fixes it.
/// Stays on this iPhone: never synced and never sent anywhere by the app.
struct DevNote: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable { case bug = "Bug", change = "Change", idea = "Idea" }
    var id = UUID()
    var kind: Kind
    var text: String
    /// Where the app was when the note was started, for example "Home › Task “Buy milk” › Ask Huushold".
    var screen: String
    var date: Date
    var screenshot: Bool
}

/// The developer notes switch and the saved notes.
@MainActor @Observable
final class DevNotes {
    static let shared = DevNotes()
    private static let switchKey = "dev.notes"

    private(set) var notes: [DevNote] = []
    /// Shows the note button on every screen.
    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            if !testing { defaults.set(enabled, forKey: Self.switchKey) }
            onToggle?(enabled)
        }
    }
    @ObservationIgnored var onToggle: ((Bool) -> Void)?
    @ObservationIgnored let folder: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let testing: Bool

    init(folder: URL? = nil, defaults: UserDefaults = .standard, arguments: [String] = ProcessInfo.processInfo.arguments) {
        testing = arguments.contains("-uitest")
        self.defaults = defaults
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if let folder {
            self.folder = folder
        } else if testing {
            // UI tests start from no notes and with the switch off, unless they ask for it.
            self.folder = FileManager.default.temporaryDirectory.appending(path: "DevNotes-uitest")
            try? FileManager.default.removeItem(at: self.folder)
        } else {
            self.folder = base.appending(path: "DevNotes")
        }
        enabled = testing ? arguments.contains("-devNotes") : defaults.bool(forKey: Self.switchKey)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([DevNote].self, from: data) {
            notes = saved
        }
    }

    private var file: URL { folder.appending(path: "notes.json") }
    func imageURL(_ note: DevNote) -> URL { folder.appending(path: "\(note.id.uuidString).jpg") }
    func image(_ note: DevNote) -> UIImage? {
        note.screenshot ? UIImage(contentsOfFile: imageURL(note).path) : nil
    }

    @discardableResult
    func add(kind: DevNote.Kind, text: String, screen: String, image: UIImage?, date: Date = .now) -> DevNote? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var note = DevNote(kind: kind, text: text, screen: screen, date: date, screenshot: false)
        if let data = image?.jpegData(compressionQuality: 0.6), (try? data.write(to: imageURL(note))) != nil {
            note.screenshot = true
        }
        notes.append(note)
        save()
        return note
    }

    func update(_ note: DevNote) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes[index] = note
        save()
    }

    func delete(_ id: UUID) {
        guard let note = notes.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: imageURL(note))
        notes.removeAll { $0.id == id }
        save()
    }

    func clear() {
        for note in notes { try? FileManager.default.removeItem(at: imageURL(note)) }
        notes = []
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(notes) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// File name a note's screenshot gets when shared, matching its number in the report.
    static func screenshotName(_ number: Int) -> String { "note-\(number).jpg" }

    /// All notes as plain text, ready to paste into a conversation about fixing them.
    func report(environment: String, now: Date = .now) -> String {
        var lines = ["Huushold feedback notes: \(notes.count)", environment]
        let when = Date.FormatStyle().day().month(.abbreviated).hour().minute()
        for (offset, note) in notes.enumerated() {
            let number = offset + 1
            var head = "\(number). \(note.kind.rawValue) · \(note.date.formatted(when))"
            if note.screenshot { head += " · screenshot \(Self.screenshotName(number))" }
            lines.append("")
            lines.append(head)
            lines.append("   Where: \(note.screen)")
            for line in note.text.split(separator: "\n", omittingEmptySubsequences: false) {
                lines.append("   \(line)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Screenshots copied to a temporary folder under the names the report uses.
    func shareFiles() -> [URL] {
        let out = FileManager.default.temporaryDirectory.appending(path: "DevNotes-share")
        try? FileManager.default.removeItem(at: out)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var files: [URL] = []
        for (offset, note) in notes.enumerated() where note.screenshot {
            let target = out.appending(path: Self.screenshotName(offset + 1))
            if (try? FileManager.default.copyItem(at: imageURL(note), to: target)) != nil { files.append(target) }
        }
        return files
    }
}

extension DevNotes {
    /// App version, system and settings that change how the app behaves. No keys or names.
    static func environment(store: NestStore = .shared, defaults: UserDefaults = .standard) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let data =
            store.demo
            ? "sample household" : store.syncEnabled ? (store.cloud.isParticipant ? "iCloud, joined" : "iCloud, owner") : "local"
        let ask: String =
            switch defaults.string(forKey: "ask.source") ?? "local" {
            case "key": "my OpenAI key (\(defaults.string(forKey: "openai.model") ?? "default model"))"
            case "plan": "ChatGPT plan"
            default: HomeClaude.shared.answers ? "Claude at home" : "on this iPhone"
            }
        return "App \(version) (\(build)) · iOS \(UIDevice.current.systemVersion) · \(model) · Data: \(data) · Ask: \(ask)"
    }
}

extension NestStore {
    /// Where the app is right now, in words, for a developer note.
    var whereAmI: String {
        var parts = [tab.rawValue]
        for route in path {
            switch route {
            case .task(let id): parts.append("Task “\(board.tasks[id: id]?.title ?? "deleted")”")
            case .list(let id): parts.append("Note “\(board.lists[id: id]?.title ?? "deleted")”")
            case .memory: parts.append("Memory")
            case .event(let event): parts.append("Event “\(event.title)”")
            case .calendar: parts.append("Calendar")
            case .tasks: parts.append("Tasks")
            case .dates: parts.append("Dates")
            case .archive: parts.append("Archive")
            case .duties: parts.append("Responsibilities")
            case .duty(let id): parts.append("Responsibility “\(board.duties[id: id]?.title ?? "deleted")”")
            case .letters: parts.append("Messages")
            case .letter(let id): parts.append("Message “\(board.letters[id: id]?.name ?? "deleted")”")
            case .plan: parts.append("Cleaning plan")
            case .laundry: parts.append("Laundry")
            case .weeks: parts.append("Weeks")
            case .homeDetails: parts.append("Home details")
            case .members: parts.append("Members")
            case .display: parts.append("Display")
            case .homeAI: parts.append("Home AI")
            }
        }
        if showSettings { parts.append("Settings") }
        if showConnection { parts.append("ChatGPT connection") }
        if showCapture { parts.append("Quick capture") }
        if showWeekly { parts.append("Weekly check-in") }
        if showWeekHelp { parts.append("This week") }
        if let full { parts.append("\(full)") }
        if let chat {
            var name = "Ask Huushold"
            if let id = chat.list, let list = board.lists[id: id] { name += " about note “\(list.title)”" }
            if let id = chat.task, let task = board.tasks[id: id] { name += " about task “\(task.title)”" }
            parts.append(name)
        }
        return parts.joined(separator: " › ")
    }
}
