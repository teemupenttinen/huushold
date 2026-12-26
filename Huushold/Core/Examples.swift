import Foundation

extension Board {
    static func example() -> Self {
        var b = Board()
        b.areas = [
            Area(title: "School", icon: "graduationcap", owner: "Anna"),
            Area(title: "Car", icon: "car", owner: "Mikko", offeredTo: "Anna"),
            Area(title: "Family", icon: "person.2", owner: "Mikko"),
            Area(title: "Gifts", icon: "gift", owner: "Anna"),
            Area(title: "Trips", icon: "suitcase", owner: "Mikko"),
            Area(title: "Home upkeep", icon: "wrench", owner: "Mikko"),
        ]
        b.tasks = [
            NestTask(
                title: "Book the daycare meeting", owner: "Anna", area: "School",
                notes: "Email Ella’s teacher with times that work for both of us.", due: .now,
                steps: [
                    WorkStep(title: "Notice the letter", owner: "Mikko", done: true),
                    WorkStep(title: "Check both calendars", owner: "Anna", done: true),
                    WorkStep(title: "Email Ella’s teacher", owner: "Anna"),
                ],
                comments: [
                    TaskComment(
                        author: "Mikko", text: "Tuesday afternoon works for me. I’m away on Thursday.",
                        created: .now.addingTimeInterval(-3600))
                ]),
            NestTask(title: "Order school photos", owner: "Mikko", area: "School", completed: .now),
        ]
        b.routines = [
            Routine(title: "Change the sheets", room: "Bedroom", owner: "Mikko", interval: 14, alternating: true),
            Routine(title: "Clean the shower", room: "Bathroom", owner: "Anna", minutes: 15),
            Routine(
                title: "Wipe the counters", room: "Kitchen", owner: "Anna", minutes: 5, interval: 3, lastDone: .now),
            Routine(title: "Vacuum", room: "Living room", owner: "Mikko", minutes: 15, lastDone: .now),
        ]
        let groceries = NestList(
            title: "Groceries", kind: .groceries, pinned: true,
            items: [
                ListItem(title: "Clementines", section: "Fresh produce", detail: "6"),
                ListItem(title: "Baby spinach", section: "Fresh produce", detail: "1 bag"),
                ListItem(title: "Avocados", section: "Fresh produce", detail: "2"),
                ListItem(title: "Oat milk", section: "Pantry", detail: "2 cartons"),
                ListItem(title: "Coffee beans", section: "Pantry", detail: "500 g"),
            ] + ["Butter", "Flour", "Eggs"].map { ListItem(title: $0, checked: true) })
        var christmas = NestList(
            title: "Christmas 2026", pinned: true,
            items: [
                ListItem(title: "Wrap Ella’s gift", section: "Gifts"),
                ListItem(title: "Write cards for grandparents", section: "Gifts"),
                ListItem(title: "Pick up the cake", section: "Food & family", detail: "Wed 23 Dec · 14:00"),
                ListItem(title: "Bring the cookie cutters", section: "Food & family"),
            ]
                + ["Order the cake", "Buy stamps", "Get a tree", "Hang lights"].map {
                    ListItem(title: $0, checked: true)
                })
        let schedule = NestList(
            title: "Christmas schedule 2026", kind: .schedule, linkedID: christmas.id,
            items: [
                ListItem(title: "Wrap presents after bedtime", section: "Wednesday 23 Dec"),
                ListItem(title: "Rice porridge at our place", section: "Thursday 24 Dec", detail: "10:00"),
                ListItem(title: "Dinner at Grandma’s", section: "Thursday 24 Dec", detail: "16:00"),
                ListItem(title: "Long walk and a sauna", section: "Friday 25 Dec"),
                ListItem(title: "Leftovers and board games", section: "Saturday 26 Dec"),
            ])
        christmas.linkedID = schedule.id
        let past = NestList(
            title: "Weekend at Grandma’s", kind: .packing,
            items: [
                ListItem(title: "Ella’s blanket", section: "Ella", checked: true),
                ListItem(title: "Pyjamas", section: "Ella", checked: true),
            ])
        let packed = [
            "Mittens", "Jumpers", "Socks", "Hats", "Thermals", "Snow pants", "Jackets", "Scarves", "Pyjamas",
            "Toothbrushes", "Shampoo", "Books", "Headphones", "Water bottles", "First aid kit", "Sled",
        ]
        let lapland = NestList(
            title: "Lapland trip", kind: .packing, pinned: true,
            items: [
                ListItem(title: "Snow boots", section: "Ella"),
                ListItem(title: "Ella’s blanket", section: "Ella", source: past.title),
                ListItem(title: "Car charger", section: "Car", source: "Household memory"),
                ListItem(title: "Road snacks", section: "Car"),
            ] + packed.map { ListItem(title: $0, section: "Essentials", checked: true) })
        b.lists = [
            groceries, lapland, christmas, schedule, past,
            NestList(title: "Gift ideas", personal: true, useForSuggestions: false),
        ]
        b.memories = [Memory(text: "Pack the car charger for road trips.", source: "Summer cabin · Mikko")]
        let calendar = Day.calendar
        func ahead(_ days: Int) -> String { Day.text(calendar.date(byAdding: .day, value: days, to: .now)!) }
        b.dates = [
            KeyDate(title: "Ella’s birthday", day: Day.text(calendar.date(byAdding: .year, value: -8, to: Day.date(ahead(20))!)!), notes: "Likes skating and horses. Wears size 128."),
            KeyDate(title: "Car inspection", kind: .inspection, day: ahead(27), lead: 30),
            KeyDate(title: "Mikko’s passport", kind: .passport, day: ahead(84), years: 5, lead: 90),
        ]
        return b
    }
}
