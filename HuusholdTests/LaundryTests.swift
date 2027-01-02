import XCTest

@testable import Huushold

@MainActor
final class LaundryTests: XCTestCase {
    private let calendar = Calendar.current
    /// 16 December 2026 is a Wednesday.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private let all = LaundryNotices.kinds

    func testARoundFromMachineToCupboard() {
        var laundry = Laundry(owner: "Anna")
        laundry.start(by: "Anna", at: at(16, 9))
        XCTAssertEqual(laundry.ready, at(16, 11))
        laundry.setMinutes(90)
        XCTAssertEqual(laundry.ready, at(16, 10, 30))
        XCTAssertFalse(laundry.isWashed(at: at(16, 10)))
        XCTAssertTrue(laundry.isWashed(at: at(16, 10, 30)))
        XCTAssertEqual(laundry.turn(at: at(16, 10)), .hang)
        laundry.take(.hang, by: "Mikko")
        laundry.hangUp(by: "Mikko", at: at(16, 11))
        XCTAssertEqual(laundry.dry, at(17, 11))
        XCTAssertNil(laundry.turn(at: at(16, 12)))
        XCTAssertEqual(laundry.turn(at: at(17, 11)), .fold)
        laundry.putAway()
        XCTAssertEqual(laundry.stage, .none)
        XCTAssertNil(laundry.ready)
        XCTAssertTrue(laundry.steps.allSatisfy { $0.by == nil })
        XCTAssertEqual(laundry.minutes, 90, "Remembered for the next wash")
    }

    func testTheOwnerSaysWhereHelpIsWelcome() {
        var laundry = Laundry(owner: "Anna")
        laundry.take(.wash, by: "Mikko")
        XCTAssertNil(laundry.taker(of: .wash), "Washing isn’t given away to begin with")
        laundry.steps[id: .wash]?.welcome = true
        laundry.take(.wash, by: "Mikko")
        XCTAssertEqual(laundry.taker(of: .wash), "Mikko")
        laundry.giveBack(.wash, by: "Anna")
        XCTAssertEqual(laundry.taker(of: .wash), "Mikko")
        laundry.giveBack(.wash, by: "Mikko")
        XCTAssertNil(laundry.taker(of: .wash))
        laundry.take(.hang, by: "Anna")
        XCTAssertNil(laundry.taker(of: .hang), "The owner needn’t take what is already theirs")
    }

    func testOnlyTheOneWhoHelpsIsReminded() {
        var laundry = Laundry(owner: "Anna", days: [1, 3])
        let now = at(16, 9)
        XCTAssertEqual(laundry.notices(for: "Mikko", all, now: now).map(\.at), [at(17, 8), at(22, 8)])
        XCTAssertTrue(laundry.notices(for: "Anna", all, now: now).isEmpty)
        XCTAssertTrue(laundry.notices(for: "Mikko", [.laundryReady], now: now).isEmpty)

        laundry.start(by: "Anna", at: now)
        XCTAssertEqual(laundry.notices(for: "Mikko", [.laundryReady], now: now).map(\.at), [at(16, 11)])
        laundry.steps[id: .hang]?.welcome = false
        XCTAssertTrue(laundry.notices(for: "Mikko", all, now: now).isEmpty, "The owner does the hanging")
        laundry.steps[id: .hang]?.welcome = true
        laundry.hangUp(by: "Anna", at: at(16, 23))
        XCTAssertEqual(
            laundry.notices(for: "Mikko", [.laundryReady, .laundryFold], now: at(16, 23)).map(\.at), [at(18, 8)],
            "Folding waits for the morning")
    }

    func testAnAlertGoesWhenItIsDone() {
        var laundry = Laundry(owner: "Anna")
        laundry.start(by: "Anna", at: at(16, 9))
        let shown = at(16, 11), now = at(16, 11, 5)
        XCTAssertFalse(laundry.isOver(.laundryReady, at: shown, for: "Mikko", now: now))
        laundry.take(.hang, by: "Mikko")
        XCTAssertTrue(laundry.isOver(.laundryReady, at: shown, for: "Mikko", now: now))
        XCTAssertFalse(laundry.isOver(.laundryReady, at: at(16, 11, 35), for: "Mikko", now: now), "Asked to come again")
        laundry.hangUp(by: "Anna", at: now)
        XCTAssertTrue(laundry.isOver(.laundryReady, at: at(16, 11, 35), for: "Mikko", now: now), "Anna got to it first")
        XCTAssertTrue(laundry.isOver(.laundryFold, at: shown, for: "Anna", now: now))
    }

    func testTheButtonsOfAnAlert() {
        let store = NestStore(ephemeral: true)
        store.board.laundry = Laundry(owner: store.partner)
        store.board.laundry?.start(by: store.partner)
        LaundryNotices.act("laundry.take", .laundryReady, about: "", in: store)
        XCTAssertEqual(store.board.laundry?.taker(of: .hang), store.me)
        LaundryNotices.act("laundry.pass", .laundryReady, about: "", in: store)
        XCTAssertNil(store.board.laundry?.taker(of: .hang))
        store.board.laundry = nil
        XCTAssertTrue(LaundryNotices.isOver(.laundryReady, about: "", at: .now, in: store))
        XCTAssertTrue(LaundryNotices.plan(store, now: .now).isEmpty)
    }
}
