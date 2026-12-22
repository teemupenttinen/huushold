import Foundation

extension BoardCodec {
    /// Resolve concurrent edits to the same record field by field.
    ///
    /// Every row keeps the version it was last synced at (`itemBase`, named
    /// before this applied to all records). A three-way merge against that base
    /// keeps both partners' changes when they touched different fields: Anna
    /// moves the due date while Mikko renames the task, and both stand. Only a
    /// field both changed to different values falls back to the newer write.
    /// Arrays of objects with an `id` (task steps) merge element by element.
    static func resolve(_ local: SyncRow, against remote: SyncRow) throws -> SyncRow {
        try merged(local, against: remote).row
    }

    /// A change both partners made to the same field, where one of them was dropped.
    struct Clash: Equatable {
        /// The record key.
        var record: String
        /// The fields both changed, for example `title`. `record` when one deleted what the other edited.
        var fields: [String]
        /// Whether this device's version of those fields was kept.
        var keptMine: Bool
        /// The version that wasn't kept, so it can be restored from History.
        var dropped: Data?
    }

    /// Like `resolve`, and also reports a field both sides changed to different values.
    static func merged(_ local: SyncRow, against remote: SyncRow) throws -> (row: SyncRow, clash: Clash?) {
        guard local.id == remote.id, local.personal == remote.personal else { throw CloudIssue.invalidRow }
        let newer = prefersLocal(local, over: remote)
        var winner = newer ? local : remote
        winner.itemBase = nil
        winner.cloud = nil
        guard local.payload != remote.payload else { return (winner, nil) }
        guard let base = local.itemBase else { return (winner, nil) }
        if base == local.payload { return (remote, nil) }
        if base == remote.payload {
            // Only this device changed it.
            var row = local
            row.itemBase = nil
            row.cloud = nil
            if !newer { row.modified = remote.modified.addingTimeInterval(0.001) }
            return (row, nil)
        }
        // Both changed it. One deleted it while the other edited it: the newer wins.
        guard let left = local.payload, let right = remote.payload else {
            return (winner, Clash(record: local.id, fields: ["record"], keptMine: newer, dropped: newer ? remote.payload : local.payload))
        }

        // A record this version can't read falls back to the newer write.
        guard let original = try? JSONSerialization.jsonObject(with: base),
            let mine = try? JSONSerialization.jsonObject(with: left),
            let theirs = try? JSONSerialization.jsonObject(with: right),
            case let clashes = JSONMerge.Clashes(),
            let combined = JSONMerge.merge(original, mine, theirs, preferMine: newer, clashes: clashes),
            let json = try? JSONSerialization.data(withJSONObject: combined),
            let piece = try? JSONDecoder().decode(Piece.self, from: json),
            piece.key == local.id, piece.identity.1 == local.personal
        else {
            return (winner, Clash(record: local.id, fields: ["record"], keptMine: newer, dropped: newer ? remote.payload : local.payload))
        }
        let clash = clashes.paths.isEmpty
            ? nil : Clash(record: local.id, fields: clashes.paths, keptMine: newer, dropped: newer ? remote.payload : local.payload)

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(piece)
        if data == right { return (remote, clash) }
        if data == left && newer { return (winner, clash) }
        winner.payload = data
        winner.modified = max(local.modified, remote.modified).addingTimeInterval(0.001)
        return (winner, clash)
    }

    // Deterministic ties prevent two devices rewriting a row indefinitely.
    private static func prefersLocal(_ local: SyncRow, over server: SyncRow) -> Bool {
        if local.modified != server.modified { return local.modified > server.modified }
        switch (local.payload, server.payload) {
        case (nil, .some): return true
        case (.some(let lhs), .some(let rhs)): return rhs.lexicographicallyPrecedes(lhs)
        default: return false
        }
    }
}

/// Three-way merge of JSON values (objects, arrays, scalars).
enum JSONMerge {
    /// Collects the paths where both sides changed a value differently.
    final class Clashes {
        var paths: [String] = []
    }

    static func merge(
        _ base: Any?, _ mine: Any?, _ theirs: Any?, preferMine: Bool, clashes: Clashes? = nil, path: String = ""
    ) -> Any? {
        if same(mine, theirs) { return mine }
        if same(base, mine) { return theirs }
        if same(base, theirs) { return mine }
        // Both sides changed this value differently.
        if let m = mine as? [String: Any], let t = theirs as? [String: Any] {
            let b = base as? [String: Any] ?? [:]
            var result = [String: Any]()
            for key in Set(m.keys).union(t.keys).union(b.keys).sorted() {
                let inner = path.isEmpty ? key : "\(path).\(key)"
                if let value = merge(b[key], m[key], t[key], preferMine: preferMine, clashes: clashes, path: inner) {
                    result[key] = value
                }
            }
            return result
        }
        if let m = mine as? [Any], let t = theirs as? [Any],
            let merged = mergeByID(base as? [Any], m, t, preferMine, clashes, path)
        {
            return merged
        }
        clashes?.paths.append(path)
        return preferMine ? mine : theirs
    }

    /// Merge arrays whose elements are objects with an `id`. Returns nil for other arrays.
    private static func mergeByID(
        _ base: [Any]?, _ mine: [Any], _ theirs: [Any], _ preferMine: Bool, _ clashes: Clashes?, _ path: String
    ) -> [Any]? {
        func keyed(_ array: [Any]) -> [(String, Any)]? {
            var result = [(String, Any)]()
            for element in array {
                guard let object = element as? [String: Any], let id = object["id"] as? String else { return nil }
                result.append((id, element))
            }
            return result
        }
        guard let m = keyed(mine), let t = keyed(theirs), let b = keyed(base ?? []) else { return nil }
        let before = Dictionary(b, uniquingKeysWith: { first, _ in first })
        let left = Dictionary(m, uniquingKeysWith: { first, _ in first })
        let right = Dictionary(t, uniquingKeysWith: { first, _ in first })
        // The newer side decides the order; the other side's additions follow.
        let order = (preferMine ? m + t : t + m).map(\.0)
        var seen = Set<String>()
        var result = [Any]()
        for id in order where seen.insert(id).inserted {
            let old = before[id]
            switch (left[id], right[id]) {
            case (nil, nil): continue
            case (let kept?, nil), (nil, let kept?):
                // Removed on one side: the removal stands unless the other side edited it.
                if let old, same(old, kept) { continue }
                result.append(kept)
            case (let l?, let r?):
                // `steps[<id>].done` names the element, so a restore can find it again.
                if let value = merge(old, l, r, preferMine: preferMine, clashes: clashes, path: "\(path)[\(id)]") {
                    result.append(value)
                }
            }
        }
        return result
    }

    static func same(_ lhs: Any?, _ rhs: Any?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case (let l?, let r?): return (l as? NSObject)?.isEqual(r) ?? false
        default: return false
        }
    }
}
