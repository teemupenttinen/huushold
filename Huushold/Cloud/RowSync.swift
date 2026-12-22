import Foundation

/// How a local row changes when iCloud reports something. Kept free of CloudKit
/// types so the rules can be tested without an iCloud account.
///
/// `itemBase` always holds the payload iCloud last confirmed. A row whose payload
/// differs from it has an unsent change (`dirty`). Merges run on the main actor
/// against the rows as they are at that moment, so an edit made while a request
/// is in flight is merged too instead of being overwritten.
enum RowSync {
    /// Deletion markers are kept this long, then deleted from iCloud for good. A
    /// device that was offline longer than this simply sees the record disappear.
    static let markerLife: TimeInterval = 30 * 24 * 3600

    /// A version arrived from iCloud (fetched, or returned with a save conflict).
    static func receive(_ server: SyncRow, cloud: Data?, local: SyncRow?) -> (row: SyncRow, clash: BoardCodec.Clash?) {
        var incoming = server
        incoming.itemBase = server.payload
        incoming.cloud = cloud
        guard let local, local.dirty, local.id == server.id else { return (incoming, nil) }
        // This device has an unsent change: merge it with the partner's against
        // the version both last saw.
        guard let merged = try? BoardCodec.merged(local, against: server) else { return (incoming, nil) }
        var row = merged.row
        row.itemBase = server.payload
        row.cloud = cloud
        return (row, merged.clash)
    }

    /// iCloud saved `sent`. The local row may have changed again meanwhile; it then stays dirty.
    static func saved(_ sent: SyncRow, cloud: Data?, local: SyncRow?) -> SyncRow? {
        guard var local, local.id == sent.id else { return nil }
        local.itemBase = sent.payload
        local.cloud = cloud
        return local
    }

    /// Deletion markers that every device has had time to see, and markers that
    /// never left this device. Both can go; the first also from iCloud.
    static func expired(_ rows: [SyncRow], now: Date = .now) -> (delete: [SyncRow], drop: [String]) {
        var delete = [SyncRow]()
        var drop = [String]()
        for row in rows where row.payload == nil {
            if row.cloud == nil {
                drop.append(row.id)
            } else if !row.dirty, now.timeIntervalSince(row.modified) > markerLife {
                delete.append(row)
                drop.append(row.id)
            }
        }
        return (delete, drop)
    }
}
