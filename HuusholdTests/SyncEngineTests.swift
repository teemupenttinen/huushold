import XCTest

@testable import Huushold

/// The rules the CKSyncEngine delegate applies, tested without iCloud.
final class SyncEngineTests: XCTestCase {
    private let time = Date(timeIntervalSinceReferenceDate: 1_000)
    private let tag = Data([1])
    private let newerTag = Data([2])

    private func task(_ board: Board, _ rows: [SyncRow]) throws -> SyncRow {
        try XCTUnwrap(rows.first { $0.id == "home-task-\(board.tasks[0].id)" })
    }

    /// A board whose rows are all on iCloud.
    private func synced(_ board: Board) throws -> [SyncRow] {
        try BoardCodec.encode(board, previous: [], now: time).map { row in
            RowSync.saved(row, cloud: tag, local: row)!
        }
    }

    private func sample() -> Board {
        var board = Board()
        board.tasks = [NestTask(title: "Book the cabin", owner: "Anna")]
        return board
    }

    func testRowsAreDirtyUntilICloudHasThem() throws {
        var board = sample()
        let fresh = try BoardCodec.encode(board, previous: [], now: time)
        XCTAssertTrue(try task(board, fresh).dirty)
        let rows = try synced(board)
        XCTAssertFalse(try task(board, rows).dirty)
        board.tasks[0].title = "Book the lake cabin"
        let edited = try task(board, BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(1)))
        XCTAssertTrue(edited.dirty)
        XCTAssertEqual(edited.cloud, tag, "the change tag carries over to the next save")
        XCTAssertEqual(edited.itemBase, try task(board, rows).payload, "the base stays the iCloud version")
    }

    func testEditWhileSaveIsInFlightIsSentAfterwards() throws {
        var board = sample()
        let rows = try synced(board)
        board.tasks[0].title = "First"
        let sent = try task(board, BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(1)))
        board.tasks[0].title = "Second"  // Edited while the first save is on its way.
        let current = try task(board, BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(2)))
        let saved = try XCTUnwrap(RowSync.saved(sent, cloud: newerTag, local: current))
        XCTAssertEqual(saved.payload, current.payload)
        XCTAssertEqual(saved.itemBase, sent.payload)
        XCTAssertEqual(saved.cloud, newerTag)
        XCTAssertTrue(saved.dirty, "the second edit is still to be sent")
    }

    func testPartnerEditArrivingDuringLocalEditKeepsBoth() throws {
        let board = sample()
        let rows = try synced(board)
        var mine = board
        mine.tasks[0].notes = "Lake side"
        let local = try task(mine, BoardCodec.encode(mine, previous: rows, now: time.addingTimeInterval(2)))
        var theirs = board
        theirs.tasks[0].owner = "Mikko"
        let server = try task(theirs, BoardCodec.encode(theirs, previous: [], now: time.addingTimeInterval(1)))

        let (row, clash) = RowSync.receive(server, cloud: newerTag, local: local)
        XCTAssertNil(clash)
        XCTAssertEqual(row.itemBase, server.payload)
        XCTAssertEqual(row.cloud, newerTag)
        XCTAssertTrue(row.dirty, "the merged version still has to be sent")
        guard case .task(let merged)? = History.decode(row.payload) else { return XCTFail() }
        XCTAssertEqual(merged.notes, "Lake side")
        XCTAssertEqual(merged.owner, "Mikko")
    }

    func testCleanRowTakesTheICloudVersion() throws {
        let board = sample()
        let rows = try synced(board)
        var theirs = board
        theirs.tasks[0].title = "Renamed"
        let server = try task(theirs, BoardCodec.encode(theirs, previous: [], now: time.addingTimeInterval(1)))
        let (row, clash) = RowSync.receive(server, cloud: newerTag, local: try task(board, rows))
        XCTAssertNil(clash)
        XCTAssertEqual(row.payload, server.payload)
        XCTAssertFalse(row.dirty)
    }

    func testSameFieldClashIsReportedAndTheOtherVersionCanBeRestored() throws {
        let board = sample()
        let rows = try synced(board)
        var mine = board
        mine.tasks[0].title = "Mine"
        let local = try task(mine, BoardCodec.encode(mine, previous: rows, now: time.addingTimeInterval(1)))
        var theirs = board
        theirs.tasks[0].title = "Theirs"
        let server = try task(theirs, BoardCodec.encode(theirs, previous: [], now: time.addingTimeInterval(5)))

        let (row, maybeClash) = RowSync.receive(server, cloud: newerTag, local: local)
        let clash = try XCTUnwrap(maybeClash)
        XCTAssertFalse(clash.keptMine)
        XCTAssertEqual(clash.fields, ["task._0.title"])
        XCTAssertEqual(clash.dropped, local.payload)
        XCTAssertEqual(row.payload, server.payload)

        let (entry, notice) = try XCTUnwrap(History.clash(clash, merged: row, me: "Anna", partner: "Mikko"))
        XCTAssertFalse(entry.personal)
        XCTAssertEqual(entry.summary, "and Mikko changed the task “Theirs” at the same time (title), Mikko’s version was kept")
        XCTAssertTrue(notice.contains("Yours is in History"))
        var restored = theirs
        XCTAssertTrue(History.restore(entry, in: &restored))
        XCTAssertEqual(restored.tasks[0].title, "Mine")
    }

    /// Both edit the task from `base`; this device's edit is older, so the partner's is kept.
    private func clash(_ base: Board, mine: (inout NestTask) -> Void, theirs: (inout NestTask) -> Void) throws
        -> (entry: HistoryEntry, board: Board)
    {
        let rows = try synced(base)
        var local = base
        mine(&local.tasks[0])
        let localRow = try task(local, BoardCodec.encode(local, previous: rows, now: time.addingTimeInterval(1)))
        var remote = base
        theirs(&remote.tasks[0])
        let server = try task(remote, BoardCodec.encode(remote, previous: [], now: time.addingTimeInterval(5)))
        let (row, found) = RowSync.receive(server, cloud: newerTag, local: localRow)
        let entry = try XCTUnwrap(History.clash(XCTUnwrap(found), merged: row, me: "Anna", partner: "Mikko")).entry
        var merged = base
        guard case .task(let t)? = History.decode(row.payload) else { throw XCTSkip("no task") }
        merged.tasks[0] = t
        return (entry, merged)
    }

    func testRestoringAClashPutsBackOnlyTheClashingField() throws {
        let (entry, merged) = try clash(
            sample(),
            mine: { $0.title = "Mine"; $0.notes = "Lake side" },
            theirs: { $0.title = "Theirs"; $0.due = self.time })
        var board = merged
        XCTAssertEqual(board.tasks[0].title, "Theirs")
        XCTAssertEqual(board.tasks[0].notes, "Lake side")
        board.tasks[0].owner = "Mikko"  // Changed after the clash.
        XCTAssertTrue(History.restore(entry, in: &board))
        XCTAssertEqual(board.tasks[0].title, "Mine", "the clashing field comes back")
        XCTAssertEqual(board.tasks[0].due, time, "the partner's other change stays")
        XCTAssertEqual(board.tasks[0].notes, "Lake side")
        XCTAssertEqual(board.tasks[0].owner, "Mikko", "later edits stay")
    }

    func testRestoringAStepClashChangesOnlyThatStep() throws {
        var base = sample()
        base.tasks[0].steps = [WorkStep(title: "Call", owner: "Anna"), WorkStep(title: "Pay", owner: "Anna")]
        let (entry, merged) = try clash(
            base,
            mine: { $0.steps[0].title = "Call the owner" },
            theirs: { $0.steps[0].title = "Email the owner"; $0.steps[1].done = true })
        XCTAssertEqual(entry.fields?.count, 1)
        XCTAssertTrue(entry.fields?[0].contains("steps[") == true)
        var board = merged
        XCTAssertTrue(History.restore(entry, in: &board))
        XCTAssertEqual(board.tasks[0].steps.map(\.title), ["Call the owner", "Pay"])
        XCTAssertTrue(board.tasks[0].steps[1].done, "the other step keeps the partner's tick")
    }

    func testRestoringAClashOfARemovedRecordBringsBackTheWholeVersion() throws {
        let (entry, merged) = try clash(
            sample(), mine: { $0.title = "Mine" }, theirs: { $0.title = "Theirs" })
        var board = merged
        board.tasks = []  // Deleted since.
        XCTAssertNil(History.clashVersion(entry, board: board))
        XCTAssertTrue(History.restore(entry, in: &board))
        XCTAssertEqual(board.tasks.first?.title, "Mine")
    }

    func testLeavingWithACopyMakesTheHouseholdYourOwn() throws {
        // Mikko owns the household; Anna joined and now leaves with a copy.
        var board = Board(household: Household(first: "Mikko", second: "Anna"))
        board.tasks = [NestTask(title: "Shared", owner: "Mikko"), NestTask(title: "Gone", owner: "Anna")]
        let legacy = try SyncRow.legacy(.memory(Memory(text: "Anna's note", personal: true)))
        let rows = try synced(board) + [legacy]
        board.tasks.removeLast()
        let current = try BoardCodec.encode(board, previous: rows, now: time.addingTimeInterval(1)).map { row in
            RowSync.saved(row, cloud: tag, local: row)!
        }
        XCTAssertTrue(current.contains { $0.payload == nil }, "a synced deletion marker")

        let (copy, copied) = try BoardCodec.ownCopy(of: current, me: "Anna", partner: "Mikko")
        XCTAssertEqual(copy.household.first, "Anna")
        XCTAssertEqual(copy.household.second, "Mikko")
        XCTAssertEqual(copy.tasks.map(\.title), ["Shared"])
        XCTAssertTrue(copy.memories.isEmpty)
        XCTAssertEqual(copied.filter(\.personal), current.filter(\.personal))
        XCTAssertFalse(copied.contains { $0.payload == nil }, "markers aren't carried into the new zone")
        for row in copied {
            if row.personal {
                XCTAssertEqual(row.cloud, tag, "private items stay where they are")
                XCTAssertFalse(row.dirty)
            } else {
                XCTAssertNil(row.cloud, "household items upload again as new records")
                XCTAssertTrue(row.dirty)
            }
        }
    }

    func testConflictHistoryNamesTheWinnerForBothReaders() throws {
        let board = sample()
        let row = try task(board, synced(board))
        let clash = BoardCodec.Clash(record: row.id, fields: ["task._0.title"], keptMine: true, dropped: row.payload)
        let result = try XCTUnwrap(History.clash(clash, merged: row, me: "Anna", partner: "Mikko"))
        XCTAssertTrue(result.entry.summary.contains("Anna’s version was kept"))
        XCTAssertTrue(result.notice.contains("Your version was kept"))
        XCTAssertFalse(result.entry.personal)
    }

    func testHouseholdHistoryRejectsAnEmbeddedLegacyVersion() throws {
        var board = sample()
        var hidden = board.tasks[0]
        hidden.personal = true
        hidden.title = "Old personal version"
        let entry = HistoryEntry(
            at: time, author: "Anna", record: "home-task-\(hidden.id)", kind: .edited, summary: "edited",
            before: try SyncRow.legacy(.task(hidden)).payload, after: nil, personal: false)
        XCTAssertFalse(History.canRestore(entry))
        XCTAssertFalse(History.restore(entry, in: &board))
        XCTAssertEqual(board.tasks[0].title, "Book the cabin")
    }

    func testLegacyClashCannotBeSharedInHistory() throws {
        let row = try SyncRow.legacy(.task(NestTask(title: "Gift", owner: "Anna", personal: true)))
        let clash = BoardCodec.Clash(record: row.id, fields: ["task._0.title"], keptMine: true, dropped: nil)
        XCTAssertNil(History.clash(clash, merged: row, me: "Anna", partner: "Mikko"))
    }

    func testDifferentFieldsAreNoClash() throws {
        let board = sample()
        let rows = try synced(board)
        var mine = board
        mine.tasks[0].title = "Mine"
        let local = try task(mine, BoardCodec.encode(mine, previous: rows, now: time.addingTimeInterval(1)))
        var theirs = board
        theirs.tasks[0].due = time
        let server = try task(theirs, BoardCodec.encode(theirs, previous: [], now: time.addingTimeInterval(5)))
        XCTAssertNil(RowSync.receive(server, cloud: newerTag, local: local).clash)
    }

    func testDeleteAgainstEditIsAClash() throws {
        let original = sample()
        let rows = try synced(original)
        let key = try task(original, rows).id
        var mine = original
        mine.tasks = []
        let local = try XCTUnwrap(
            BoardCodec.encode(mine, previous: rows, now: time.addingTimeInterval(1)).first { $0.id == key })
        XCTAssertNil(local.payload)
        var theirs = original
        theirs.tasks[0].title = "Renamed"  // Later than the deletion.
        let server = try task(theirs, BoardCodec.encode(theirs, previous: [], now: time.addingTimeInterval(5)))
        let (row, clash) = RowSync.receive(server, cloud: newerTag, local: local)
        XCTAssertEqual(clash?.fields, ["record"])
        XCTAssertEqual(row.payload, server.payload, "the later edit wins over the earlier deletion")
    }

    func testExpiredDeletionMarkersAreRemoved() {
        let now = time.addingTimeInterval(RowSync.markerLife + 10)
        let old = SyncRow(id: "home-task-a", modified: time, personal: false, payload: nil, itemBase: nil, cloud: tag)
        let recent = SyncRow(id: "home-task-b", modified: now, personal: false, payload: nil, itemBase: nil, cloud: tag)
        let local = SyncRow(id: "home-task-c", modified: time, personal: false, payload: nil)
        let unsent = SyncRow(id: "home-task-d", modified: time, personal: false, payload: nil, itemBase: Data([9]), cloud: tag)
        let live = SyncRow(id: "home-task-e", modified: time, personal: false, payload: Data([3]), itemBase: Data([3]), cloud: tag)
        let (delete, drop) = RowSync.expired([old, recent, local, unsent, live], now: now)
        XCTAssertEqual(delete.map(\.id), ["home-task-a"])
        XCTAssertEqual(Set(drop), ["home-task-a", "home-task-c"])
    }

    func testHistoryKeepsSnapshotsForThirtyDaysWithinABudget() {
        let now = time.addingTimeInterval(60 * 24 * 3600)
        func entry(_ age: TimeInterval, _ size: Int) -> HistoryEntry {
            HistoryEntry(
                at: now.addingTimeInterval(-age), author: "Anna", record: "home-task-x", kind: .edited,
                summary: "edited", before: Data(count: size), after: nil, personal: false)
        }
        let history = [
            entry(10, 1000), entry(20, History.snapshotBudget), entry(30, 1000),
            entry(History.snapshotLife + 10, 1000), entry(History.retention + 10, 10),
        ]
        let trimmed = History.trim(history, now: now)
        XCTAssertEqual(trimmed.count, 4, "entries past retention go")
        XCTAssertNotNil(trimmed[0].before)
        XCTAssertNil(trimmed[1].before, "over the byte budget")
        XCTAssertNotNil(trimmed[2].before)
        XCTAssertNil(trimmed[3].before, "older than 30 days keeps only its description")
        XCTAssertFalse(History.canRestore(trimmed[3]))
    }
}
