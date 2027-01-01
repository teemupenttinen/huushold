import Foundation

extension Board {
    static func example() -> Self {
        var b = Board()
        b.tasks = [
            NestTask(
                title: String(localized: "Book the daycare meeting"), owner: "Anna",
                notes: String(localized: "Email Ella’s teacher with times that work for both of us."), due: .now,
                steps: [
                    WorkStep(title: String(localized: "Notice the letter"), owner: "Mikko", done: true),
                    WorkStep(title: String(localized: "Check both calendars"), owner: "Anna", done: true),
                    WorkStep(title: String(localized: "Email Ella’s teacher"), owner: "Anna"),
                ],
                comments: [
                    TaskComment(
                        author: "Mikko", text: String(localized: "Tuesday afternoon works for me. I’m away on Thursday."),
                        created: .now.addingTimeInterval(-3600))
                ]),
            NestTask(title: String(localized: "Order school photos"), owner: "Mikko", completed: .now),
        ]
        b.routines = [
            Routine(title: String(localized: "Change the sheets"), room: String(localized: "Bedroom"), owner: "Mikko", interval: 14, alternating: true),
            Routine(title: String(localized: "Clean the shower"), room: String(localized: "Bathroom"), owner: "Anna", minutes: 15),
            Routine(
                title: String(localized: "Wipe the counters"), room: String(localized: "Kitchen"), owner: "Anna", minutes: 5, interval: 3, lastDone: .now),
            Routine(title: String(localized: "Vacuum"), room: String(localized: "Living room"), owner: "Mikko", minutes: 15, lastDone: .now),
        ]
        let groceries = NestList(
            title: String(localized: "Groceries"), kind: .groceries, pinned: true,
            items: [
                ListItem(title: String(localized: "Clementines"), section: String(localized: "Fresh produce"), detail: "6"),
                ListItem(title: String(localized: "Baby spinach"), section: String(localized: "Fresh produce"), detail: String(localized: "1 bag")),
                ListItem(title: String(localized: "Avocados"), section: String(localized: "Fresh produce"), detail: "2"),
                ListItem(title: String(localized: "Oat milk"), section: String(localized: "Pantry"), detail: String(localized: "2 cartons")),
                ListItem(title: String(localized: "Coffee beans"), section: String(localized: "Pantry"), detail: "500 g"),
            ] + [String(localized: "Butter"), String(localized: "Flour"), String(localized: "Eggs")].map { ListItem(title: $0, checked: true) })
        var christmas = NestList(
            title: String(localized: "Christmas 2026"), pinned: true,
            items: [
                ListItem(title: String(localized: "Wrap Ella’s gift"), section: String(localized: "Gifts")),
                ListItem(title: String(localized: "Write cards for grandparents"), section: String(localized: "Gifts")),
                ListItem(title: String(localized: "Pick up the cake"), section: String(localized: "Food & family"), detail: String(localized: "Wed 23 Dec · 14:00")),
                ListItem(title: String(localized: "Bring the cookie cutters"), section: String(localized: "Food & family")),
            ]
                + [String(localized: "Order the cake"), String(localized: "Buy stamps"), String(localized: "Get a tree"), String(localized: "Hang lights")].map {
                    ListItem(title: $0, checked: true)
                })
        let schedule = NestList(
            title: String(localized: "Christmas schedule 2026"), kind: .schedule, linkedID: christmas.id,
            items: [
                ListItem(title: String(localized: "Wrap presents after bedtime"), section: String(localized: "Wednesday 23 Dec")),
                ListItem(title: String(localized: "Rice porridge at our place"), section: String(localized: "Thursday 24 Dec"), detail: "10:00"),
                ListItem(title: String(localized: "Dinner at Grandma’s"), section: String(localized: "Thursday 24 Dec"), detail: "16:00"),
                ListItem(title: String(localized: "Long walk and a sauna"), section: String(localized: "Friday 25 Dec")),
                ListItem(title: String(localized: "Leftovers and board games"), section: String(localized: "Saturday 26 Dec")),
            ])
        christmas.linkedID = schedule.id
        let past = NestList(
            title: String(localized: "Weekend at Grandma’s"), kind: .packing,
            items: [
                ListItem(title: String(localized: "Ella’s blanket"), section: String(localized: "Ella"), checked: true),
                ListItem(title: String(localized: "Pyjamas"), section: String(localized: "Ella"), checked: true),
            ])
        let packed = [
            String(localized: "Mittens"),
            String(localized: "Jumpers"),
            String(localized: "Socks"),
            String(localized: "Hats"),
            String(localized: "Thermals"),
            String(localized: "Snow pants"),
            String(localized: "Jackets"),
            String(localized: "Scarves"),
            String(localized: "Pyjamas"),
            String(localized: "Toothbrushes"),
            String(localized: "Shampoo"),
            String(localized: "Books"),
            String(localized: "Headphones"),
            String(localized: "Water bottles"),
            String(localized: "First aid kit"),
            String(localized: "Sled"),
        ]
        let lapland = NestList(
            title: String(localized: "Lapland trip"), kind: .packing, pinned: true,
            items: [
                ListItem(title: String(localized: "Snow boots"), section: String(localized: "Ella")),
                ListItem(title: String(localized: "Ella’s blanket"), section: String(localized: "Ella"), source: past.title),
                ListItem(title: String(localized: "Car charger"), section: String(localized: "Car"), source: String(localized: "Household memory")),
                ListItem(title: String(localized: "Road snacks"), section: String(localized: "Car")),
            ] + packed.map { ListItem(title: $0, section: String(localized: "Essentials"), checked: true) })
        b.lists = [groceries, lapland, christmas, schedule, past]
        b.memories = [Memory(text: String(localized: "Pack the car charger for road trips."), source: String(localized: "Summer cabin · Mikko"))]
        b.duties = [
            Duty(
                title: String(localized: "Daycare and school"), icon: "backpack", owner: "Anna",
                about: String(localized: "Messages, absences, meetings and forms."),
                pieces: [String(localized: "Read this week’s messages"), String(localized: "Tell them about absences")]),
            Duty(
                title: String(localized: "Ella’s clothes"), icon: "tshirt", owner: "Anna",
                about: String(localized: "Sizes, what’s missing, buying, and passing on what’s too small."),
                pieces: [String(localized: "Measure Ella’s height and feet"), String(localized: "Take the small ones to the flea market")],
                know: String(localized: "Size 128, shoes 32.")),
            Duty(
                title: String(localized: "Cleaning"), icon: "sparkles", owner: "Mikko",
                about: String(localized: "The routines under Household.")),
        ]
        let calendar = Day.calendar
        func ahead(_ days: Int) -> String { Day.text(calendar.date(byAdding: .day, value: days, to: .now)!) }
        b.dates = [
            KeyDate(title: String(localized: "Ella’s birthday"), day: Day.text(calendar.date(byAdding: .year, value: -8, to: Day.date(ahead(20))!)!), notes: String(localized: "Likes skating and horses. Wears size 128.")),
            KeyDate(title: String(localized: "Car inspection"), kind: .inspection, day: ahead(27), lead: 30),
            KeyDate(title: String(localized: "Mikko’s passport"), kind: .passport, day: ahead(84), years: 5, lead: 90),
        ]
        // Without end days, as those would also be among the dates to remember.
        b.affairs = [
            Affair(
                group: .insurance, title: String(localized: "Home insurance"), company: String(localized: "Insurance company"), price: 264, yearly: true,
                owner: "Mikko"),
            Affair(group: .bill, title: String(localized: "Electricity"), company: String(localized: "Electricity company"), price: 74, owner: "Mikko", auto: true),
            Affair(group: .contract, title: String(localized: "Home internet"), company: String(localized: "Operator"), price: 30, owner: "Anna", auto: true),
        ]
        b.people = [
            Person(
                name: "Ella",
                facts: [
                    .init(name: String(localized: "School or daycare"), value: String(localized: "First grade")),
                    .init(name: String(localized: "Allergies"), value: String(localized: "Nuts")),
                    .init(name: String(localized: "Size"), value: "128"),
                ])
        ]
        b.letters = [
            Letter(
                to: String(localized: "Daycare"), about: String(localized: "Ella’s meeting"), by: "Anna",
                ideas: [
                    Letter.Idea(who: "Anna", text: String(localized: "Tuesday afternoon works for both of us")),
                    Letter.Idea(who: "Mikko", text: String(localized: "Thursday doesn’t work")),
                ])
        ]
        b.laundry = Laundry(owner: "Anna", days: [1, 3, 5])
        // Two and three weeks ago.
        let monday = WeekDone.start(of: .now)
        func week(_ back: Int) -> String { Day.text(calendar.date(byAdding: .day, value: -7 * back, to: monday)!) }
        b.weeks = [
            WeekRecord(id: week(2), lit: [0, 1, 3, 6], moment: String(localized: "Skating together after daycare")),
            WeekRecord(id: week(3), lit: [2, 5]),
        ]
        return b
    }
}
