import Foundation

/// Something shared to Huushold from another app, waiting for the person to approve what comes of it.
struct SharedItem: Codable, Equatable, Identifiable, Sendable {
    /// A ceiling for a whole site or book shared by accident. A long note fits well within it.
    static let textLimit = 60_000
    static let maxPhotos = 4

    var id = UUID()
    var created = Date()
    /// The page's title or the message's subject, when the other app gave one.
    var title = ""
    var text = ""
    var link: String? = nil
    var photos = 0
    /// Shown once already. It then waits on Home instead of opening by itself.
    var seen = false
    /// Said in Huushold while holding the middle button, or on the watch, not shared from another app.
    var spoken: Bool? = nil
    /// Said or written when emptying the head, to be sorted in `DumpView`.
    var dump: Bool? = nil
    /// It was longer than what's kept here, so the end is missing.
    var cut: Bool? = nil
    /// To be saved as a note when the app opens, without suggestions.
    var note: Bool? = nil
    /// Legacy marker. Never import these captures into the household.
    var personal: Bool? = nil

    var isEmpty: Bool { text.isEmpty && link == nil && photos == 0 }
    /// A note holds text, so photos would be lost.
    var fitsNote: Bool { !text.isEmpty && photos == 0 && spoken != true }
    /// One line that says what this is.
    var headline: String {
        let first = text.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }.map(String.init)
        let line = title.isEmpty ? first ?? link.flatMap { URL(string: $0)?.host() } ?? "" : title
        if !line.isEmpty { return String(line.trimmingCharacters(in: .whitespaces).prefix(120)) }
        return photos == 1 ? String(localized: "A photo", bundle: AppLanguage.texts) : String(localized: "\(photos) photos", bundle: AppLanguage.texts)
    }
}

/// The share sheet writes here and the app reads. Each item is a folder of its own.
struct SharedInbox: Sendable {
    static let notification = "shared-"
    let folder: URL

    static let shared = AppGroup.url.map { SharedInbox(folder: $0.appending(path: "Shared", directoryHint: .isDirectory)) }

    private func place(_ id: UUID) -> URL { folder.appending(path: id.uuidString, directoryHint: .isDirectory) }

    func add(_ item: SharedItem, photos: [Data] = []) throws {
        let files = FileManager.default
        var item = item
        item.photos = photos.count
        // Built aside and moved in whole, so the app never reads half an item.
        let draft = folder.appending(path: "." + item.id.uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: draft, withIntermediateDirectories: true)
        do {
            for (index, photo) in photos.enumerated() {
                try photo.write(to: draft.appending(path: "\(index).jpg"), options: .completeFileProtectionUntilFirstUserAuthentication)
            }
            try JSONEncoder().encode(item).write(
                to: draft.appending(path: "item.json"), options: .completeFileProtectionUntilFirstUserAuthentication)
            try files.moveItem(at: draft, to: place(item.id))
        } catch {
            try? files.removeItem(at: draft)
            throw error
        }
    }

    /// Oldest first. Leave older private captures on disk, outside the household inbox.
    func items() -> [SharedItem] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap(UUID.init(uuidString:)).compactMap { id in
            (try? Data(contentsOf: place(id).appending(path: "item.json")))
                .flatMap { try? JSONDecoder().decode(SharedItem.self, from: $0) }
        }.filter { $0.personal != true }.sorted { $0.created < $1.created }
    }

    func photos(of item: SharedItem) -> [Data] {
        (0..<item.photos).compactMap { try? Data(contentsOf: place(item.id).appending(path: "\($0).jpg")) }
    }

    func markSeen(_ item: SharedItem) {
        var item = item
        item.seen = true
        try? JSONEncoder().encode(item).write(
            to: place(item.id).appending(path: "item.json"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Adds it, or writes over what's there, as when more was said.
    func keep(_ item: SharedItem) throws {
        let file = place(item.id).appending(path: "item.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return try add(item) }
        try JSONEncoder().encode(item).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func remove(_ id: UUID) { try? FileManager.default.removeItem(at: place(id)) }
}
