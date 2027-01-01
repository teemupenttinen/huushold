import Foundation

extension Guide {
    /// Nothing but perhaps the home's own notes.
    var isBlank: Bool { take.isEmpty && steps.isEmpty && kid.isEmpty }
    /// There's a shorter way, and it leaves something out.
    var hasQuick: Bool { steps.contains(where: \.quick) && !steps.allSatisfy(\.quick) }
}

extension Routine {
    /// Saves edited instructions. Only the parts that were changed are written, so what the other one
    /// changed meanwhile stays, and so do the home's own notes.
    mutating func apply(_ edited: Guide, changedFrom original: Guide?) {
        let before = original ?? Guide()
        var result = guide ?? Guide()
        if edited.take != before.take { result.take = edited.take }
        if edited.steps != before.steps { result.steps = edited.steps }
        if edited.kid != before.kid { result.kid = edited.kid }
        guide = result.isBlank && result.own.isEmpty ? nil : result
    }
}
