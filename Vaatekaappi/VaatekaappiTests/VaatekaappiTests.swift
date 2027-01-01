import Foundation
import Testing

@testable import Vaatekaappi

private let child = Child(name: "Testi", size: 104, shoeSize: 27)

private func garment(_ type: String, _ size: String = "104", count: Int = 1, state: Garment.State = .inUse) -> Garment {
    Garment(childID: child.id, typeID: type, size: size, count: count, state: state)
}

private func status(_ need: String, _ garments: [Garment], child: Child = child, season: Season = .winter) -> NeedStatus? {
    Wardrobe(children: [child], garments: garments).needs(for: child, in: season).first { $0.id == need }
}

struct CatalogueTests {
    @Test func idsAreUniqueAndEveryGroupHasClothes() {
        #expect(Set(ClothingType.all.map(\.id)).count == ClothingType.all.count)
        for group in ClothingGroup.allCases { #expect(!group.types.isEmpty, "\(group)") }
    }

    @Test func needsUseKnownTypesAndCountEachOnce() {
        let used = Need.all.flatMap(\.allTypes)
        for id in used { #expect(ClothingType.exists(id), "\(id)") }
        #expect(Set(used).count == used.count)
        #expect(Set(Need.all.map(\.id)).count == Need.all.count)
    }

    @Test func searchFindsByNameAndGroup() {
        #expect(ClothingType.search("toppa hanskat").map(\.id) == ["toppahanskat"])
        #expect(ClothingType.search("kengät").contains { $0.id == "sandaalit" })
    }
}

struct SizeTests {
    @Test(arguments: [
        ("98/104", 98...104), ("104", 104...104), ("EU 98-104 cm", 98...104), ("98/104 · 2-4 Y", 98...104),
        ("12–18 kk", 80...86), ("6-9 months", 68...74), ("9M", 74...74), ("4-5 v", 104...110), ("3Y", 98...98),
    ]) func body(text: String, range: ClosedRange<Int>) { #expect(Size.range(text, sizing: .body) == range) }

    @Test func sizesThatCannotBeCompared() {
        for text in ["", "M", "one size", "4"] { #expect(Size.range(text, sizing: .body) == nil, "\(text)") }
        #expect(Size.range("50", sizing: .free) == nil)
        #expect(Size.range("EU 25-27", sizing: .shoe) == 25...27)
    }

    @Test func fit() {
        #expect(child.fit(garment("housut", "98")) == .tooSmall)
        #expect(child.fit(garment("housut", "98/104")) == .fits)
        #expect(child.fit(garment("housut", "110")) == .fits)
        #expect(child.fit(garment("housut", "116")) == .later)
        #expect(child.fit(garment("lenkkarit", "26")) == .tooSmall)
        #expect(child.fit(garment("lenkkarit", "28")) == .fits)
        #expect(child.fit(garment("lenkkarit", "29")) == .later)
        #expect(child.fit(garment("talvipipo", "52")) == .unknown)
    }
}

struct NeedTests {
    @Test func onlyClothesThatFitAndAreThereCount() {
        let found = status("alushousut", [
            garment("alushousut", count: 3), garment("bokserit", "110"), garment("alushousut", "92", count: 5),
            garment("alushousut", "128", count: 5), garment("alushousut", count: 5, state: .passOn), garment("alushousut", "", state: .stored),
        ])
        #expect(found?.have == 5)
        #expect(found?.want == 8)
        #expect(found?.missing == 3)
    }

    @Test func jacketAndTrousersMakeASet() {
        let found = status("talviulkoasu", [garment("talvihaalari"), garment("talvitakki")])
        #expect(found?.have == 1)
        #expect(found?.hint == "Parista puuttuu toppahousut")
        #expect(status("talviulkoasu", [garment("talvihaalari"), garment("talvitakki"), garment("toppahousut")])?.missing == 0)
    }

    @Test func ownTargetAndNextSize() {
        var own = child
        own.targets["lenkkarit"] = 0
        #expect(status("lenkkarit", [], child: own, season: .summer)?.missing == 0)
        #expect(status("housut", [garment("housut", "104", count: 6)])?.missing == 0)
        let next = status("housut", [garment("housut", "104", count: 6)], child: child.grown)
        #expect(next?.missing == 6)
        #expect(next?.size == "110")
    }

    @Test func seasons() {
        #expect(status("talviulkoasu", [], season: .summer) == nil)
        let calendar = Calendar(identifier: .gregorian)
        let seasons = (1...12).map { Season.current(calendar.date(from: DateComponents(year: 2027, month: $0, day: 15))!, calendar: calendar) }
        #expect(seasons.map(\.rawValue) == ["winter", "winter", "winter", "midseason", "midseason", "summer", "summer", "summer", "midseason", "midseason", "winter", "winter"])
    }

    @Test func shoppingText() {
        let text = Wardrobe(children: [child]).shoppingText(for: child, in: .winter)
        #expect(text.hasPrefix("Ostettavaa: Testi, talvi\n"))
        #expect(text.contains("• Talvikengät: 1 kpl, koko 27"))
        #expect(!text.contains("Sandaalit"))
    }
}

struct GrowthTests {
    private let calendar = Calendar(identifier: .gregorian)
    private func day(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }
    private func measured(_ measurements: [BodyMeasurement], _ rhythm: MeasuringRhythm = .month) -> Child {
        Child(name: "Testi", size: 104, shoeSize: 27, measurements: measurements, rhythm: rhythm, added: day(1, 1))
    }

    @Test func sizesFromMeasurements() {
        #expect([98, 98.5, 104, 104.1, 30, 190].map { Size.body(height: $0) } == [98, 104, 104, 110, 50, 176])
        #expect([16.5, 14, 5].map { Size.shoe(foot: $0) } == [27, 23, 16])
    }

    @Test func remindersFollowTheRhythm() {
        func dates(_ child: Child, now: Date) -> [Date] { Reminder.plan(Wardrobe(children: [child]), now: now, calendar: calendar).map(\.date) }
        #expect(dates(measured([]), now: day(1, 2)) == [2, 3, 4, 5].map { day($0, 1, hour: 18) })
        #expect(dates(measured([], .twoWeeks), now: day(1, 2)).prefix(2) == [day(1, 15, hour: 18), day(1, 29, hour: 18)])
        // Measuring starts the count again, and a missed day moves to the next turn.
        #expect(dates(measured([BodyMeasurement(date: day(1, 20), height: 90)]), now: day(3, 1)).first == day(3, 20, hour: 18))
        #expect(dates(measured([], .never), now: day(1, 2)).isEmpty)
    }

    @Test func growthComesFromMeasurementsFarEnoughApart() {
        let child = measured([BodyMeasurement(date: day(1, 1), height: 100), BodyMeasurement(date: day(3, 2), height: 101.2), BodyMeasurement(date: day(3, 3), height: 101.22)])
        #expect(abs(child.growth - 0.02) < 0.0005)
        #expect(measured([]).outgrows == nil)
    }

    @Test func tellsWhenClothesAreGettingSmall() throws {
        var child = measured([BodyMeasurement(date: day(1, 1), height: 102)])
        child.id = UUID()
        func clothes(_ type: String, _ size: String, count: Int = 1) -> Garment { Garment(childID: child.id, typeID: type, size: size, count: count) }
        var wardrobe = Wardrobe(children: [child], garments: [clothes("housut", "98/104", count: 2), clothes("housut", "110"), clothes("housut", "92")])
        let found = try #require(Reminder.plan(wardrobe, now: day(1, 2), calendar: calendar).first { $0.id.hasSuffix("pieni") })
        // One centimetre at 0.55 cm a month.
        #expect(found.date == day(2, 24, hour: 18) || found.date == day(2, 25, hour: 18))
        #expect(found.body.hasPrefix("2 vaatetta on kokoa 104"))
        #expect(Reminder.child(in: found.id) == child.id)
        wardrobe.garments.removeFirst()
        #expect(!Reminder.plan(wardrobe, now: day(1, 2), calendar: calendar).contains { $0.id.hasSuffix("pieni") })
    }

    @Test func opensAChildSavedBeforeMeasuring() throws {
        let old = #"{"id":"8C5E6E0A-0D0B-4A43-9C3E-0A2B6B1F7A11","name":"A","size":98,"shoeSize":26,"targets":{}}"#
        let child = try JSONDecoder().decode(Child.self, from: Data(old.utf8))
        #expect(child.rhythm == .never)
        #expect(child.measurements.isEmpty)
    }
}

struct AITests {
    private func json(_ data: Data) throws -> [String: Any] { try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]) }

    @Test func recognitionReply() throws {
        let reply = """
            {"garments":[{"type":"talvihaalari","name":" Punainen haalari ","color":"punainen","brand":"","size":"104","condition":"worn","count":1},
            {"type":"ufo","name":"","color":"","brand":"","size":"","condition":"?","count":0}]}
            """
        let found = try Recognition.garments(from: reply, child: child.id)
        #expect(found.map(\.typeID) == ["talvihaalari", "muu"])
        #expect(found[0].name == "Punainen haalari")
        #expect(found[0].condition == .worn)
        #expect(found[1].count == 1)
        #expect(throws: AIFailure.invalidReply) { try Recognition.garments(from: "moi", child: child.id) }
    }

    @Test func recognitionRequestOffersEveryType() throws {
        let body = try json(Recognition.body(photo: Data([1, 2]), model: "gpt-x"))
        #expect(body["store"] as? Bool == false)
        #expect(body["reasoning"] == nil)
        let text = String(decoding: try JSONSerialization.data(withJSONObject: body["text"]!), as: UTF8.self)
        for type in ClothingType.all { #expect(text.contains("\"\(type.id)\"")) }
    }

    @Test func adviceSendsNoNames() throws {
        var mine = garment("housut")
        mine.name = "Testin housut"
        let text = Advice.situation(Wardrobe(children: [child], garments: [mine]), child: child, season: .winter)
        #expect(!text.contains("Testi"))
        #expect(text.contains("1 × Housut, size 104, fits, condition good"))
    }

    @Test func advicePutsUrgentFirst() throws {
        let advice = try Advice(json: """
            {"summary":"S","purchases":[{"item":"Sukat","count":2,"size":"27","urgent":false,"reason":""},{"item":"Talvikengät","count":1,"size":"27","urgent":true,"reason":""},{"item":"Pipo","count":0,"size":"","urgent":true,"reason":""}]}
            """)
        #expect(advice.purchases.map(\.item) == ["Talvikengät", "Sukat"])
    }

    @Test(arguments: [
        ("my-mac.local", "http://my-mac.local:8787/v1"), (" 192.168.1.5 ", "http://192.168.1.5:8787/v1"),
        ("http://my-mac.local:9000/", "http://my-mac.local:9000/v1"), ("http://my-mac.local:8787/v1", "http://my-mac.local:8787/v1"),
    ]) func bridgeAddress(typed: String, url: String) { #expect(Bridge.url(typed)?.absoluteString == url) }

    @Test func bridgeAddressThatIsNoAddress() {
        for typed in ["", "  ", "ftp://my-mac.local", "http://"] { #expect(Bridge.url(typed) == nil, "\(typed)") }
    }

    @Test func responseText() throws {
        let done = #"{"status":"completed","output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"{}"}]}]}"#
        #expect(try AIRequest.text(from: Data(done.utf8)) == "{}")
        let cut = done.replacingOccurrences(of: "completed", with: "incomplete")
        #expect(throws: AIFailure.invalidReply) { try AIRequest.text(from: Data(cut.utf8)) }
    }
}

@MainActor struct StoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func savesAndReopens() throws {
        let store = WardrobeStore(folder: folder)
        store.save(child)
        store.add([garment("housut"), garment("t-paita")], photo: Data([1]), thumbnail: Data([2]))
        store.addList("  Mökille ")
        let list = try #require(store.wardrobe.lists.first)
        #expect(list.name == "Mökille")
        store.setMembers([store.wardrobe.garments[0].id], of: list)
        #expect(WardrobeStore(folder: folder).wardrobe == store.wardrobe)
    }

    @Test func sharedPhotoStaysUntilTheLastGarmentGoes() throws {
        let store = WardrobeStore(folder: folder)
        store.add([garment("housut"), garment("t-paita")], photo: Data([1]), thumbnail: Data([2]))
        let photo = store.photoURL(try #require(store.wardrobe.garments[0].photoID))
        store.delete(store.wardrobe.garments[0])
        #expect(FileManager.default.fileExists(atPath: photo.path))
        store.delete(store.wardrobe.garments[0])
        #expect(!FileManager.default.fileExists(atPath: photo.path))
    }

    @Test func deletingAListKeepsTheClothes() {
        let store = WardrobeStore(folder: folder)
        store.add([garment("housut")], photo: Data(), thumbnail: Data())
        store.addList("Kierrätys")
        store.setMembers([store.wardrobe.garments[0].id], of: store.wardrobe.lists[0])
        store.delete(store.wardrobe.lists[0])
        #expect(store.wardrobe.garments.count == 1)
        #expect(store.wardrobe.garments[0].listIDs.isEmpty)
    }

    @Test func unreadableFileIsKept() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("rikki".utf8).write(to: folder.appending(path: "vaatteet.json"))
        let store = WardrobeStore(folder: folder)
        #expect(store.problem != nil)
        store.save(child)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
    }
}
