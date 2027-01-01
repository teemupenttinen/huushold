import Foundation

enum Season: String, CaseIterable, Identifiable, Sendable {
    case winter, midseason, summer

    var id: String { rawValue }

    var name: String {
        switch self {
        case .winter: "Talvi"
        case .midseason: "Välikausi"
        case .summer: "Kesä"
        }
    }

    /// Roughly by the weather in southern Finland.
    static func current(_ date: Date = .now, calendar: Calendar = Calendar(identifier: .gregorian)) -> Season {
        switch calendar.component(.month, from: date) {
        case 11, 12, 1, 2, 3: .winter
        case 6, 7, 8: .summer
        default: .midseason
        }
    }
}

/// Something a child needs a number of, whichever kinds of clothes cover it.
struct Need: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let seasons: Set<Season>
    /// Suggested number for a baby (up to size 80), a small child (up to 116) and a schoolchild. A starting point to adjust.
    let baby: Int
    let small: Int
    let big: Int
    let types: [String]
    /// Two-piece alternatives, such as a winter jacket with padded trousers. One of each makes a set.
    var pair: Pair?

    struct Pair: Hashable, Sendable {
        let top: [String]
        let bottom: [String]
        let topName: String
        let bottomName: String
    }

    var allTypes: [String] { types + (pair.map { $0.top + $0.bottom } ?? []) }
    var sizing: ClothingType.Sizing { ClothingType.named(allTypes[0]).sizing }

    func suggested(for child: Child) -> Int { child.size <= 80 ? baby : child.size <= 116 ? small : big }

    static let all: [Need] = [
        // Every day
        need("bodyt", "Bodyt", 7, 0, 0, ["body-pitka", "body-lyhyt", "body-hihaton", "kietaisubody"]),
        need("alushousut", "Alushousut", 0, 8, 8, ["alushousut", "bokserit", "harjoitushousut"]),
        need("aluspaidat", "Aluspaidat", 0, 3, 3, ["aluspaita", "alustoppi"]),
        need("sukat", "Sukat", 6, 8, 8, ["sukat", "nilkkasukat", "polvisukat", "jarrusukat"]),
        need("t-paidat", "T-paidat ja topit", 2, 6, 7, ["t-paita", "toppi", "pikeepaita"]),
        need("pitkahihaiset", "Pitkähihaiset paidat", 4, 6, 6, ["pitkahihainen", "poolopaita", "kauluspaita", "tunika", "kietaisupaita"], [.winter, .midseason]),
        need("lampimat-paidat", "Hupparit ja neuleet", 2, 3, 3, ["huppari", "collegepaita", "neulepaita", "neuletakki"]),
        need("housut", "Housut, hameet ja mekot", 6, 6, 5, [
            "housut", "collegehousut", "farkut", "leggingsit", "lappuhaalari", "vuorihousut", "hame", "mekko", "liivimekko", "jumpsuit",
            "potkuhousut", "puolipotkuhousut", "vauvan-haalari", "potkupuku",
        ]),
        need("shortsit", "Shortsit ja kesämekot", 3, 5, 5, ["shortsit", "caprit", "housuhame", "kesamekko", "kesahaalari"], [.summer]),
        need("yovaatteet", "Yöpuvut", 4, 3, 3, ["pyjama", "yopuku", "yopaita"]),
        // Cold weather
        need("sukkahousut", "Sukkahousut", 3, 3, 2, ["sukkahousut"], [.winter, .midseason]),
        need("villasukat", "Villasukat", 2, 2, 2, ["villasukat"], [.winter]),
        need("kerrastot", "Aluskerrastot", 1, 2, 2, ["kerrasto"], [.winter],
            Need.Pair(top: ["kerrastopaita"], bottom: ["kerrastohousut"], topName: "kerrastopaita", bottomName: "kerrastohousut")),
        need("valikerros", "Fleece- tai villakerros", 1, 2, 1, ["valikerroshaalari"], [.winter, .midseason],
            Need.Pair(top: ["fleecetakki", "villatakki"], bottom: ["fleecehousut", "villahousut"], topName: "fleece- tai villatakki", bottomName: "fleece- tai villahousut")),
        need("talviulkoasu", "Talvihaalari tai talvitakki ja toppahousut", 1, 2, 1, ["talvihaalari"], [.winter],
            Need.Pair(top: ["talvitakki", "laskettelutakki"], bottom: ["toppahousut", "lasketteluhousut"], topName: "talvitakki", bottomName: "toppahousut")),
        need("valikausiasu", "Välikausihaalari tai takki ja housut", 1, 1, 1, ["valikausihaalari", "softshellhaalari"], [.midseason],
            Need.Pair(top: ["valikausitakki", "softshelltakki", "kevyttoppatakki"], bottom: ["valikausihousut", "softshellhousut"], topName: "välikausitakki", bottomName: "välikausihousut")),
        need("kesatakki", "Kevyt takki", 0, 1, 1, ["tuulitakki", "farkkutakki"], [.summer]),
        need("kura-asu", "Kura- tai sadeasu", 1, 1, 1, ["kurahaalari"], [.midseason, .summer],
            Need.Pair(top: ["sadetakki"], bottom: ["kurahousut"], topName: "sadetakki", bottomName: "kura- tai sadehousut")),
        // Hats and hands
        need("talvipipot", "Talvipipot ja kypärämyssyt", 2, 2, 2, ["talvipipo", "kyparamyssy", "karvalakki"], [.winter]),
        need("ohuet-pipot", "Ohuet pipot", 2, 2, 1, ["ohut-pipo", "panta", "vauvan-myssy"], [.midseason]),
        need("kesahatut", "Aurinkohatut ja lippikset", 1, 2, 1, ["aurinkohattu", "lippis", "uv-hattu"], [.summer]),
        need("kaulurit", "Kaulurit ja huivit", 1, 2, 1, ["kauluri", "tuubihuivi", "kaulahuivi"], [.winter, .midseason]),
        need("toppakasineet", "Toppahanskat ja -kintaat", 1, 3, 2, ["toppahanskat", "toppakintaat"], [.winter]),
        need("ohuet-kasineet", "Lapaset ja sormikkaat", 1, 3, 2, ["villalapaset", "lapaset", "sormikkaat", "tumput"], [.winter, .midseason]),
        need("kurahanskat", "Kurahanskat", 0, 2, 0, ["kurahanskat"], [.midseason]),
        // Shoes
        need("topposet", "Töppöset", 1, 0, 0, ["topposet"], [.winter, .midseason]),
        need("talvikengat", "Talvikengät", 0, 1, 1, ["talvikengat", "talvisaappaat"], [.winter]),
        need("valikausikengat", "Välikausikengät", 0, 1, 1, ["valikausikengat"], [.midseason]),
        need("kumisaappaat", "Kumisaappaat", 0, 1, 1, ["kumisaappaat", "vuorikumisaappaat"], [.midseason, .summer]),
        need("lenkkarit", "Lenkkarit", 0, 1, 1, ["lenkkarit", "tennarit", "ensikengat"], [.midseason, .summer]),
        need("sandaalit", "Sandaalit", 0, 1, 1, ["sandaalit", "crocsit"], [.summer]),
        need("sisakengat", "Sisäkengät", 0, 1, 1, ["sisakengat", "tossut"]),
        // Now and then
        need("uima-asut", "Uima-asu", 1, 1, 1, ["uimapuku", "bikinit", "uimahousut", "uimashortsit"]),
        need("uv-asu", "UV-asu", 1, 1, 0, ["uv-puku", "uv-paita"], [.summer]),
        need("liikunta", "Liikuntavaatteet", 0, 0, 1, ["peliasu"], Set(Season.allCases),
            Need.Pair(top: ["urheilupaita"], bottom: ["urheiluhousut", "urheilushortsit"], topName: "urheilupaita", bottomName: "urheiluhousut")),
        need("juhlavaatteet", "Juhlavaatteet", 0, 1, 1, ["juhlamekko", "puku"], Set(Season.allCases),
            Need.Pair(top: ["juhlapaita"], bottom: ["juhlahousut", "juhlahame"], topName: "juhlapaita", bottomName: "juhlahousut tai -hame")),
    ]

    private static func need(
        _ id: String, _ name: String, _ baby: Int, _ small: Int, _ big: Int, _ types: [String],
        _ seasons: Set<Season> = Set(Season.allCases), _ pair: Pair? = nil
    ) -> Need {
        Need(id: id, name: name, seasons: seasons, baby: baby, small: small, big: big, types: types, pair: pair)
    }
}

/// How one need stands for a child in a season.
struct NeedStatus: Identifiable, Equatable, Sendable {
    let need: Need
    let have: Int
    let want: Int
    /// The size to look for in the shop.
    let size: String
    /// The half that is missing when the other half of a set is already there.
    let hint: String?

    var id: String { need.id }
    var missing: Int { max(0, want - have) }
}

extension Wardrobe {
    func needs(for child: Child, in season: Season) -> [NeedStatus] {
        var counts: [String: Int] = [:]
        for garment in garments where garment.childID == child.id && garment.state.isAvailable {
            switch child.fit(garment) {
            case .fits, .unknown: counts[garment.typeID, default: 0] += garment.count
            case .tooSmall, .later: break
            }
        }
        func total(_ types: [String]) -> Int { types.reduce(0) { $0 + counts[$1, default: 0] } }

        return Need.all.filter { $0.seasons.contains(season) }.map { need in
            var have = total(need.types)
            let want = child.targets[need.id] ?? need.suggested(for: child)
            var hint: String?
            if let pair = need.pair {
                let (top, bottom) = (total(pair.top), total(pair.bottom))
                have += min(top, bottom)
                if have < want, top != bottom { hint = "Parista puuttuu \(top > bottom ? pair.bottomName : pair.topName)" }
            }
            let size = switch need.sizing {
            case .body: "\(child.size)"
            case .shoe: "\(child.shoeSize)"
            case .free: ""
            }
            return NeedStatus(need: need, have: have, want: want, size: size, hint: hint)
        }
    }

    /// The shopping list as text, for sending to the other parent or a grandparent.
    func shoppingText(for child: Child, in season: Season) -> String {
        let lines = needs(for: child, in: season).filter { $0.missing > 0 }.map { status in
            "• \(status.need.name): \(status.missing) kpl" + (status.size.isEmpty ? "" : ", koko \(status.size)")
                + (status.hint.map { " (\($0.lowercased()))" } ?? "")
        }
        return (["Ostettavaa: \(child.name), \(season.name.lowercased())"] + lines).joined(separator: "\n")
    }
}
