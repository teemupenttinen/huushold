import Foundation
import Observation

/// The wardrobe and its photos, kept in files on this iPhone.
@MainActor @Observable
final class WardrobeStore {
    private(set) var wardrobe = Wardrobe()
    /// Shown to the person when saving or opening fails.
    var problem: String?
    let folder: URL

    private var file: URL { folder.appending(path: "vaatteet.json") }

    init(folder: URL) {
        self.folder = folder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            wardrobe = try JSONDecoder().decode(Wardrobe.self, from: Data(contentsOf: file))
        } catch {
            // Keep the unreadable file, so the next save doesn't overwrite it.
            let aside = folder.appending(path: "vaatteet-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: aside)
            problem = "Tallennettuja vaatteita ei voitu avata. Vanha tiedosto jätettiin talteen."
        }
    }

    /// Returns false, and changes nothing, when the change couldn't be written.
    @discardableResult
    private func change(_ edit: (inout Wardrobe) -> Void) -> Bool {
        var next = wardrobe
        edit(&next)
        do {
            try JSONEncoder().encode(next).write(to: file, options: .atomic)
            wardrobe = next
            return true
        } catch {
            problem = "Tallennus ei onnistunut. Tarkista, että iPhonessa on tilaa."
            return false
        }
    }

    // MARK: Children

    func save(_ child: Child) {
        change { wardrobe in
            if let index = wardrobe.children.firstIndex(where: { $0.id == child.id }) {
                wardrobe.children[index] = child
            } else {
                wardrobe.children.append(child)
            }
        }
    }

    func setTarget(_ count: Int, for need: Need, child id: UUID) {
        change { wardrobe in
            guard let index = wardrobe.children.firstIndex(where: { $0.id == id }) else { return }
            wardrobe.children[index].targets[need.id] = max(0, count)
        }
    }

    /// Also deletes the child's clothes.
    func delete(_ child: Child) {
        let saved = change { wardrobe in
            wardrobe.children.removeAll { $0.id == child.id }
            wardrobe.garments.removeAll { $0.childID == child.id }
        }
        if saved { removeUnusedPhotos() }
    }

    // MARK: Clothes

    func save(_ garment: Garment) {
        change { wardrobe in
            if let index = wardrobe.garments.firstIndex(where: { $0.id == garment.id }) { wardrobe.garments[index] = garment }
        }
    }

    /// Adds the garments of one photo.
    @discardableResult
    func add(_ garments: [Garment], photo: Data, thumbnail: Data) -> Bool {
        guard !garments.isEmpty else { return true }
        let id = UUID()
        do {
            try photo.write(to: photoURL(id), options: .atomic)
            try thumbnail.write(to: thumbnailURL(id), options: .atomic)
        } catch {
            removePhoto(id)
            problem = "Kuvaa ei voitu tallentaa. Tarkista, että iPhonessa on tilaa."
            return false
        }
        let saved = change { wardrobe in
            wardrobe.garments += garments.map { garment in
                var garment = garment
                garment.photoID = id
                return garment
            }
        }
        if !saved { removePhoto(id) }
        return saved
    }

    func setState(_ state: Garment.State, of ids: Set<UUID>) {
        change { wardrobe in
            for index in wardrobe.garments.indices where ids.contains(wardrobe.garments[index].id) {
                wardrobe.garments[index].state = state
            }
        }
    }

    func delete(_ garment: Garment) {
        if change({ $0.garments.removeAll { $0.id == garment.id } }) { removeUnusedPhotos() }
    }

    // MARK: Lists

    func addList(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        change { $0.lists.append(ClothesList(name: name)) }
    }

    func rename(_ list: ClothesList, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        change { wardrobe in
            if let index = wardrobe.lists.firstIndex(where: { $0.id == list.id }) { wardrobe.lists[index].name = name }
        }
    }

    /// The clothes stay, only the list goes.
    func delete(_ list: ClothesList) {
        change { wardrobe in
            wardrobe.lists.removeAll { $0.id == list.id }
            for index in wardrobe.garments.indices { wardrobe.garments[index].listIDs.remove(list.id) }
        }
    }

    func setMembers(_ ids: Set<UUID>, of list: ClothesList) {
        change { wardrobe in
            for index in wardrobe.garments.indices {
                if ids.contains(wardrobe.garments[index].id) {
                    wardrobe.garments[index].listIDs.insert(list.id)
                } else {
                    wardrobe.garments[index].listIDs.remove(list.id)
                }
            }
        }
    }

    // MARK: Photos

    func photoURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).jpg") }
    func thumbnailURL(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString)-pieni.jpg") }

    private func removePhoto(_ id: UUID) {
        try? FileManager.default.removeItem(at: photoURL(id))
        try? FileManager.default.removeItem(at: thumbnailURL(id))
    }

    private func removeUnusedPhotos() {
        let used = Set(wardrobe.garments.compactMap { $0.photoID?.uuidString })
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "jpg" {
            if !used.contains(String(file.lastPathComponent.prefix(36))) { try? FileManager.default.removeItem(at: file) }
        }
    }
}
