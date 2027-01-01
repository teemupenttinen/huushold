import Foundation

struct Child: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name = ""
    var birthday: Date?
    /// Clothing size in centimetres, such as 104.
    var size = 98
    /// European shoe size.
    var shoeSize = 26
    /// How many of each need the family wants, when it differs from the suggestion.
    var targets: [String: Int] = [:]
    var measurements: [BodyMeasurement] = []
    var rhythm = MeasuringRhythm.month
    var added = Date.now

    /// The same child one size up, for buying ahead.
    var grown: Child {
        var child = self
        child.size += 6
        child.shoeSize += 1
        return child
    }

    func fit(_ garment: Garment) -> Fit {
        let type = garment.type
        guard let range = Size.range(garment.size, sizing: type.sizing) else { return .unknown }
        let (mine, room) = type.sizing == .shoe ? (shoeSize, 1) : (size, 6)
        if range.upperBound < mine { return .tooSmall }
        return range.lowerBound > mine + room ? .later : .fits
    }
}

extension Child {
    /// A child saved before measuring was added has no measurements and gets no reminders until they're turned on.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        birthday = try values.decodeIfPresent(Date.self, forKey: .birthday)
        size = try values.decode(Int.self, forKey: .size)
        shoeSize = try values.decode(Int.self, forKey: .shoeSize)
        targets = try values.decode([String: Int].self, forKey: .targets)
        measurements = try values.decodeIfPresent([BodyMeasurement].self, forKey: .measurements) ?? []
        rhythm = try values.decodeIfPresent(MeasuringRhythm.self, forKey: .rhythm) ?? .never
        added = try values.decodeIfPresent(Date.self, forKey: .added) ?? .now
    }
}

struct Garment: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var childID: UUID
    var typeID = ClothingType.other.id
    var name = ""
    var color = ""
    var brand = ""
    /// As it reads on the label: "98/104", "27" or "12–18 kk".
    var size = ""
    /// Several alike in one photo, such as five pairs of socks.
    var count = 1
    var condition = Condition.good
    var state = State.inUse
    var notes = ""
    /// Several garments can be in the same photo.
    var photoID: UUID?
    var listIDs: Set<UUID> = []
    var added = Date.now

    var type: ClothingType { .named(typeID) }
    var title: String { name.isEmpty ? type.name : name }

    enum Condition: String, Codable, CaseIterable, Identifiable, Sendable {
        case new, good, worn
        var id: String { rawValue }
        var name: String {
            switch self {
            case .new: "Uusi"
            case .good: "Hyvä"
            case .worn: "Kulunut"
            }
        }
    }

    enum State: String, Codable, CaseIterable, Identifiable, Sendable {
        case inUse, stored, outgrown, passOn, broken
        var id: String { rawValue }
        var name: String {
            switch self {
            case .inUse: "Käytössä"
            case .stored: "Varastossa"
            case .outgrown: "Pieneksi jäänyt"
            case .passOn: "Myyntiin tai kiertoon"
            case .broken: "Rikki"
            }
        }
        /// Whether the child still has it to wear.
        var isAvailable: Bool { self == .inUse || self == .stored }
    }

    func matches(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        let fields = [name, type.name, type.group.name, color, brand, size, notes]
        return words.allSatisfy { word in fields.contains { $0.localizedCaseInsensitiveContains(word) } }
    }
}

struct ClothesList: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
}

struct Wardrobe: Codable, Equatable, Sendable {
    var children: [Child] = []
    var garments: [Garment] = []
    var lists: [ClothesList] = []

    /// Clothes still in use or stored that the child has grown out of.
    func outgrown(_ child: Child) -> [Garment] {
        garments.filter { $0.childID == child.id && $0.state.isAvailable && child.fit($0) == .tooSmall }
    }

    /// Clothes whose missing size makes the shopping list less exact.
    func withoutSize(_ child: Child) -> [Garment] {
        garments.filter { $0.childID == child.id && $0.state.isAvailable && $0.type.sizing != .free && child.fit($0) == .unknown }
    }
}
