import Foundation

/// A chore the app knows: how often it usually comes round and how it's done. No AI is needed for these.
/// Some are only instructions, for a routine of that name. Keep html/views-clean.js the same.
struct ReadyRoutine: Identifiable {
    let id: String
    /// Empty when it isn't offered for the plan.
    var title = ""
    var room = ""
    var minutes = 10
    var days: [Int]? = nil
    var interval = 7
    var remind: Int? = nil
    var refill = false
    var alternating = false
    /// A name fits when it has a word starting with one from every group. A space at the end means the whole word.
    let words: [[String]]
    let guide: Guide

    func fits(_ title: String) -> Bool {
        let text = " " + title.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        return words.allSatisfy { group in group.contains { text.contains(" " + $0) } }
    }

    /// What's added to the home when it's tapped.
    func routine(for owner: String, now: Date = .now) -> Routine {
        var routine = Routine(title: title, room: room, owner: owner, minutes: minutes, interval: interval, alternating: alternating)
        routine.days = days
        routine.remind = remind
        routine.guide = guide
        routine.refill = refill ? true : nil
        routine.begin(at: now)
        return routine
    }
}

enum ReadyRoutines {
    /// The first that fits is the one, so the more particular come first.
    static var all: [ReadyRoutine] {
        [freshener, filter, fridge, sheets, shower, round, doors, hob, kids, dust, floors, bathroom, counters, windows, kettle]
    }

    static func ready(for title: String) -> ReadyRoutine? { all.first { $0.fits(title) } }
    /// Instructions for a routine of this name, in the app's language.
    static func guide(for title: String) -> Guide? { ready(for: title)?.guide }

    /// Those the home doesn't have yet, in the order of the week, then the ones that come round less often.
    static func missing(from routines: [Routine]) -> [ReadyRoutine] {
        let known = all
        let there = Set(routines.compactMap { routine in known.first { $0.fits(routine.title) }?.id })
        let open = known.filter { !$0.title.isEmpty && !there.contains($0.id) }
        func rank(_ item: ReadyRoutine) -> Int {
            guard let days = item.days else { return 100 + item.interval }
            return days.count == 7 ? 0 : 1 + (days.first ?? 0)
        }
        return open.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    private static func step(_ title: String, _ how: String, quick: Bool = false) -> GuideStep {
        GuideStep(title: title, how: how, quick: quick)
    }

    private static var freshener: ReadyRoutine {
        ReadyRoutine(
            id: "freshener", title: String(localized: "Change the toilet freshener"), room: String(localized: "Bathroom"), minutes: 5, interval: 28, remind: 1080, refill: true, words: [["freshener", "raikast", "wc raikast"]],
            guide: Guide(
                take: [String(localized: "New freshener")],
                steps: [
                    step(String(localized: "Take the old one out"), String(localized: "Straight into the bin."), quick: true),
                    step(String(localized: "Put the new one in"), String(localized: "Write it on the groceries if it was the last one."), quick: true),
                ]))
    }

    private static var filter: ReadyRoutine {
        ReadyRoutine(
            id: "filter", title: String(localized: "Clean the dishwasher filter"), room: String(localized: "Kitchen"), minutes: 5, interval: 14, words: [["dishwasher", "tiskikone", "astianpesukone"], ["filter", "suodat"]],
            guide: Guide(
                take: [String(localized: "Dish soap"), String(localized: "Soft brush")],
                steps: [
                    step(String(localized: "Lift the filter out"), String(localized: "From the bottom of the machine. It usually turns open."), quick: true),
                    step(String(localized: "Wash it"), String(localized: "Warm water, a drop of dish soap and the brush."), quick: true),
                    step(String(localized: "Put it back tight"), String(localized: "A loose filter lets crumbs into the pump."), quick: true),
                ]))
    }

    private static var fridge: ReadyRoutine {
        ReadyRoutine(
            id: "fridge", title: String(localized: "Go through the fridge"), room: String(localized: "Kitchen"), minutes: 10, days: [3], words: [["fridge", "refrigerator", "jääkaap"]],
            guide: Guide(
                take: [String(localized: "Bin bag"), String(localized: "Cloth"), String(localized: "Dish soap")],
                steps: [
                    step(String(localized: "Out with what has gone off"), String(localized: "Leftovers first. Rinse the jars for recycling."), quick: true),
                    step(String(localized: "What should be eaten first, to the front"), String(localized: "What’s opened or soon out of date, where you both see it."), quick: true),
                    step(String(localized: "Wipe the shelf"), String(localized: "A drop of dish soap in warm water, then dry.")),
                    step(String(localized: "Missing things to the groceries"), String(localized: "Before the next trip to the shop."), quick: true),
                ],
                kid: String(localized: "Count the eggs and the yoghurts.")))
    }

    private static var sheets: ReadyRoutine {
        ReadyRoutine(
            id: "sheets", title: String(localized: "Change the sheets"), room: String(localized: "Bedroom"), minutes: 10, interval: 14, alternating: true, words: [["sheets", "bed linen", "lakan"]],
            guide: Guide(
                take: [String(localized: "Clean sheets")],
                steps: [
                    step(String(localized: "Strip the bed"), String(localized: "Straight into the washing machine."), quick: true),
                    step(String(localized: "Put on the clean ones"), String(localized: "Sheet first, then pillows and duvets."), quick: true),
                ],
                kid: String(localized: "Put the pillows in place.")))
    }

    private static var shower: ReadyRoutine {
        ReadyRoutine(
            id: "shower", title: String(localized: "Shower glass and drain"), room: String(localized: "Bathroom"), minutes: 15, interval: 28, words: [["shower", "suihku"]],
            guide: Guide(
                take: [String(localized: "Bathroom cleaner"), String(localized: "Squeegee"), String(localized: "Gloves")],
                steps: [
                    step(String(localized: "Open the door"), String(localized: "So the air moves."), quick: true),
                    step(String(localized: "Glass and tiles"), String(localized: "Bathroom cleaner on limescale. Not on marble."), quick: true),
                    step(String(localized: "Rinse and dry"), String(localized: "Lots of water, then the squeegee."), quick: true),
                    step(String(localized: "Drain"), String(localized: "Lift out the hair.")),
                ]))
    }

    private static var round: ReadyRoutine {
        ReadyRoutine(
            id: "round", title: String(localized: "Evening round"), room: String(localized: "Whole home"), minutes: 15, days: [0, 1, 2, 3, 4, 5, 6], words: [["evening round", "daily round", "iltakierro", "päivän kierro"]],
            guide: Guide(
                steps: [
                    step(String(localized: "Kitchen tops and table"), String(localized: "A damp cloth and a drop of dish soap."), quick: true),
                    step(String(localized: "Crumbs under the table"), String(localized: "Brush and dustpan."), quick: true),
                    step(String(localized: "Bathroom sink"), String(localized: "One wipe.")),
                    step(String(localized: "Shower glass dry"), String(localized: "With the squeegee.")),
                    step(String(localized: "Toys and shoes"), String(localized: "Into their boxes and rack."), quick: true),
                ],
                kid: String(localized: "Put the toys in their boxes, racing the timer.")))
    }

    private static var doors: ReadyRoutine {
        ReadyRoutine(
            id: "doors", title: String(localized: "Cabinet doors"), room: String(localized: "Kitchen"), minutes: 20, interval: 28, words: [["cabinet door", "cupboard door", "kaapinov", "kaapin ov"]],
            guide: Guide(
                take: [String(localized: "Dish soap"), String(localized: "2 cloths")],
                steps: [
                    step(String(localized: "Around the handles"), String(localized: "A drop of dish soap in warm water. The grease is mostly here."), quick: true),
                    step(String(localized: "The whole doors"), String(localized: "A damp cloth, from the top down.")),
                    step(String(localized: "Wipe dry"), String(localized: "So the edges don’t swell."), quick: true),
                ]))
    }

    private static var hob: ReadyRoutine {
        ReadyRoutine(
            id: "hob", title: String(localized: "Hob, hood and nearest cabinets"), room: String(localized: "Kitchen"), minutes: 15, days: [1], words: [["hob ", "stove", "cooker", "extractor", "liesi", "lieden", "liede", "tuulet", "liesituulet"]],
            guide: Guide(
                take: [String(localized: "Dish soap"), String(localized: "2 cloths")],
                steps: [
                    step(String(localized: "Let the hob cool"), String(localized: "Then a damp cloth and a drop of dish soap."), quick: true),
                    step(String(localized: "The hood from below"), String(localized: "The same water. Wash the grease filter when it feels sticky.")),
                    step(String(localized: "Cabinets next to the hob"), String(localized: "Wipe the splashes and dry."), quick: true),
                ]))
    }

    private static var kids: ReadyRoutine {
        ReadyRoutine(
            id: "kids", title: String(localized: "Dust and tidy"), room: String(localized: "Children’s room"), minutes: 15, days: [2], words: [["tidy", "toys", "lelu", "tavarat", "järjestä"], ["dust", "pöly", "room", "huone"]],
            guide: Guide(
                take: [String(localized: "Damp cloth"), String(localized: "A box for what’s left over")],
                steps: [
                    step(String(localized: "Floor clear"), String(localized: "Toys into their boxes, the rest into one."), quick: true),
                    step(String(localized: "Shelves and windowsill"), String(localized: "A damp cloth is enough."), quick: true),
                    step(String(localized: "What’s too small"), String(localized: "Put them aside when you notice them.")),
                ],
                kid: String(localized: "Put the toys in their boxes.")))
    }

    private static var dust: ReadyRoutine {
        ReadyRoutine(
            id: "dust", title: String(localized: "Dust the surfaces"), room: String(localized: "Living room"), minutes: 15, days: [0], words: [["dust ", "dusting", "pölyt", "pölyj"]],
            guide: Guide(
                take: [String(localized: "Damp cloth"), String(localized: "Dry cloth")],
                steps: [
                    step(String(localized: "From the top down"), String(localized: "Shelves first, low tables last."), quick: true),
                    step(String(localized: "Screens"), String(localized: "Only the dry cloth, no cleaner."), quick: true),
                    step(String(localized: "Lamps and windowsills"), String(localized: "Lamps only when they’re off and cool.")),
                ],
                kid: String(localized: "Dust the low shelves with a sock on the hand.")))
    }

    private static var floors: ReadyRoutine {
        ReadyRoutine(
            id: "floors", title: String(localized: "Vacuum and mop"), room: String(localized: "Whole home"), minutes: 60, days: [5], words: [["vacuum", "mop ", "mopping", "floors", "imuro", "moppa", "lattiat", "lattioi"]],
            guide: Guide(
                take: [String(localized: "Vacuum cleaner"), String(localized: "Mop"), String(localized: "Dish soap")],
                steps: [
                    step(String(localized: "Things off the floor"), String(localized: "One box for everything is quickest."), quick: true),
                    step(String(localized: "Vacuum the rooms"), String(localized: "From the far end towards the door."), quick: true),
                    step(String(localized: "Mop the floors"), String(localized: "A damp mop and only a drop of dish soap. Less water on wood.")),
                ],
                kid: String(localized: "Lift the small things off the floor.")))
    }

    private static var bathroom: ReadyRoutine {
        ReadyRoutine(
            id: "bathroom", title: String(localized: "Clean the bathroom"), room: String(localized: "Bathroom"), minutes: 15, days: [3], words: [["bathroom", "toilet", "wc ", "kylpyhuone", "kylppäri", "vessa", "pönt"]],
            guide: Guide(
                take: [String(localized: "Dish soap"), String(localized: "Toilet cleaner"), String(localized: "2 cloths"), String(localized: "Toilet brush"), String(localized: "Mop")],
                steps: [
                    step(String(localized: "Toilet, inside"), String(localized: "Toilet cleaner in. Leave it while you do the rest."), quick: true),
                    step(String(localized: "Sink and tap"), String(localized: "A drop of dish soap in warm water. Rinse and wipe dry."), quick: true),
                    step(String(localized: "Mirror"), String(localized: "A damp cloth, then a dry one.")),
                    step(String(localized: "Tiles and shower"), String(localized: "The same dish soap water. Rinse well, it gets slippery.")),
                    step(String(localized: "Finish the toilet"), String(localized: "Brush and flush. Wipe the outside with its own cloth."), quick: true),
                    step(String(localized: "Floor"), String(localized: "A damp mop, from the back towards the door.")),
                ],
                kid: String(localized: "Take the towels to the laundry. Cleaners stay with the adults.")))
    }

    private static var counters: ReadyRoutine {
        ReadyRoutine(
            id: "counters", words: [["counter", "worktop", "kitchen top", "tasot", "tasoj", "työtas"]],
            guide: Guide(
                take: [String(localized: "Dish soap"), String(localized: "Cloth")],
                steps: [
                    step(String(localized: "Clear the top"), String(localized: "Move things to one end."), quick: true),
                    step(String(localized: "Wipe"), String(localized: "A damp cloth and a drop of dish soap."), quick: true),
                    step(String(localized: "Behind things"), String(localized: "The kettle and the toaster too.")),
                ],
                kid: String(localized: "Wipe the table.")))
    }

    private static var windows: ReadyRoutine {
        ReadyRoutine(
            id: "windows", words: [["window", "ikkun"]],
            guide: Guide(
                take: [String(localized: "Bucket"), String(localized: "Dish soap"), String(localized: "Squeegee"), String(localized: "Dry cloth")],
                steps: [
                    step(String(localized: "One window at a time"), String(localized: "That’s already enough for a day."), quick: true),
                    step(String(localized: "Wash"), String(localized: "Lukewarm water and a few drops of dish soap."), quick: true),
                    step(String(localized: "Pull dry"), String(localized: "The squeegee from the top down, then the edges with the cloth."), quick: true),
                ]))
    }

    private static var kettle: ReadyRoutine {
        ReadyRoutine(
            id: "kettle", words: [["kettle", "vedenkeit"]],
            guide: Guide(
                take: [String(localized: "Citric acid")],
                steps: [
                    step(String(localized: "Water and citric acid in"), String(localized: "As much as the package says."), quick: true),
                    step(String(localized: "Heat and leave it"), String(localized: "Until the limescale lets go."), quick: true),
                    step(String(localized: "Rinse well"), String(localized: "Boil clean water once before you make tea."), quick: true),
                ]))
    }
}
