import SwiftData
import SwiftUI

struct LibraryView: View {
    @Query(sort: \OwnedItem.createdAt, order: .reverse) private var allItems: [OwnedItem]
    @State private var query = ""
    @State private var category: ItemCategory?
    @State private var order = Order.newest
    @State private var adding = false

    enum Order: String, CaseIterable {
        case newest = "Newest purchase", ending = "Ending soonest", name = "Name"
    }

    @AppStorage(Space.businessOnKey) private var businessOn = false
    @AppStorage(Space.currentKey) private var spaceRaw = ""

    private var space: Space { businessOn ? Space(rawValue: spaceRaw) ?? .everything : .everything }
    private var items: [OwnedItem] { allItems.filter { space.shows(isBusiness: $0.isBusiness) } }

    private var shown: [OwnedItem] {
        let found = items.filter { (category == nil || $0.category == category) && (query.isEmpty || $0.matches(query)) }
        switch order {
        case .newest: return found.sorted { $0.purchaseDate > $1.purchaseDate }
        case .name: return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .ending:
            return found.map { ($0, Coverage($0).deadline ?? .distantFuture) }.sorted { $0.1 < $1.1 }.map(\.0)
        }
    }

    private var usedCategories: [ItemCategory] {
        let used = Set(items.map(\.category))
        return ItemCategory.allCases.filter(used.contains)
    }

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("No receipts yet", systemImage: "doc.text.viewfinder")
                    } description: {
                        Text("Scan a receipt and Tuckaway finds the products, return deadline and warranty.")
                    } actions: {
                        Button("Add a receipt") { adding = true }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(Color.onBrand)
                            .controlSize(.large)
                    }
                } else {
                    list
                }
            }
            .navigationTitle("Items")
            .appPages()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SpaceMenu() }
                if !items.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu("Sort", systemImage: "arrow.up.arrow.down") {
                            Picker("Sort", selection: $order) {
                                ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add receipt", systemImage: "plus") { adding = true }
                }
            }
            .sheet(isPresented: $adding) { AddReceiptView(existing: allItems.count) }
        }
    }

    private var list: some View {
        List {
            if usedCategories.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("All", selected: category == nil) { category = nil }
                        ForEach(usedCategories) { choice in
                            chip(choice.label, selected: category == choice) { category = category == choice ? nil : choice }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            ForEach(shown) { item in
                NavigationLink(value: item) { ItemRow(item: item) }
            }
        }
        .searchable(text: $query, prompt: "Product, store or serial number")
        .overlay {
            if shown.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("Nothing in this category", systemImage: "tray")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(selected ? Color.brand : Color(.secondarySystemGroupedBackground), in: Capsule())
                .foregroundStyle(selected ? Color.onBrand : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
