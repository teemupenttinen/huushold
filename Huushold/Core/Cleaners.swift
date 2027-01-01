import Foundation

/// Cleaners people have at home.
enum Cleaner: String, CaseIterable, Identifiable {
    case dish, acid, toilet, soda
    var id: Self { self }

    var name: String {
        switch self {
        case .dish: String(localized: "Dish soap")
        case .acid: String(localized: "Bathroom cleaner")
        case .toilet: String(localized: "Toilet cleaner")
        case .soda: String(localized: "Baking soda")
        }
    }
    var about: String {
        switch self {
        case .dish: String(localized: "Such as Fairy. Takes off grease, not limescale.")
        case .acid: String(localized: "Acidic. For limescale.")
        case .toilet: String(localized: "For the inside of the toilet only.")
        case .soda: String(localized: "Scours gently.")
        }
    }

    /// Whether it can be used on a surface, and why.
    func use(on surface: Surface) -> (verdict: Verdict, why: String) {
        switch self {
        case .dish: dish(surface)
        case .acid: acid(surface)
        case .toilet: toilet(surface)
        case .soda: soda(surface)
        }
    }

    enum Verdict { case yes, care, no }

    private func dish(_ surface: Surface) -> (verdict: Verdict, why: String) {
        switch surface {
        case .tiles: (.yes, String(localized: "A drop in warm water, then rinse"))
        case .grout: (.yes, String(localized: "Rinse well"))
        case .taps: (.yes, String(localized: "Wipe dry so no marks stay"))
        case .glass: (.yes, String(localized: "Only a drop, then wipe dry"))
        case .sink: (.yes, String(localized: "Rinse"))
        case .toilet: (.care, String(localized: "Fine outside. Toilet cleaner inside"))
        case .stone: (.care, String(localized: "Very mild, rinse well and dry"))
        }
    }

    private func acid(_ surface: Surface) -> (verdict: Verdict, why: String) {
        switch surface {
        case .tiles: (.yes, String(localized: "Takes off limescale. Rinse well"))
        case .grout: (.care, String(localized: "Wet the grout first, rinse soon"))
        case .taps: (.care, String(localized: "A short while only, rinse at once"))
        case .glass: (.yes, String(localized: "Rinse and wipe dry"))
        case .sink: (.yes, String(localized: "Rinse well"))
        case .toilet: (.yes, String(localized: "Not together with other cleaners"))
        case .stone: (.no, String(localized: "Acid eats into the stone"))
        }
    }

    private func toilet(_ surface: Surface) -> (verdict: Verdict, why: String) {
        switch surface {
        case .tiles: (.no, String(localized: "Made for the toilet only"))
        case .grout: (.no, String(localized: "Made for the toilet only"))
        case .taps: (.no, String(localized: "Made for the toilet only"))
        case .glass: (.no, String(localized: "Made for the toilet only"))
        case .sink: (.no, String(localized: "Made for the toilet only"))
        case .toilet: (.yes, String(localized: "Leave it in for as long as the label says"))
        case .stone: (.no, String(localized: "Can eat into the stone"))
        }
    }

    private func soda(_ surface: Surface) -> (verdict: Verdict, why: String) {
        switch surface {
        case .tiles: (.care, String(localized: "Can scratch a shiny tile. Try a hidden spot"))
        case .grout: (.yes, String(localized: "With a brush and a little water"))
        case .taps: (.no, String(localized: "Can scratch the chrome"))
        case .glass: (.no, String(localized: "Can scratch the glass"))
        case .sink: (.care, String(localized: "Rub gently"))
        case .toilet: (.yes, String(localized: "With a brush"))
        case .stone: (.no, String(localized: "Can scratch the stone"))
        }
    }
}

/// What's cleaned with them.
enum Surface: String, CaseIterable, Identifiable {
    case tiles, grout, taps, glass, sink, toilet, stone
    var id: Self { self }

    var name: String {
        switch self {
        case .tiles: String(localized: "Glazed tiles")
        case .grout: String(localized: "Grout")
        case .taps: String(localized: "Taps")
        case .glass: String(localized: "Shower glass")
        case .sink: String(localized: "Porcelain sink")
        case .toilet: String(localized: "Toilet")
        case .stone: String(localized: "Marble and limestone")
        }
    }
}
