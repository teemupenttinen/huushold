import XCTest

@testable import Huushold

@MainActor
final class FinnishTests: XCTestCase {
    private func catalog(_ name: String) throws -> [String: [String: Any]] {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Huushold/\(name).xcstrings")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        return try XCTUnwrap(json?["strings"] as? [String: [String: Any]])
    }

    private func finnish(_ entry: [String: Any]) -> String? {
        let fi = (entry["localizations"] as? [String: Any])?["fi"] as? [String: Any]
        if let phrases = fi?["stringSet"] as? [String: Any] { return (phrases["values"] as? [String])?.first }
        return (fi?["stringUnit"] as? [String: Any])?["value"] as? String
    }

    /// The placeholders in the order of the values they show, for example ["@", "lld"].
    private func placeholders(_ text: String) -> [String] {
        var found: [Int: String] = [:]
        for match in text.replacingOccurrences(of: "%%", with: "").matches(of: /%(?:(\d+)\$)?(@|lld)/) {
            found[match.1.flatMap { Int($0) } ?? found.count + 1] = String(match.2)
        }
        return found.sorted { $0.key < $1.key }.map(\.value)
    }

    func testEveryTextIsInFinnish() throws {
        for name in ["Localizable", "InfoPlist", "AppShortcuts"] {
            for (key, entry) in try catalog(name) where entry["shouldTranslate"] as? Bool != false {
                XCTAssertFalse(finnish(entry)?.isEmpty ?? true, "\(name): \(key)")
            }
        }
    }

    /// A placeholder that's missing or of another kind would show the wrong thing or crash.
    func testFinnishTextsShowTheSameValues() throws {
        // Named by an identifier rather than the English text.
        let named = ["scope.household", "ask.add", "spoken.date"]
        for (key, entry) in try catalog("Localizable") where !named.contains(key) {
            guard let text = finnish(entry) else { continue }
            XCTAssertEqual(placeholders(text), placeholders(key), key)
        }
    }

    func testTheAppItsWidgetsAndShareSheetHaveFinnish() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url: plugins.appending(path: "HuusholdWidget.appex")))
        let share = try XCTUnwrap(Bundle(url: plugins.appending(path: "HuusholdShare.appex")))
        for bundle in [Bundle.main, widget, share] {
            let fi = try XCTUnwrap(bundle.path(forResource: "fi", ofType: "lproj").flatMap(Bundle.init(path:)))
            XCTAssertEqual(fi.localizedString(forKey: "Tasks", value: nil, table: nil), "Tehtävät")
        }
        XCTAssertEqual(AppLanguage.standard, "fi")
    }

    func testFinnishRemindersAreUnderstood() {
        let calendar = Calendar.current
        // A Wednesday at noon.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12))!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        for (text, title, due) in [
            ("Ota kakku uunista 20 minuutin päästä", "Ota kakku uunista", at(16, 12, 20)),
            ("Puolen tunnin kuluttua ripusta pyykit", "Ripusta pyykit", at(16, 12, 30)),
            ("Muistuta minua soita mummolle huomenna kello 18", "Soita mummolle", at(17, 18)),
            ("Vie roskat perjantaina klo 9.30", "Vie roskat", at(18, 9, 30)),
            ("Maksa vuokra perjantaina", "Maksa vuokra", at(18, 9)),
            ("Hae paketti keskiviikkona", "Hae paketti", at(23, 9)),
            ("Kastele kukat kahden viikon päästä", "Kastele kukat", at(30, 12)),
            ("Laita ruoka kello kuusi", "Laita ruoka", at(16, 18)),
        ] {
            let result = SpokenReminder.parse(text, now: now)
            XCTAssertEqual(result.title, title, text)
            XCTAssertEqual(result.due, due, text)
        }
        XCTAssertNil(SpokenReminder.parse("Osta maitoa", now: now).due)
    }

    func testFinnishThingsToAddAreSplit() {
        XCTAssertEqual(
            SpokenActions.items(in: "Lisää maitoa, munia ja kahvia", kind: .groceries), ["Maitoa", "Munia", "Kahvia"])
    }

    func testWhatWasSaidInFinnishIsTakenApart() throws {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12))!
        let lists = SpokenActions.lists(NestStore(ephemeral: true))
        let groceries = try XCTUnwrap(lists.first { $0.kind == .groceries })
        let found = SharedFinder.spoken(
            "Maito ja munat ovat loppu. Muista, että portin koodi on 4512. Meidän pitää soittaa putkimiehelle huomenna. Osta lahja Ellalle.",
            me: "Anna", lists: lists, now: now)
        XCTAssertEqual(
            found.map(\.title),
            ["Maito", "Munat", "Portin koodi on 4512", "Soittaa putkimiehelle", "Osta lahja Ellalle"])
        XCTAssertEqual(found.map(\.kind), [.item(groceries.id), .item(groceries.id), .memory, .task, .task])
        XCTAssertEqual(found[3].date, calendar.date(from: DateComponents(year: 2026, month: 12, day: 17)))
        let concert = try XCTUnwrap(SharedFinder.date(in: "Konsertti on perjantaina klo 17", now: now))
        XCTAssertEqual(concert.start, calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 17)))
        XCTAssertTrue(concert.timed)
    }

    func testFinnishDatesMoveToTheNextChristmas() {
        XCTAssertEqual(ListPlanning.redated("Torstai 24. joulukuuta", year: 2027), "Perjantai 24. joulukuuta")
        XCTAssertEqual(ListPlanning.redated("ke 23.12. · klo 14.00", year: 2027), "to 23.12. · klo 14.00")
        XCTAssertEqual(ListPlanning.redated("perjantaina 25.12.", year: 2027), "lauantaina 25.12.")
        XCTAssertEqual(ListPlanning.redated("Joulu 2026", year: 2027), "Joulu 2027")
    }

    func testFinnishDaysMatchTheSchedule() {
        let cake = ListItem(title: "Hae kakku", detail: "ke 23.12. · klo 14.00")
        XCTAssertTrue(ListPlanning.matches(day: "Keskiviikko 23. joulukuuta", item: cake))
        XCTAssertFalse(ListPlanning.matches(day: "Torstai 24. joulukuuta", item: cake))
        XCTAssertEqual(ListPlanning.time(in: cake.detail), "14.00")
        XCTAssertEqual(ListPlanning.packingItem(from: Memory(text: "Pakkaa autolaturi: automatkoille.")), "Autolaturi")
    }

    func testTheOnDeviceAssistantUnderstandsFinnish() {
        let board = Board.example()
        let scope = AskScope(board: board, personal: false, context: ChatContext())
        XCTAssertEqual(
            LocalAssistant.answer("Lisää varaa hammaslääkäri", scope: scope).suggestion?.lines, ["varaa hammaslääkäri"])
        XCTAssertEqual(
            LocalAssistant.answer("Luo tehtävä pese ikkunat", scope: scope).suggestion?.lines, ["pese ikkunat"])
        XCTAssertEqual(LocalAssistant.answer("Muista ovikoodi 1234", scope: scope).suggestion?.kind, .memory)
        XCTAssertEqual(LocalAssistant.answer("Muista ovikoodi 1234", scope: scope).suggestion?.lines, ["ovikoodi 1234"])
    }
}
