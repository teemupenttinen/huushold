import SwiftUI

struct PackingListsView: View {
    @Environment(NestStore.self) private var store
    @State private var creating = false
    @State private var created: UUID?

    var body: some View {
        let trips = store.board.lists.filter { $0.kind == .packing }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("Packing lists").font(.display(38)).tracking(-0.9).padding(.top, 4)
                VStack(alignment: .leading, spacing: 0) {
                    NestHeading("Your trips") { EmptyView() }
                    if trips.isEmpty {
                        Text("Your past packing lists will be here to reuse on future trips.")
                            .font(.nest(15)).foregroundStyle(Color.muted).padding(.vertical, 10)
                    }
                    ForEach(trips) { trip in
                        NavigationLink(value: Route.list(trip.id)) {
                            LibraryRow(
                                title: trip.title, subtitle: trip.listSubtitle,
                                icon: trip.personal ? "lock" : "suitcase")
                        }
                        Hairline(inset: 36)
                    }
                }
                VStack(spacing: 0) {
                    Button {
                        creating = true
                    } label: {
                        LibraryRow(
                            title: "Packing templates", subtitle: "Start fresh or reuse a trip",
                            icon: "square.on.square")
                    }
                    Hairline(inset: 36)
                    NavigationLink(value: Route.memory) {
                        LibraryRow(
                            title: "Household memory", subtitle: "", icon: "sparkles")
                    }
                }
            }.padding(.horizontal, 24).padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton("New packing list", icon: "plus") { creating = true }
                .padding(.horizontal, 24).padding(.vertical, 8).background(Color.snow)
        }
        .background(Color.snow).foregroundStyle(Color.ink)
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $creating, onDismiss: openCreated) {
            PackingComposer { created = $0 }
        }
    }

    private func openCreated() {
        guard let created else { return }
        store.path.append(.list(created))
        self.created = nil
    }
}

private struct PackingComposer: View {
    @Environment(NestStore.self) private var store
    var created: (UUID) -> Void
    @State private var title = ""
    @State private var details = ""
    @State private var starter: UUID?
    @State private var excluded = Set<String>()

    private var sources: [NestList] {
        store.board.lists.filter { !$0.personal && [.packing, .template].contains($0.kind) }
    }

    private var suggestions: [ListItem] {
        var items = [ListItem]()
        var keys = Set<String>()
        func add(_ name: String, section: String, source: String) {
            guard keys.insert(name.listKey).inserted else { return }
            items.append(ListItem(title: name, section: section, source: source))
        }
        let context = (title + " " + details).listKey
        if let source = sources.first(where: { $0.id == starter }) {
            for item in source.items {
                add(item.title, section: item.section, source: "From \(source.title)")
            }
        } else {
            for name in ["Toothbrushes", "Pyjamas", "Socks", "Phone charger", "Water bottles"] {
                add(name, section: "Essentials", source: "Travel basics")
            }
        }
        if store.board.useSuggestions {
            for memory in store.board.memories {
                if let name = ListPlanning.packingItem(from: memory) {
                    add(name, section: "Essentials", source: "Household memory")
                }
            }
            let trips = sources.filter { $0.useForSuggestions && $0.kind == .packing && $0.id != starter }
            for trip in trips {
                for item in trip.items {
                    let matched = item.section.count > 2 && context.contains(item.section.listKey)
                    let repeated = trips.contains { other in
                        other.id != trip.id && other.items.contains { $0.title.listKey == item.title.listKey }
                    }
                    if matched || repeated { add(item.title, section: item.section, source: "From \(trip.title)") }
                }
            }
        }
        if ["driv", "by car", "road trip"].contains(where: context.contains) {
            add("Car charger", section: "Car", source: "For the drive")
            add("Road snacks", section: "Car", source: "For the drive")
        }
        if ["lapland", "snow", "winter"].contains(where: context.contains) {
            for name in ["Snow boots", "Mittens", "Thermals"] {
                add(name, section: "Clothes", source: "For cold weather")
            }
        }
        if ["beach", "swim", "pool"].contains(where: context.contains) {
            for name in ["Swimwear", "Beach towels"] { add(name, section: "Clothes", source: "For swimming") }
        }
        return items
    }

    var body: some View {
        let items = suggestions
        let chosen = items.filter { !excluded.contains($0.title.listKey) }
        LibrarySheetFrame(
            heading: "New packing list",
            action: chosen.isEmpty
                ? "Create empty list" : "Create list with \(chosen.count) \(chosen.count == 1 ? "item" : "items")",
            icon: "checklist", disabled: title.listTrimmed.isEmpty
        ) {
            let list = NestList(title: title.listTrimmed, kind: .packing, items: chosen)
            store.board.lists.insert(list, at: 0)
            created(list.id)
        } content: {
            TextField("Trip name", text: $title).font(.display(21)).listFieldStyle()
            TextField("Who’s going? Are you driving, flying or heading to the beach?", text: $details, axis: .vertical)
                .lineLimit(2...5).listFieldStyle()
            HStack {
                Text("Start with").font(.nest(18, .medium))
                Spacer()
                Picker("Start with", selection: $starter) {
                    Text("Travel basics").tag(UUID?.none)
                    ForEach(sources) { list in Text(list.title).tag(Optional(list.id)) }
                }.labelsHidden().onChange(of: starter) { excluded.removeAll() }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label("For this trip", systemImage: "sparkles").font(.nest(18, .medium))
                    Spacer()
                    Button(chosen.isEmpty ? "Select all" : "Clear all") {
                        excluded = chosen.isEmpty ? [] : Set(items.map { $0.title.listKey })
                    }.font(.nest(14, .semibold)).foregroundStyle(Color.violet)
                }
                ForEach(items, id: \.title) { item in
                    LibraryChoice(
                        title: item.title, note: item.source, selected: !excluded.contains(item.title.listKey)
                    ) {
                        if !excluded.insert(item.title.listKey).inserted { excluded.remove(item.title.listKey) }
                    }
                    Divider()
                }
            }
            Text("Creates a shared list. Your earlier trips stay as they are.")
                .font(.nest(13)).foregroundStyle(Color.muted)
        }
    }
}
