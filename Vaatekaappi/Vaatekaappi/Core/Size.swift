import Foundation

/// A size from a label as the numbers it covers: "98/104" is 98...104 and "27" is 27...27.
enum Size {
    static let bodySizes = Array(stride(from: 50, through: 176, by: 6))
    static let shoeSizes = Array(16...42)

    static func range(_ text: String, sizing: ClothingType.Sizing) -> ClosedRange<Int>? {
        let text = text.lowercased()
        let numbers = text.split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) }
        switch sizing {
        case .free: return nil
        case .shoe: return span(numbers.filter { (14...48).contains($0) })
        case .body:
            // Labels often give both, "98/104 · 2–4 Y". The centimetres are the more exact of the two.
            if let centimetres = span(numbers.filter { (44...188).contains($0) }) { return centimetres }
            guard let ages = span(numbers.filter { $0 <= 24 }) else { return nil }
            if text.contains("kk") || text.contains("mo") || text.contains(/\d\s*m\b/) {
                return fromMonths(ages.lowerBound)...fromMonths(ages.upperBound)
            }
            if text.contains(/\d\s*(v|y)/), ages.upperBound <= 16 {
                return fromYears(ages.lowerBound)...fromYears(ages.upperBound)
            }
            return nil
        }
    }

    private static func span(_ numbers: [Int]) -> ClosedRange<Int>? {
        guard let low = numbers.min(), let high = numbers.max() else { return nil }
        return low...high
    }

    private static func fromMonths(_ months: Int) -> Int {
        switch months {
        case ...0: 50
        case 1: 56
        case 2...3: 62
        case 4...6: 68
        case 7...9: 74
        case 10...12: 80
        case 13...18: 86
        default: 92
        }
    }

    private static func fromYears(_ years: Int) -> Int { years <= 1 ? 80 : 92 + (years - 2) * 6 }
}

enum Fit: Sendable {
    case fits, tooSmall, later
    /// The label has no size that can be compared, so it counts as fitting until someone marks it outgrown.
    case unknown
}
