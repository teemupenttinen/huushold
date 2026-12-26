import CloudKit
import CryptoKit
import Foundation
import Observation

/// The local store, as the sync engine sees it. Everything runs on the main actor,
/// so a merge always sees the latest local edits.
@MainActor
protocol CloudReplica: AnyObject {
    var cloudRows: [SyncRow] { get }
    /// Replace rows, or remove them (nil), after iCloud reported changes.
    func cloudChanged(_ changes: [String: SyncRow?], clashes: [BoardCodec.Clash])
    /// Sync can't continue without the user deciding (their iCloud data was deleted).
    func cloudPaused(_ reason: String)
}

/// Syncs the local rows with iCloud through `CKSyncEngine`.
///
/// One engine per database: the private database holds the owner's `Household`
/// zone and everyone's own `Personal` zone; a participant reaches the owner's
/// `Household` through the shared database. Each engine keeps its change tokens
/// on disk, so a launch downloads only what changed, and it sends local changes
/// as they happen. One HuusholdRow record per row, with an encrypted body.
@MainActor @Observable
final class CloudService: CKSyncEngineDelegate {
    private static let household = "Household"
    private static let personal = "Personal"
    private static let recordType = "HuusholdRow"
    private static let field = "body"
    private let identifier = Bundle.main.object(forInfoDictionaryKey: "HuusholdCloudContainer") as? String ?? ""
    @ObservationIgnored private(set) lazy var container = CKContainer(identifier: identifier)
    private(set) var status = String(localized: "On this iPhone")
    /// Rows too large for iCloud. They stay on this iPhone; the rest keeps syncing.
    private(set) var tooLarge = Set<String>()
    var isConfigured: Bool { identifier.hasPrefix("iCloud.") && !identifier.contains("$(") }
    var isParticipant: Bool { binding?.owner != nil }
    var isJoining: Bool { binding?.importPending == true }
    var isRunning: Bool { !engines.isEmpty }
    /// The owner stopped sharing, removed the household or removed this person.
    private(set) var householdGone = false

    // Keep routing information separate from syncable user records. A lost
    // share must never send a local copy to another owner's database.
    private struct Binding: Codable {
        let account: String
        let container: String
        var owner: String?
        var importPending = false
        /// The household zone's name. Nil is `Household`. Someone who leaves a shared
        /// household and keeps a copy gets a new zone, so the copy never mixes with
        /// an older household still in their own iCloud.
        var zone: String? = nil
    }

    private let bindingURL = URL.applicationSupportDirectory.appending(path: "HuusholdCloudBinding.plist")
    private var binding: Binding?
    private var invalidBinding = false
    private var working = false
    @ObservationIgnored private weak var replica: CloudReplica?
    @ObservationIgnored private var engines = [CKDatabase.Scope: CKSyncEngine]()
    @ObservationIgnored private var recordNames = [String: String]()

    init() {
        do {
            let data = try Data(contentsOf: bindingURL)
            binding = try PropertyListDecoder().decode(Binding.self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            // First launch. Bind only on an explicit request to use iCloud.
        } catch {
            invalidBinding = true
            status = CloudIssue.bindingUnavailable.localizedDescription
        }
    }

    private func persist(_ selection: Binding) throws {
        try FileManager.default.createDirectory(
            at: bindingURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListEncoder().encode(selection).write(
            to: bindingURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
        binding = selection
    }

    private func operation<T>(_ progress: String, _ body: (Binding) async throws -> T) async throws -> T {
        guard !working else { throw CloudIssue.busy }
        working = true
        defer { working = false }
        status = progress
        do {
            guard isConfigured else { throw CloudIssue.unconfigured }
            guard !invalidBinding else { throw CloudIssue.bindingUnavailable }
            guard try await container.accountStatus() == .available else { throw CloudIssue.unavailable }
            let account = try await container.userRecordID().recordName
            let selection = binding ?? Binding(account: account, container: identifier)
            guard selection.account == account, selection.container == identifier else {
                throw CloudIssue.accountChanged
            }
            if binding == nil { try persist(selection) }
            return try await body(selection)
        } catch {
            status = error.localizedDescription
            throw error
        }
    }

    // MARK: Zones and records

    private var householdZone: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: householdName, ownerName: binding?.owner ?? CKCurrentUserDefaultName)
    }
    private var householdName: String { binding?.zone ?? Self.household }
    private static func isHousehold(_ name: String) -> Bool {
        name == household || name.hasPrefix("\(household)-")
    }
    private var personalZone: CKRecordZone.ID { CKRecordZone.ID(zoneName: Self.personal) }

    /// The engine and zone a row belongs to. Personal rows always stay in the
    /// user's own private database, even after joining someone's household.
    private func route(_ row: SyncRow) -> (CKDatabase.Scope, CKRecord.ID) {
        let zone = row.personal ? personalZone : householdZone
        let scope: CKDatabase.Scope = row.personal || !isParticipant ? .private : .shared
        return (scope, CKRecord.ID(recordName: recordName(row.id), zoneID: zone))
    }

    /// Record IDs from iCloud can spell the owner of a private zone differently
    /// (the default owner name or the user's record name), so compare by name.
    private static func same(_ a: CKRecord.ID, _ b: CKRecord.ID) -> Bool {
        a.recordName == b.recordName && a.zoneID.zoneName == b.zoneID.zoneName
    }

    private func recordName(_ id: String) -> String {
        if let name = recordNames[id] { return name }
        let name = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        recordNames[id] = name
        return name
    }

    /// Whether a zone seen through this engine holds Huushold data for this device.
    private func accepts(_ zone: CKRecordZone.ID, scope: CKDatabase.Scope) -> Bool {
        switch scope {
        case .private:
            // A participant's own old Household zone is not imported.
            zone.zoneName == Self.personal || (zone.zoneName == householdName && !isParticipant)
        case .shared:
            isParticipant && zone.zoneName == householdName && zone.ownerName == binding?.owner
        default: false
        }
    }

    private static func decode(_ record: CKRecord, personal: Bool) -> SyncRow? {
        // The body and the name's hash say it's one of ours, whatever the record type was called when it was made.
        guard let data: Data = record.encryptedValues[field],
            let row = try? PropertyListDecoder().decode(SyncRow.self, from: data),
            row.personal == personal, row.id.hasPrefix(personal ? "private-" : "home-"),
            SHA256.hash(data: Data(row.id.utf8)).map({ String(format: "%02x", $0) }).joined()
                == record.recordID.recordName
        else { return nil }
        return row
    }

    private static func archive(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    private static func unarchive(_ data: Data?, id: CKRecord.ID) -> CKRecord? {
        guard let data, let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        guard let record = CKRecord(coder: coder), same(record.recordID, id) else { return nil }
        return record
    }

    // MARK: Starting and stopping

    private func stateURL(_ scope: CKDatabase.Scope) -> URL {
        URL.applicationSupportDirectory.appending(path: "HuusholdSync-\(scope == .shared ? "shared" : "private").plist")
    }

    /// Start the engines once per launch. Later calls return at once.
    func start(_ replica: CloudReplica) async throws {
        self.replica = replica
        guard engines.isEmpty else { return }
        let known = FileManager.default.fileExists(atPath: stateURL(.private).path())
            && (!isParticipant || FileManager.default.fileExists(atPath: stateURL(.shared).path()))
        if known, binding != nil, !invalidBinding, isConfigured {
            // Synced here before: the zones exist. Start without the network so
            // offline edits are queued and go out once the phone is back online.
            // The engine reports an account switch itself.
            engines[.private] = makeEngine(container.privateCloudDatabase, scope: .private)
            if isParticipant { engines[.shared] = makeEngine(container.sharedCloudDatabase, scope: .shared) }
            queue(replica.cloudRows)
            return
        }
        try await operation(String(localized: "Connecting to iCloud…")) { selection in
            let own = container.privateCloudDatabase
            let privateZone = try await ensurePrivateZone(personalZone)
            guard privateZone.share == nil else { throw CloudIssue.unexpectedShare }
            if !isParticipant { try await ensurePrivateZone(householdZone) }
            guard engines.isEmpty else { return }
            engines[.private] = makeEngine(own, scope: .private)
            if isParticipant { engines[.shared] = makeEngine(container.sharedCloudDatabase, scope: .shared) }
            status = String(localized: "Syncing with iCloud…")
        }
        // Rows changed before sync was on, or while it was off.
        queue(replica.cloudRows)
    }

    private func makeEngine(_ database: CKDatabase, scope: CKDatabase.Scope) -> CKSyncEngine {
        let saved = (try? Data(contentsOf: stateURL(scope))).flatMap {
            try? PropertyListDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
        }
        return CKSyncEngine(CKSyncEngine.Configuration(database: database, stateSerialization: saved, delegate: self))
    }

    /// Stop syncing. With `forget`, the next start downloads everything again.
    func stop(forget: Bool = false) {
        engines.removeAll()
        if forget {
            for scope in [CKDatabase.Scope.private, .shared] { try? FileManager.default.removeItem(at: stateURL(scope)) }
        }
    }

    /// Download what changed, then upload what's waiting.
    func refresh() async throws {
        do {
            for engine in engines.values { try await engine.fetchChanges() }
            for engine in engines.values { try await engine.sendChanges() }
            if engines.isEmpty { return }
            status = tooLarge.isEmpty ? String(localized: "Synced with iCloud") : CloudIssue.tooLarge.localizedDescription
        } catch {
            status = error.localizedDescription
            throw error
        }
    }

    /// Upload these rows if they have unsent changes.
    func queue(_ rows: [SyncRow]) {
        for row in rows where row.dirty {
            if isJoining && !row.personal { continue }
            let (scope, id) = route(row)
            engines[scope]?.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        }
    }

    /// Delete these rows' records from iCloud.
    func delete(_ rows: [SyncRow]) {
        for row in rows {
            let (scope, id) = route(row)
            engines[scope]?.state.add(pendingRecordZoneChanges: [.deleteRecord(id)])
        }
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard let scope = engines.first(where: { $0.value === syncEngine })?.key else { return }
        switch event {
        case .stateUpdate(let update):
            if let data = try? PropertyListEncoder().encode(update.stateSerialization) {
                try? data.write(to: stateURL(scope), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        case .accountChange(let change):
            switch change.changeType {
            case .signIn: break
            default:
                stop()
                status = CloudIssue.accountChanged.localizedDescription
            }
        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions where accepts(deletion.zoneID, scope: scope) {
                zoneRemoved(deletion.zoneID, scope: scope, reset: deletion.reason == .encryptedDataReset)
            }
        case .fetchedRecordZoneChanges(let changes):
            fetched(changes, scope: scope, engine: syncEngine)
        case .sentRecordZoneChanges(let sent):
            self.sent(sent, scope: scope, engine: syncEngine)
        case .sentDatabaseChanges(let sent):
            if !sent.failedZoneSaves.isEmpty { status = CloudIssue.unavailable.localizedDescription }
        case .willFetchChanges, .willSendChanges:
            status = String(localized: "Syncing with iCloud…")
        case .didFetchChanges, .didSendChanges:
            status = tooLarge.isEmpty ? String(localized: "Synced with iCloud") : CloudIssue.tooLarge.localizedDescription
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard let scope = engines.first(where: { $0.value === syncEngine })?.key, let replica else { return nil }
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !pending.isEmpty else { return nil }
        var rows = [String: SyncRow]()
        for row in replica.cloudRows { rows[recordName(row.id)] = row }

        var saves = [CKRecord]()
        var deletes = [CKRecord.ID]()
        var bytes = 0
        for change in pending {
            if saves.count + deletes.count >= 200 { break }
            switch change {
            case .saveRecord(let id):
                // Drop changes that no longer apply: the row is gone, already sent,
                // belongs elsewhere, or is part of an old household while joining.
                guard accepts(id.zoneID, scope: scope), let row = rows[id.recordName], row.dirty,
                    Self.same(route(row).1, id), !(isJoining && !row.personal),
                    let body = try? PropertyListEncoder().encode(row)
                else {
                    syncEngine.state.remove(pendingRecordZoneChanges: [change])
                    continue
                }
                guard body.count < 900_000 else {
                    // Too big for one record. It stays on this iPhone; the rest keeps syncing.
                    tooLarge.insert(row.id)
                    syncEngine.state.remove(pendingRecordZoneChanges: [change])
                    continue
                }
                if bytes + body.count > 1_500_000 && !saves.isEmpty { break }  // The rest goes in the next batch.
                tooLarge.remove(row.id)
                let record = Self.unarchive(row.cloud, id: id) ?? CKRecord(recordType: Self.recordType, recordID: id)
                record.encryptedValues[Self.field] = body
                saves.append(record)
                bytes += body.count
            case .deleteRecord(let id):
                deletes.append(id)
            @unknown default:
                syncEngine.state.remove(pendingRecordZoneChanges: [change])
            }
        }
        guard !saves.isEmpty || !deletes.isEmpty else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(recordsToSave: saves, recordIDsToDelete: deletes, atomicByZone: false)
    }

    // MARK: Applying iCloud's answers

    /// Collects row changes and applies them to the replica in one step.
    private struct Changes {
        var current: [String: SyncRow]
        var updated = [String: SyncRow?]()
        var clashes = [BoardCodec.Clash]()
        var resend = [CKRecord.ID]()

        func row(_ id: String) -> SyncRow? {
            if let pending = updated[id] { return pending }
            return current[id]
        }
    }

    private func changes() -> Changes {
        Changes(current: Dictionary((replica?.cloudRows ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
    }

    private func commit(_ changes: Changes, engine: CKSyncEngine) {
        if !changes.updated.isEmpty { replica?.cloudChanged(changes.updated, clashes: changes.clashes) }
        if !changes.resend.isEmpty {
            engine.state.add(pendingRecordZoneChanges: changes.resend.map { .saveRecord($0) })
        }
    }

    private func receive(_ record: CKRecord, into changes: inout Changes, scope: CKDatabase.Scope) {
        guard accepts(record.recordID.zoneID, scope: scope),
            let server = Self.decode(record, personal: record.recordID.zoneID.zoneName == Self.personal)
        else { return }  // Unreadable records are skipped, never imported or deleted.
        let (row, clash) = RowSync.receive(server, cloud: Self.archive(record), local: changes.row(server.id))
        changes.updated[row.id] = row
        if let clash { changes.clashes.append(clash) }
        if row.dirty { changes.resend.append(route(row).1) }
    }

    private func fetched(_ fetched: CKSyncEngine.Event.FetchedRecordZoneChanges, scope: CKDatabase.Scope, engine: CKSyncEngine) {
        var changes = changes()
        for modification in fetched.modifications { receive(modification.record, into: &changes, scope: scope) }
        if !fetched.deletions.isEmpty {
            var byName = [String: String]()
            for id in changes.current.keys { byName[recordName(id)] = id }
            for deletion in fetched.deletions where accepts(deletion.recordID.zoneID, scope: scope) {
                // An expired deletion marker was removed for good.
                if let id = byName[deletion.recordID.recordName] { changes.updated[id] = .some(nil) }
            }
        }
        commit(changes, engine: engine)
    }

    private func sent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, scope: CKDatabase.Scope, engine: CKSyncEngine) {
        var changes = changes()
        for record in sent.savedRecords {
            guard let row = Self.decode(record, personal: record.recordID.zoneID.zoneName == Self.personal),
                let saved = RowSync.saved(row, cloud: Self.archive(record), local: changes.row(row.id))
            else { continue }
            changes.updated[row.id] = saved
            // Edited again while this save was in flight: send the newer version too.
            if saved.dirty { changes.resend.append(route(saved).1) }
        }
        for failure in sent.failedRecordSaves {
            let id = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // The partner saved first. Merge their version with ours and try again.
                if let server = failure.error.serverRecord { receive(server, into: &changes, scope: scope) }
            case .zoneNotFound:
                if scope == .private {
                    // Recreate the zone. The old change tag belongs to the deleted
                    // zone: without clearing it the save fails as an unknown record.
                    engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: id.zoneID))])
                    forget(id, in: &changes)
                } else {
                    lostHousehold()
                }
            case .unknownItem:
                // The record is gone from iCloud, most likely an expired deletion
                // marker. A deletion stays deleted; a live row is uploaded again
                // rather than lost.
                if let row = row(named: id.recordName, in: changes) {
                    if row.payload == nil {
                        changes.updated[row.id] = .some(nil)
                    } else {
                        forget(id, in: &changes)
                    }
                }
            case .quotaExceeded:
                status = CloudIssue.quota.localizedDescription
                changes.resend.append(id)
            case .limitExceeded:
                if let row = row(named: id.recordName, in: changes) { tooLarge.insert(row.id) }
                status = CloudIssue.tooLarge.localizedDescription
            case .userDeletedZone where scope == .private:
                zoneRemoved(id.zoneID, scope: scope, reset: false)
                return
            case .permissionFailure, .participantMayNeedVerification, .userDeletedZone:
                lostHousehold()
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited,
                .notAuthenticated, .operationCancelled, .batchRequestFailed, .accountTemporarilyUnavailable:
                // Temporary: the engine retries with back-off.
                changes.resend.append(id)
            default:
                // Anything else would fail the same way again. The row stays marked
                // as unsent and is retried after the next edit or launch.
                status = String(localized: "Some changes couldn’t be saved to iCloud (\(failure.error.code.rawValue)).")
            }
        }
        for (id, error) in sent.failedRecordDeletes where error.code != .unknownItem {
            engine.state.add(pendingRecordZoneChanges: [.deleteRecord(id)])
        }
        commit(changes, engine: engine)
    }

    private func row(named name: String, in changes: Changes) -> SyncRow? {
        guard let id = changes.current.keys.first(where: { recordName($0) == name }) else { return nil }
        return changes.row(id)
    }

    /// Upload a row again as a new record, without its stale change tag.
    private func forget(_ id: CKRecord.ID, in changes: inout Changes) {
        guard var row = row(named: id.recordName, in: changes) else { return }
        row.cloud = nil
        row.itemBase = nil
        changes.updated[row.id] = row
        if row.dirty { changes.resend.append(id) }
    }

    /// A zone this device syncs was removed from iCloud.
    private func zoneRemoved(_ zone: CKRecordZone.ID, scope: CKDatabase.Scope, reset: Bool) {
        guard let replica else { return }
        if scope == .shared {
            // The owner stopped sharing or removed the household. Keep the local copy.
            lostHousehold()
            return
        }
        guard reset else {
            // The user deleted Huushold's iCloud data (Settings → iCloud). Respect that:
            // don't upload it again on our own. The copy on this iPhone stays, and
            // turning iCloud sync back on uploads it.
            stop(forget: true)
            replica.cloudPaused(
                String(localized: "Huushold’s iCloud data was deleted, so iCloud sync is off. Everything is still on this iPhone; turn sync on again to upload it."))
            var cleared = [String: SyncRow?]()
            for var row in replica.cloudRows {
                row.cloud = nil
                row.itemBase = nil
                cleared[row.id] = row
            }
            replica.cloudChanged(cleared, clashes: [])
            return
        }
        // The encryption keys were reset (the account was recovered): upload again.
        var updated = [String: SyncRow?]()
        var rows = [SyncRow]()
        for var row in replica.cloudRows where accepts(zone, scope: scope) && route(row).1.zoneID.zoneName == zone.zoneName {
            row.cloud = nil
            row.itemBase = nil
            updated[row.id] = row
            rows.append(row)
        }
        replica.cloudChanged(updated, clashes: [])
        engines[.private]?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zone))])
        queue(rows)
    }

    // MARK: Sharing

    func makeShare() async throws -> CKShare {
        try await operation(String(localized: "Preparing invitation…")) { selection in
            guard selection.owner == nil else { throw CloudIssue.ownerOnly }
            let db = container.privateCloudDatabase
            let id = CKRecordZone.ID(zoneName: householdName)
            let zone = try await ensurePrivateZone(id)
            guard zone.capabilities.contains(.zoneWideSharing) else { throw CloudIssue.invalidInvitation }
            let result: CKRecord
            if let existing = zone.share {
                result = try await db.record(for: existing.recordID)
            } else {
                let share = CKShare(recordZoneID: id)
                share.publicPermission = .none
                share[CKShare.SystemFieldKey.title] = String(localized: "Our household in Huushold")
                result = try await db.save(share)
            }
            guard let share = result as? CKShare else { throw CloudIssue.invalidInvitation }
            status = String(localized: "Household ready to share")
            return share
        }
    }

    func accept(_ metadata: CKShare.Metadata) async throws {
        try await operation(String(localized: "Joining household…")) { current in
            guard metadata.containerIdentifier == identifier,
                metadata.share.recordID.recordName == CKRecordNameZoneWideShare,
                Self.isHousehold(metadata.share.recordID.zoneID.zoneName),
                metadata.share.publicPermission == .none,
                metadata.participantRole == .privateUser,
                metadata.participantPermission == .readWrite
            else {
                throw CloudIssue.invalidInvitation
            }
            let share: CKShare
            switch metadata.participantStatus {
            case .pending: share = try await container.accept(metadata)
            case .accepted: share = metadata.share
            default: throw CloudIssue.invalidInvitation
            }
            let owner = share.recordID.zoneID.ownerName
            let zone = share.recordID.zoneID.zoneName
            guard owner != CKCurrentUserDefaultName, owner != current.account else {
                throw CloudIssue.invalidInvitation
            }
            if owner != current.owner || zone != householdName {
                var next = current
                next.owner = owner
                next.zone = zone == Self.household ? nil : zone
                next.importPending = true
                householdGone = false
                try persist(next)
                // The shared database is new to this device: download it from the start.
                engines.removeAll()
                try? FileManager.default.removeItem(at: stateURL(.shared))
            }
            status = isJoining ? String(localized: "Downloading household…") : String(localized: "Household connected")
        }
    }

    private func lostHousehold() {
        householdGone = true
        status = CloudIssue.householdGone.localizedDescription
    }

    /// Stop being part of the owner's household. Best effort on iCloud: removing
    /// the shared zone from the shared database leaves the share; when the owner
    /// already stopped sharing, there's nothing left to leave. The household then
    /// lives in a new zone of this person's own iCloud, if they keep a copy.
    func leave() async throws {
        guard var current = binding, current.owner != nil else { return }
        let shared = householdZone
        engines.removeAll()
        _ = try? await container.sharedCloudDatabase.deleteRecordZone(withID: shared)
        current.owner = nil
        current.importPending = false
        current.zone = "\(Self.household)-\(UUID().uuidString)"
        try persist(current)
        householdGone = false
        // Forget both positions: the next start creates the new zone and uploads.
        for scope in [CKDatabase.Scope.private, .shared] { try? FileManager.default.removeItem(at: stateURL(scope)) }
        status = String(localized: "On this iPhone")
    }

    /// Called only after the new household has been committed to the local store.
    func finishJoining() {
        guard var current = binding, current.importPending else { return }
        current.importPending = false
        do {
            try persist(current)
        } catch {
            status = CloudIssue.bindingUnavailable.localizedDescription
        }
    }

    @discardableResult
    private func ensurePrivateZone(_ id: CKRecordZone.ID) async throws -> CKRecordZone {
        let db = container.privateCloudDatabase
        do {
            return try await db.recordZone(for: id)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .unknownItem {
            return try await db.save(CKRecordZone(zoneID: id))
        }
    }
}

enum CloudIssue: LocalizedError {
    case unconfigured, unavailable, accountChanged, bindingUnavailable, busy
    case ownerOnly, invalidInvitation, unexpectedShare, invalidRow, tooLarge, householdGone, quota

    var errorDescription: String? {
        switch self {
        case .unconfigured: String(localized: "This build does not have an iCloud container. Your changes stay on this iPhone.")
        case .unavailable: String(localized: "Check that you’re signed in to iCloud and iCloud Drive is enabled.")
        case .accountChanged: String(localized: "Sign in with the original iCloud account to sync this household.")
        case .bindingUnavailable: String(localized: "Huushold couldn’t verify the household on this iPhone. Sync is paused.")
        case .busy: String(localized: "Another iCloud update is in progress. Try again shortly.")
        case .ownerOnly: String(localized: "Only the household owner can invite someone.")
        case .invalidInvitation: String(localized: "Open an invitation to edit a household in Huushold.")
        case .unexpectedShare: String(localized: "Your personal zone is shared. Sync is paused to protect private data.")
        case .invalidRow: String(localized: "Huushold couldn’t verify a record. Sync is paused.")
        case .tooLarge: String(localized: "Synced · An item is too large for iCloud and stays on this iPhone. Shorten it to sync it.")
        case .householdGone:
            String(localized: "This household is no longer shared with you. Your copy stays on this iPhone. You can leave it in Household settings.")
        case .quota: String(localized: "Your iCloud storage is full. Changes stay on this iPhone until there’s space.")
        }
    }
}
