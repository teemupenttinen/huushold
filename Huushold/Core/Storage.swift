import Foundation
import SwiftData

struct SyncRow: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var modified: Date
    var personal: Bool
    var payload: Data?
    /// The payload last seen on iCloud, the base for a three-way merge with a
    /// partner's edit. Named before it applied to all records. Stays on this device.
    var itemBase: Data? = nil
    /// The iCloud record's system fields (change tag), archived. Nil until uploaded.
    var cloud: Data? = nil
    private enum CodingKeys: String, CodingKey { case id, modified, personal, payload }

    /// Whether this row has a change iCloud hasn't got yet.
    var dirty: Bool { cloud == nil ? payload != nil : payload != itemBase }
}

@Model
final class LocalRecord {
    @Attribute(.unique) var key: String
    var edited: Date
    var personal: Bool
    var payload: Data?
    var itemBase: Data?
    var cloud: Data?

    init(_ row: SyncRow) {
        key = row.id
        edited = row.modified
        personal = row.personal
        payload = row.payload
        itemBase = row.itemBase
        cloud = row.cloud
    }

    var row: SyncRow {
        SyncRow(id: key, modified: edited, personal: personal, payload: payload, itemBase: itemBase, cloud: cloud)
    }
}

/// SwiftData is local only. The explicit CloudKit transport can route records to two different databases.
@MainActor
final class LocalStore {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(memoryOnly: Bool = false) throws {
        if !memoryOnly {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        }
        // Not in the folder shared with the widgets, where SwiftData would otherwise move it: it has private items.
        let config = ModelConfiguration(isStoredInMemoryOnly: memoryOnly, groupContainer: .none, cloudKitDatabase: .none)
        container = try ModelContainer(for: LocalRecord.self, configurations: config)
        context.autosaveEnabled = false
    }

    func read() throws -> [SyncRow] {
        try context.fetch(FetchDescriptor<LocalRecord>()).map(\.row)
    }

    func commit(_ rows: [SyncRow]) throws {
        do {
            var pending = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
            for record in try context.fetch(FetchDescriptor<LocalRecord>()) {
                guard let row = pending.removeValue(forKey: record.key) else {
                    context.delete(record)
                    continue
                }
                guard record.row != row else { continue }
                record.edited = row.modified
                record.personal = row.personal
                record.payload = row.payload
                record.itemBase = row.itemBase
                record.cloud = row.cloud
            }
            for row in pending.values { context.insert(LocalRecord(row)) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

enum BoardCodec {
    enum Piece: Codable {
        case household(Household), area(Area), task(NestTask), routine(Routine), memory(Memory)
        // The item's position is a stable sort key (see `StableOrder`). Rows
        // written as whole numbers by earlier builds still decode.
        case list(NestList), item(UUID, ListItem, Double, Bool), message(ChatLine)
        case history(HistoryEntry)
        case eventComment(EventComment)
        case date(KeyDate)

        var identity: (String, Bool) {
            switch self {
            case .household: ("settings", false)
            case .area(let a): ("area-\(a.id)", false)
            case .task(let t): ("task-\(t.id)", t.personal)
            case .routine(let r): ("routine-\(r.id)", false)
            case .memory(let m): ("memory-\(m.id)", m.personal)
            case .list(let l): ("list-\(l.id)", l.personal)
            case .item(let list, let i, _, let p): ("entry-\(list)-\(i.id)", p)
            case .message(let m): ("chat-\(m.id)", m.personal)
            case .history(let h): ("history-\(h.id)", h.personal)
            case .eventComment(let c): ("event-comment-\(c.id)", false)
            case .date(let d): ("date-\(d.id)", d.personal)
            }
        }

        var key: String { (identity.1 ? "private-" : "home-") + identity.0 }
    }

    static func encode(_ board: Board, previous: [SyncRow], now: Date = .now) throws -> [SyncRow] {
        var old = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        var pieces: [Piece] = [.household(board.household)]
        pieces += board.areas.map(Piece.area)
        pieces += board.tasks.map(Piece.task)
        pieces += board.routines.map(Piece.routine)
        pieces += board.memories.map(Piece.memory)
        pieces += board.messages.map(Piece.message)
        pieces += board.history.map(Piece.history)
        pieces += board.eventComments.map(Piece.eventComment)
        pieces += board.dates.map(Piece.date)
        // Decode the previous lists and positions once.
        var knownLists = Set<UUID>()
        var positions = [String: Double]()
        let reader = JSONDecoder()
        for row in previous {
            guard let payload = row.payload, let piece = try? reader.decode(Piece.self, from: payload) else { continue }
            switch piece {
            case .list(let list): knownLists.insert(list.id)
            case .item(let list, let item, let position, _): positions["\(list)/\(item.id)"] = position
            default: break
            }
        }
        for var list in board.lists {
            // Keep each item's previous sort key where the order allows, so moving
            // or inserting one item rewrites only that item's record.
            let keys = StableOrder.keys(for: list.items.map { positions["\(list.id)/\($0.id)"] })
            for (item, key) in zip(list.items, keys) {
                pieces.append(.item(list.id, item, key, list.personal))
            }
            list.items = []
            pieces.append(.list(list))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var rows: [SyncRow] = []
        for piece in pieces {
            let data = try encoder.encode(piece)
            let existing = old.removeValue(forKey: piece.key)
            if let existing, existing.payload == data {
                rows.append(existing)
            } else {
                let timestamp = max(now, existing?.modified.addingTimeInterval(0.001) ?? now)
                var row = SyncRow(id: piece.key, modified: timestamp, personal: piece.identity.1, payload: data)
                // The version on iCloud stays the base for a three-way merge if the
                // partner edits the same record before this change reaches them.
                row.cloud = existing?.cloud
                row.itemBase = existing?.cloud != nil ? existing?.itemBase : (existing?.itemBase ?? existing?.payload)
                rows.append(row)
            }
        }
        // Rows the board can't show (written by a newer app version, or list
        // entries that arrived before their list) stay untouched. Turning them
        // into deletions would destroy data this device never displayed.
        let liveLists = Set(board.lists.map(\.id))
        // Keep deleted rows to avoid resurrection after an offline partner reconnects.
        for var removed in old.values {
            if let payload = removed.payload {
                guard let piece = try? JSONDecoder().decode(Piece.self, from: payload), piece.key == removed.id else {
                    rows.append(removed)
                    continue
                }
                if case .item(let list, _, _, _) = piece, !liveLists.contains(list), !knownLists.contains(list) {
                    rows.append(removed)
                    continue
                }
                removed.modified = max(now, removed.modified.addingTimeInterval(0.001))
                removed.payload = nil
            }
            rows.append(removed)
        }
        guard Set(rows.map(\.id)).count == rows.count else { throw CloudIssue.invalidRow }
        return rows
    }

    static func decode(_ rows: [SyncRow]) throws -> Board {
        let decoder = JSONDecoder()
        var board = Board()
        var entries = [UUID: [(Double, ListItem, Bool)]]()
        var hasHousehold = false
        for row in rows.sorted(by: { $0.id < $1.id }) {
            // Skip rows this version can't read instead of pausing sync for the
            // whole household. `encode` keeps them, so nothing is lost.
            guard row.id.hasPrefix(row.personal ? "private-" : "home-"), let data = row.payload,
                let piece = try? decoder.decode(Piece.self, from: data),
                piece.key == row.id, piece.identity.1 == row.personal
            else { continue }
            switch piece {
            case .household(let h):
                board.household = h
                hasHousehold = true
            case .area(let a): board.areas.append(a)
            case .task(let t): board.tasks.append(t)
            case .routine(let r): board.routines.append(r)
            case .memory(let m): board.memories.append(m)
            case .list(var l):
                l.items = []
                board.lists.append(l)
            case .item(let id, let i, let idx, let personal): entries[id, default: []].append((idx, i, personal))
            case .message(let m): board.messages.append(m)
            case .history(let h): board.history.append(h)
            case .eventComment(let c): board.eventComments.append(c)
            case .date(let d): board.dates.append(d)
            }
        }
        guard hasHousehold else { throw CloudIssue.invalidRow }
        for i in board.lists.indices {
            let list = board.lists[i]
            board.lists[i].items = (entries[list.id] ?? []).filter { $0.2 == list.personal }
                // Two items inserted at the same spot on two phones can share a key:
                // the item ID breaks the tie the same way on every device.
                .sorted { ($0.0, $0.1.id.uuidString) < ($1.0, $1.1.id.uuidString) }.map { $0.1 }
        }
        board.lists.sort { $0.created < $1.created }
        board.messages.sort { $0.created < $1.created }
        board.history.sort { $0.at > $1.at }
        board.eventComments.sort { $0.comment.created < $1.comment.created }
        board.dates.sort { $0.added < $1.added }
        board.tasks.sort { $0.created < $1.created }
        board.areas.sort { $0.title < $1.title }
        board.routines.sort { $0.title < $1.title }
        // The same item can exist in both zones after it moved between private and
        // household while a partner edited it offline. Keep the private copy:
        // someone chose to make it private. The household copy is then deleted
        // by the next `encode`, which ends the conflict.
        board.tasks = privateFirst(board.tasks, \.personal)
        board.lists = privateFirst(board.lists, \.personal)
        board.memories = privateFirst(board.memories, \.personal)
        board.messages = privateFirst(board.messages, \.personal)
        board.history = privateFirst(board.history, \.personal)
        return board
    }

    /// The household as this device has it, made this person's own after they
    /// left someone else's. Household rows are uploaded again as new records (in
    /// a new zone), deletion markers are dropped, private rows stay as they are,
    /// and the leaver becomes the owner, which is the first name.
    static func ownCopy(of rows: [SyncRow], me: String, partner: String) throws -> (Board, [SyncRow]) {
        var copy = rows.compactMap { row -> SyncRow? in
            guard row.personal || row.payload != nil else { return nil }
            var row = row
            if !row.personal {
                row.cloud = nil
                row.itemBase = nil
            }
            return row
        }
        var board = try decode(copy)
        board.household.first = me
        board.household.second = partner
        copy = try encode(board, previous: copy)
        return (board, copy)
    }

    private static func privateFirst<T: Identifiable>(_ items: [T], _ personal: KeyPath<T, Bool>) -> [T] {
        var kept = [T.ID: Int]()
        var result = [T]()
        for item in items {
            if let index = kept[item.id] {
                if item[keyPath: personal] { result[index] = item }
            } else {
                kept[item.id] = result.count
                result.append(item)
            }
        }
        return result
    }
}

/// Sort keys for list items that change as little as possible.
///
/// Items are stored with a number, not their index. When the order changes, the
/// longest run of items whose previous keys are still in increasing order keeps
/// them; only the others get new keys between their neighbours. Moving one item
/// therefore rewrites one record, and two people reordering different items
/// rarely touch the same record.
enum StableOrder {
    static func keys(for previous: [Double?]) -> [Double] {
        let count = previous.count
        guard count > 0 else { return [] }
        // Longest strictly increasing run of existing keys (O(n²) is fine for a list).
        var length = [Int](repeating: 0, count: count)
        var parent = [Int](repeating: -1, count: count)
        var best = -1
        for i in 0..<count {
            guard let key = previous[i] else { continue }
            length[i] = 1
            for j in 0..<i where previous[j].map({ $0 < key }) == true && length[j] + 1 > length[i] {
                length[i] = length[j] + 1
                parent[i] = j
            }
            if best < 0 || length[i] > length[best] { best = i }
        }
        var kept = Set<Int>()
        var index = best
        while index >= 0 {
            kept.insert(index)
            index = parent[index]
        }

        var result = [Double](repeating: 0, count: count)
        var start = 0
        while start < count {
            if kept.contains(start) {
                result[start] = previous[start]!
                start += 1
                continue
            }
            var end = start
            while end < count && !kept.contains(end) { end += 1 }
            let gap = end - start
            let low = start > 0 ? result[start - 1] : nil
            let high = end < count ? previous[end]! : nil
            let (from, to): (Double, Double) =
                switch (low, high) {
                case let (l?, h?): (l, h)
                case let (l?, nil): (l, l + Double(gap + 1))
                case let (nil, h?): (h - Double(gap + 1), h)
                case (nil, nil): (0, Double(gap + 1))
                }
            let step = (to - from) / Double(gap + 1)
            // Halving runs out after many inserts at one spot: renumber the whole list.
            guard step > 1e-9 else { return (1...count).map(Double.init) }
            for offset in 0..<gap { result[start + offset] = from + step * Double(offset + 1) }
            start = end
        }
        return result
    }
}
