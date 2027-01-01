import Foundation

/// Every kind of children's clothing the app knows. The AI picks from this list, and so does the type picker.
struct ClothingType: Identifiable, Hashable, Sendable {
    /// Saved with each garment and sent to the AI, so an id must never change.
    let id: String
    let name: String
    let group: ClothingGroup
    let sizing: Sizing

    /// What the number on the label measures.
    enum Sizing: Sendable { case body, shoe, free }

    static let other = all.first { $0.id == "muu" }!
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func named(_ id: String) -> ClothingType { byID[id] ?? other }
    static func exists(_ id: String) -> Bool { byID[id] != nil }

    static func search(_ text: String) -> [ClothingType] {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return all }
        return all.filter { type in
            words.allSatisfy { type.name.localizedCaseInsensitiveContains($0) || type.group.name.localizedCaseInsensitiveContains($0) }
        }
    }
}

enum ClothingGroup: String, CaseIterable, Identifiable, Sendable {
    case baby, underwear, socks, tops, warmTops, bottoms, dresses, night, layers, winter, midseason, rain
    case shoes, hats, hands, swim, sport, party, accessories, other

    var id: String { rawValue }

    var name: String {
        switch self {
        case .baby: "Vauvan perusvaatteet"
        case .underwear: "Alusvaatteet"
        case .socks: "Sukat ja sukkahousut"
        case .tops: "Paidat"
        case .warmTops: "Neuleet ja hupparit"
        case .bottoms: "Housut ja hameet"
        case .dresses: "Mekot ja kokoasut"
        case .night: "Yövaatteet"
        case .layers: "Kerrastot ja välikerrokset"
        case .winter: "Talviulkovaatteet"
        case .midseason: "Välikausi ja kevyet takit"
        case .rain: "Sade- ja kuravaatteet"
        case .shoes: "Kengät"
        case .hats: "Päähineet ja kaulurit"
        case .hands: "Käsineet"
        case .swim: "Uima- ja UV-vaatteet"
        case .sport: "Urheiluvaatteet"
        case .party: "Juhlavaatteet"
        case .accessories: "Asusteet"
        case .other: "Muut"
        }
    }

    var icon: String {
        switch self {
        case .baby: "stroller"
        case .underwear, .tops: "tshirt"
        case .socks: "shoeprints.fill"
        case .warmTops: "tshirt.fill"
        case .bottoms: "figure.walk"
        case .dresses: "figure.dress.line.vertical.figure"
        case .night: "moon.zzz"
        case .layers: "square.3.layers.3d"
        case .winter: "snowflake"
        case .midseason: "wind"
        case .rain: "cloud.rain"
        case .shoes: "shoe"
        case .hats: "sun.max"
        case .hands: "hand.raised"
        case .swim: "figure.pool.swim"
        case .sport: "figure.run"
        case .party: "party.popper"
        case .accessories: "eyeglasses"
        case .other: "hanger"
        }
    }

    var types: [ClothingType] { ClothingType.all.filter { $0.group == self } }
}

extension ClothingType {
    static let all: [ClothingType] = [
        make(.baby, .body, [
            ("body-pitka", "Pitkähihainen body"), ("body-lyhyt", "Lyhythihainen body"), ("body-hihaton", "Hihaton body"),
            ("kietaisubody", "Kietaisubody"), ("potkuhousut", "Potkuhousut"), ("puolipotkuhousut", "Puolipotkuhousut"),
            ("potkupuku", "Potkupuku"), ("vauvan-haalari", "Vauvan sisähaalari"), ("kietaisupaita", "Kietaisupaita"),
        ]),
        make(.baby, .free, [
            ("vauvan-myssy", "Vauvan myssy"), ("tumput", "Vauvan tumput"), ("ruokalappu", "Ruokalappu tai kuolalappu"),
        ]),
        make(.underwear, .body, [
            ("alushousut", "Alushousut"), ("bokserit", "Bokserit"), ("aluspaita", "Aluspaita"), ("alustoppi", "Alustoppi tai toppiliivit"),
            ("harjoitushousut", "Harjoitteluhousut kuivaksi opetteluun"),
        ]),
        make(.socks, .shoe, [
            ("sukat", "Sukat"), ("nilkkasukat", "Nilkkasukat"), ("polvisukat", "Polvisukat"), ("villasukat", "Villasukat"),
            ("jarrusukat", "Jarrusukat"),
        ]),
        make(.socks, .body, [("sukkahousut", "Sukkahousut")]),
        make(.tops, .body, [
            ("t-paita", "T-paita"), ("toppi", "Toppi tai hihaton paita"), ("pikeepaita", "Pikeepaita"),
            ("pitkahihainen", "Pitkähihainen paita"), ("poolopaita", "Poolopaita"), ("kauluspaita", "Kauluspaita"), ("tunika", "Tunika"),
        ]),
        make(.warmTops, .body, [
            ("huppari", "Huppari"), ("collegepaita", "Collegepaita"), ("neulepaita", "Neulepaita"), ("neuletakki", "Neuletakki"),
            ("neuleliivi", "Neuleliivi"),
        ]),
        make(.bottoms, .body, [
            ("housut", "Housut"), ("collegehousut", "Collegehousut"), ("farkut", "Farkut"), ("leggingsit", "Leggingsit"),
            ("lappuhaalari", "Lappuhaalari"), ("vuorihousut", "Vuorelliset housut"), ("shortsit", "Shortsit"), ("caprit", "Caprihousut"),
            ("hame", "Hame"), ("housuhame", "Shortsihame"),
        ]),
        make(.dresses, .body, [
            ("mekko", "Mekko"), ("kesamekko", "Kesämekko"), ("liivimekko", "Liivimekko"), ("jumpsuit", "Haalariasu"),
            ("kesahaalari", "Kesähaalari tai playsuit"),
        ]),
        make(.night, .body, [
            ("pyjama", "Pyjama"), ("yopuku", "Yöpuku tai unipotkupuku"), ("yopaita", "Yöpaita"), ("aamutakki", "Aamutakki tai kylpytakki"),
        ]),
        make(.night, .free, [("unipussi", "Unipussi")]),
        make(.layers, .body, [
            ("kerrasto", "Aluskerrasto"), ("kerrastopaita", "Kerrastopaita"), ("kerrastohousut", "Kerrastohousut"),
            ("valikerroshaalari", "Fleece- tai villahaalari"), ("fleecetakki", "Fleecetakki"), ("villatakki", "Villafleece- tai villatakki"),
            ("fleecehousut", "Fleecehousut"), ("villahousut", "Villahousut"),
        ]),
        make(.winter, .body, [
            ("talvihaalari", "Talvihaalari"), ("talvitakki", "Talvitakki"), ("toppahousut", "Toppahousut"), ("toppaliivi", "Toppaliivi"),
            ("laskettelutakki", "Laskettelutakki"), ("lasketteluhousut", "Lasketteluhousut"),
        ]),
        make(.winter, .free, [("lampopussi", "Lämpöpussi vaunuihin")]),
        make(.midseason, .body, [
            ("valikausihaalari", "Välikausihaalari"), ("valikausitakki", "Välikausitakki"), ("valikausihousut", "Välikausihousut"),
            ("softshellhaalari", "Softshell-haalari"), ("softshelltakki", "Softshell-takki"), ("softshellhousut", "Softshell-housut"),
            ("kevyttoppatakki", "Kevyttoppatakki"), ("tuulitakki", "Tuulitakki tai kesätakki"), ("farkkutakki", "Farkkutakki"),
        ]),
        make(.rain, .body, [
            ("kurahaalari", "Kurahaalari"), ("sadetakki", "Sadetakki"), ("kurahousut", "Kura- tai sadehousut"), ("sadeviitta", "Sadeviitta"),
        ]),
        make(.shoes, .shoe, [
            ("lenkkarit", "Lenkkarit"), ("tennarit", "Tennarit"), ("ensikengat", "Ensiaskelkengät"), ("valikausikengat", "Välikausikengät"),
            ("talvikengat", "Talvikengät"), ("talvisaappaat", "Talvisaappaat"), ("kumisaappaat", "Kumisaappaat"),
            ("vuorikumisaappaat", "Vuorelliset kumisaappaat"), ("sandaalit", "Sandaalit"), ("crocsit", "Pistokkaat ja crocsit"),
            ("uimakengat", "Uimakengät"), ("sisakengat", "Sisäkengät"), ("tossut", "Tossut"), ("juhlakengat", "Juhlakengät"),
            ("urheilukengat", "Sisäpeli- ja lajikengät"), ("nappikset", "Nappulakengät"), ("luistimet", "Luistimet"),
            ("hiihtomonot", "Hiihtomonot"), ("topposet", "Töppöset"), ("vauvan-tossut", "Vauvan tossut"),
        ]),
        make(.hats, .free, [
            ("talvipipo", "Talvipipo"), ("kyparamyssy", "Kypärämyssy"), ("karvalakki", "Karvalakki"), ("ohut-pipo", "Ohut pipo"),
            ("panta", "Panta"), ("lippis", "Lippis"), ("aurinkohattu", "Aurinkohattu"), ("sadehattu", "Sadehattu"),
            ("kauluri", "Kauluri"), ("tuubihuivi", "Tuubihuivi"), ("kaulahuivi", "Kaulahuivi"),
        ]),
        make(.hands, .free, [
            ("toppahanskat", "Toppahanskat"), ("toppakintaat", "Toppakintaat"), ("villalapaset", "Villalapaset"), ("lapaset", "Ohuet lapaset"),
            ("sormikkaat", "Sormikkaat"), ("kurahanskat", "Kurahanskat"),
        ]),
        make(.swim, .body, [
            ("uimapuku", "Uimapuku"), ("bikinit", "Bikinit"), ("uimahousut", "Uimahousut"), ("uimashortsit", "Uimashortsit"),
            ("uimavaippa", "Uimavaippa"), ("uv-puku", "UV-puku"), ("uv-paita", "UV-paita"),
        ]),
        make(.swim, .free, [("uimalakki", "Uimalakki"), ("uv-hattu", "UV-hattu"), ("rantapyyhe", "Pyyheviitta")]),
        make(.sport, .body, [
            ("urheilupaita", "Urheilupaita"), ("urheiluhousut", "Urheiluhousut"), ("urheilushortsit", "Urheilushortsit"),
            ("verkkatakki", "Verkkatakki"), ("peliasu", "Peliasu"), ("voimistelupuku", "Tanssi- tai voimistelupuku"),
            ("hiihtopuku", "Hiihtopuku"), ("kamppailupuku", "Kamppailulajin puku"),
        ]),
        make(.sport, .shoe, [("urheilusukat", "Urheilusukat")]),
        make(.party, .body, [
            ("juhlamekko", "Juhlamekko"), ("puku", "Puku"), ("juhlapaita", "Juhlapaita"), ("juhlahousut", "Juhlahousut"),
            ("juhlahame", "Juhlahame"), ("pikkutakki", "Pikkutakki tai liivi"), ("kastemekko", "Kastemekko"), ("kansallispuku", "Kansallispuku"),
        ]),
        make(.accessories, .free, [
            ("vyo", "Vyö"), ("henkselit", "Henkselit"), ("rusetti", "Rusetti tai solmio"), ("aurinkolasit", "Aurinkolasit"),
            ("hiuspanta", "Hiuspanta tai hiuskoriste"), ("saarystimet", "Säärystimet"), ("heijastinliivi", "Heijastinliivi"), ("reppu", "Reppu tai laukku"),
        ]),
        make(.other, .body, [("naamiaisasu", "Naamiaisasu"), ("esiliina", "Esiliina tai maalausasu"), ("muu", "Muu vaate")]),
    ].flatMap { $0 }

    private static func make(_ group: ClothingGroup, _ sizing: Sizing, _ entries: [(String, String)]) -> [ClothingType] {
        entries.map { ClothingType(id: $0.0, name: $0.1, group: group, sizing: sizing) }
    }
}
