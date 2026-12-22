import XCTest

@testable import Huushold

final class CloudMergeTests: XCTestCase {
    private let time = Date(timeIntervalSinceReferenceDate: 1_000)

    private func sample() -> Board {
        var board = Board()
        board.lists = [NestList(title: "Trip", items: [ListItem(title: "Boots")])]
        return board
    }

    private func item(_ rows: [SyncRow]) throws -> SyncRow {
        try XCTUnwrap(rows.first { $0.id.hasPrefix("home-entry-") })
    }

    private func wire(_ row: SyncRow) throws -> SyncRow {
        try PropertyListDecoder().decode(SyncRow.self, from: PropertyListEncoder().encode(row))
    }

    func testIndependentEditsAndCheckSurviveSameItemConflict() throws {
        var mine = sample()
        let initial = try BoardCodec.encode(mine, previous: [], now: time)
        var partner = mine
        mine.lists[0].items[0].title = "Snow boots"
        let local = try item(BoardCodec.encode(mine, previous: initial, now: time.addingTimeInterval(3)))
        partner.lists[0].items[0].checked = true
        partner.lists[0].items[0].section = "Ella"
        let other = try item(BoardCodec.encode(partner, previous: initial, now: time.addingTimeInterval(1)))
        let merged = try BoardCodec.resolve(local, against: wire(other))
        XCTAssertEqual(merged, try BoardCodec.resolve(other, against: wire(local)))
        XCTAssertNil(merged.itemBase)
        let board = try BoardCodec.decode(initial.map { $0.id == merged.id ? merged : $0 })
        let result = try XCTUnwrap(board.lists.first?.items.first)
        XCTAssertTrue(result.checked)
        XCTAssertEqual(result.title, "Snow boots")
        XCTAssertEqual(result.section, "Ella")
    }

    func testOfflineUncheckIsIntentionalWhenPartnerDidNotEdit() throws {
        var board = sample()
        board.lists[0].items[0].checked = true
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        board.lists[0].items[0].checked = false
        let local = try item(BoardCodec.encode(board, previous: initial, now: time.addingTimeInterval(1)))
        let merged = try BoardCodec.resolve(local, against: item(initial))
        XCTAssertEqual(merged, try wire(local))
        XCTAssertNotEqual(merged.payload, try item(initial).payload)
    }

    func testScopeChangeGetsTombstoneAndCannotBeMergedAcrossZones() throws {
        var board = sample()
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        board.lists[0].personal = true
        let edited = try BoardCodec.encode(board, previous: initial, now: time.addingTimeInterval(1))
        let removed = try item(edited)
        XCTAssertNil(removed.payload)
        XCTAssertNil(removed.itemBase)
        var concurrent = try item(initial)
        concurrent.modified = removed.modified
        XCTAssertNil(try BoardCodec.resolve(concurrent, against: removed).payload)
        var personal = try XCTUnwrap(edited.first { $0.id.hasPrefix("private-entry-") })
        XCTAssertThrowsError(try BoardCodec.resolve(personal, against: removed))
        personal.id = removed.id
        XCTAssertThrowsError(try BoardCodec.resolve(personal, against: removed))
    }

    @MainActor
    func testPendingBaseStaysOnDeviceAcrossOfflineChanges() async throws {
        let store = try LocalStore(memoryOnly: true)
        var board = sample()
        let initial = try BoardCodec.encode(board, previous: [], now: time)
        board.lists[0].items[0].title = "Blue boots"
        let changed = try BoardCodec.encode(board, previous: initial, now: time.addingTimeInterval(1))
        try store.commit(changed)
        board.lists[0].items[0].detail = "Bag 1"
        try store.commit(BoardCodec.encode(board, previous: store.read(), now: time.addingTimeInterval(2)))
        let persisted = try item(store.read())
        XCTAssertEqual(persisted.itemBase, try item(initial).payload)
        XCTAssertNil(try wire(persisted).itemBase)
    }
}
