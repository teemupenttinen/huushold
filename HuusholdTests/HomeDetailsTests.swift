import XCTest

@testable import Huushold

@MainActor
final class HomeDetailsTests: XCTestCase {
    /// Thursday 17 December 2026 in local time.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
    private func later(_ days: Int) -> Date { Day.calendar.date(byAdding: .day, value: days, to: Day.calendar.startOfDay(for: now))! }
    private func day(_ days: Int) -> String { Day.text(later(days)) }
    private func emptyStore() -> NestStore {
        let store = NestStore(ephemeral: true)
        store.board.affairs = []
        store.board.dates = []
        store.board.tasks = []
        return store
    }

    func testPricesAsPeopleWriteThem() {
        let read: [String: Double] = [
            "264": 264, "264,50": 264.5, "264.5": 264.5, "1 200,00 €": 1200, "1\u{00A0}200,00\u{00A0}€": 1200, "1.200,00": 1200, "1,200.50": 1200.5,
            "€1,200": 1200, "1.200": 1200, "0,125": 0.125, "1.234.567": 1_234_567, "74 euroa": 74, "264,-": 264, "264,": 264,
        ]
        for (text, value) in read { XCTAssertEqual(Euros.read(text), value, text) }
        for text in ["", "about 70", "-5", "7,9 snt/kWh", ",50", "99999999"] { XCTAssertNil(Euros.read(text), text) }
        XCTAssertEqual(Euros.read(Euros.plain(1264.5)), 1264.5)
        XCTAssertEqual(Euros.plain(264), "264")
        XCTAssertEqual(Euros.plain(nil), "")
    }

    func testAMonthCountsYearlyPricesToo() {
        var board = Board()
        board.affairs = [
            Affair(group: .insurance, title: "Home", price: 264, yearly: true, owner: "Anna"), Affair(group: .bill, title: "Electricity", price: 74, owner: "Anna"),
            Affair(group: .contract, title: "Library card", owner: "Mikko"),
        ]
        XCTAssertEqual(board.monthlyCosts, 96, accuracy: 0.001)
    }

    func testItsDateComesAndGoesWithIt() {
        let store = emptyStore()
        var affair = Affair(group: .insurance, title: "Home insurance", due: day(60), owner: "Mikko")
        store.board.save(affair)
        XCTAssertEqual(store.board.dates.map(\.id), [affair.id])
        XCTAssertEqual(store.board.dates.first?.kind, .insurance)
        XCTAssertEqual(store.board.dates.first?.lead, 30)
        XCTAssertEqual(store.board.dates.first?.years, 1)

        // Another lead time given to the date itself stays when the day moves.
        store.board.dates[0].lead = 60
        var original = affair
        affair.due = day(90)
        store.board.save(affair, from: original)
        XCTAssertEqual(store.board.dates.first?.day, day(90))
        XCTAssertEqual(store.board.dates.first?.lead, 60)

        // Deleted among the dates: the affair is fine, and its next save brings the date back.
        store.board.dates = []
        original = affair
        affair.price = 264
        store.board.save(affair, from: original)
        XCTAssertEqual(store.board.affairs.first?.price, 264)
        XCTAssertEqual(store.board.dates.count, 1)

        original = affair
        affair.due = nil
        store.board.save(affair, from: original)
        XCTAssertTrue(store.board.dates.isEmpty)
        XCTAssertEqual(store.board.affairs.count, 1)

        original = affair
        affair.due = day(10)
        store.board.save(affair, from: original)
        store.board.removeAffair(affair.id)
        XCTAssertTrue(store.board.dates.isEmpty)
        XCTAssertTrue(store.board.affairs.isEmpty)
    }

    func testTheOtherOnesChangesStay() {
        let store = emptyStore()
        let original = Affair(group: .bill, title: "Electricity", price: 74, owner: "Anna")
        store.board.save(original)
        store.board.affairs[0].notes = "Meter in the hall"
        var edited = original
        edited.price = 80
        store.board.save(edited, from: original)
        XCTAssertEqual(store.board.affairs[0].notes, "Meter in the hall")
        XCTAssertEqual(store.board.affairs[0].price, 80)
        // Deleted elsewhere while editing.
        store.board.affairs = []
        edited.due = day(5)
        store.board.save(edited, from: original)
        XCTAssertTrue(store.board.affairs.isEmpty)
        XCTAssertTrue(store.board.dates.isEmpty)
    }

    func testThoseEndingSoonAndTheirTask() throws {
        let store = emptyStore()
        for days in [200, 41, 18, 46] { store.board.save(Affair(group: .contract, title: "\(days)", due: day(days), owner: "Mikko")) }
        XCTAssertEqual(store.board.affairsEndingSoon(now: now).map(\.title), ["18", "41"])
        let affair = store.board.affairs[2]
        let task = try XCTUnwrap(affair.offerTask(now: now))
        XCTAssertEqual(task.due.map(Day.text), day(4))
        XCTAssertEqual(task.owner, "Mikko")
        XCTAssertEqual(task.id, affair.offerTask(now: now)?.id)
        // Home doesn't suggest the same again.
        store.board.tasks = [task]
        let coming = try XCTUnwrap(store.board.dates[id: affair.id]?.occurrence(from: now))
        XCTAssertTrue(Horizon.isCovered(coming, among: [coming], in: store))
        // Two weeks before is already gone.
        XCTAssertEqual(Affair(group: .bill, title: "", due: day(3), owner: "Anna").offerTask(now: now)?.due.map(Day.text), day(1))
        XCTAssertEqual(Affair(group: .bill, title: "", due: day(0), owner: "Anna").offerTask(now: now)?.due.map(Day.text), day(0))
        XCTAssertNil(Affair(group: .bill, title: "", owner: "Anna").offerTask(now: now))
        // It comes round each year, like its date.
        XCTAssertEqual(Affair(group: .insurance, title: "", due: "2025-03-01", owner: "Anna").next(from: now).map(Day.text), "2027-03-01")
    }

    func testPrivateNumbersAreDropped() {
        for text in ["Asiakas 131052-308T", "010101A123N", "131052 - 308T", "Tili FI21 1234 5600 0007 85", "FI2112345600000785", "fi21 123456 00000785", "DE89 3704 0044 0532 0130 00"] {
            XCTAssertTrue(PrivateNumbers.found(in: text), text)
            XCTAssertNil(PrivateNumbers.drop(from: text).range(of: "[0-9]", options: .regularExpression), text)
        }
        let paper = "Voimassa 1.3.2026 – 28.2.2027, 264,00 €, 040 123 4567"
        XCTAssertEqual(PrivateNumbers.drop(from: paper), paper)
    }

    func testAPaperReadOnThisIPhone() throws {
        let insurance = try XCTUnwrap(
            AffairFinder.affair(
                in: "KOTIVAKUUTUS\nEsimerkki Vakuutusyhtiö Oy\nVakuutuskausi 1.3.2026 - 28.2.2027\nVuosimaksu 1 264,50 €\nOmavastuu 200 €\nVakuutuksenottaja 131052-308T",
                owner: "Anna", now: now))
        XCTAssertEqual(insurance.group, .insurance)
        XCTAssertEqual(insurance.title, "Kotivakuutus")
        XCTAssertEqual(insurance.company, "Esimerkki Vakuutusyhtiö Oy")
        XCTAssertEqual(insurance.price, 1264.5)
        XCTAssertTrue(insurance.yearly)
        XCTAssertEqual(insurance.due, "2027-02-28")
        XCTAssertTrue(insurance.missing.isEmpty)

        let bill = try XCTUnwrap(
            AffairFinder.affair(in: "Lasku\nVesilaitos\nEräpäivä 30.12.2026\nMaksettava yhteensä\n48,20 €\nSuoramaksu\nFI21 1234 5600 0007 85", owner: "Anna", now: now))
        XCTAssertEqual(bill.group, .bill)
        XCTAssertEqual(bill.price, 48.2)
        XCTAssertNil(bill.due, "The day to pay isn't the day it ends")
        XCTAssertTrue(bill.auto)

        let contract = try XCTUnwrap(
            AffairFinder.affair(in: "Sähkösopimus\nVoimassa 1.3.2027 asti\nMääräaikainen, 7,9 snt/kWh, 0,08 €/kWh\nIrtisanomisaika 2 viikkoa", owner: "Anna", now: now))
        XCTAssertEqual(contract.group, .contract)
        XCTAssertNil(contract.price, "The price of a unit isn't the price")
        XCTAssertEqual(contract.due, "2027-03-01")
        XCTAssertTrue(contract.notes.contains("Irtisanomisaika 2 viikkoa"))
        XCTAssertEqual(contract.missing.count, 2)

        XCTAssertNil(AffairFinder.affair(in: "", owner: "Anna", now: now))
        XCTAssertNil(AffairFinder.affair(in: "Hyvää joulua\nkaikille", owner: "Anna", now: now))
    }

    func testTheAnswerOfTheAI() throws {
        func answer(_ title: String, price: String = "", end: String = "", notes: String = "") -> String {
            let object: [String: Any] = ["kind": "insurance", "title": title, "company": "", "price": price, "per": "year", "end": end, "automatic": false, "notes": notes]
            return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        }
        let affair = try AffairReader.decode(answer("Home insurance", price: "264.50", end: day(70), notes: "Holder 131052-308T"), owner: "Mikko", now: now)
        XCTAssertEqual(affair.price, 264.5)
        XCTAssertTrue(affair.yearly)
        XCTAssertEqual(affair.due, day(70))
        XCTAssertEqual(affair.notes, "Holder")
        XCTAssertEqual(affair.owner, "Mikko")
        XCTAssertNil(try AffairReader.decode(answer("Home insurance", end: day(-3)), owner: "Mikko", now: now).due)
        XCTAssertFalse(try AffairReader.decode(answer("Home insurance"), owner: "Mikko", now: now).yearly)
        XCTAssertThrowsError(try AffairReader.decode(answer(""), owner: "Mikko", now: now)) { XCTAssertTrue($0 is AffairReader.Unclear) }
        XCTAssertThrowsError(try AffairReader.decode("{}", owner: "Mikko", now: now))
    }

    func testPeopleAndThePermission() {
        let store = emptyStore()
        store.board.people = []
        store.board.setup = nil
        XCTAssertEqual(store.board.membersWithoutFacts, [store.me, store.partner])
        store.board.people.append(.new(store.partner, child: false))
        XCTAssertEqual(store.board.membersWithoutFacts, [store.me])
        XCTAssertEqual(Person.new("Ella", child: true).facts.count, 4)

        XCTAssertFalse(store.board.sharesDetails)
        store.board.sharesDetails = false
        XCTAssertNil(store.board.setup)
        store.board.sharesDetails = true
        XCTAssertEqual(store.board.setup?.detailsToAI, true)
    }
}
