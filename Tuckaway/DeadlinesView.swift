import SwiftData
import SwiftUI

struct DeadlinesView: View {
    @Query private var items: [OwnedItem]

    private struct Entry: Identifiable {
        var id: String
        var item: OwnedItem
        var date: Date
        var isReturn: Bool
        var days: Int
    }

    private var entries: [Entry] {
        items.flatMap { item -> [Entry] in
            var found: [Entry] = []
            if let date = item.returnBy {
                found.append(Entry(id: "\(item.id)r", item: item, date: date, isReturn: true, days: DeadlineMath.daysLeft(until: date)))
            }
            if let date = item.warrantyEnds {
                found.append(Entry(id: "\(item.id)w", item: item, date: date, isReturn: false, days: DeadlineMath.daysLeft(until: date)))
            }
            return found
        }
        .filter { $0.days >= 0 }
        .sorted { $0.date < $1.date }
    }

    var body: some View {
        let all = entries
        NavigationStack {
            Group {
                if all.isEmpty {
                    ContentUnavailableView("No deadlines", systemImage: "calendar", description: Text("Return windows and warranties you add show up here, soonest first."))
                } else {
                    List {
                        section("Next 7 days", all.filter { $0.days <= 7 })
                        section("Next 30 days", all.filter { (8...30).contains($0.days) })
                        section("Later", all.filter { $0.days > 30 })
                    }
                }
            }
            .navigationTitle("Deadlines")
            .navigationDestination(for: OwnedItem.self) { ItemDetailView(item: $0) }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [Entry]) -> some View {
        if !entries.isEmpty {
            Section(title) {
                ForEach(entries) { entry in
                    NavigationLink(value: entry.item) {
                        HStack(spacing: 12) {
                            VStack(spacing: 0) {
                                Text(entry.date, format: .dateTime.month(.abbreviated)).font(.caption.weight(.semibold))
                                Text(entry.date, format: .dateTime.day()).font(.title2.weight(.bold))
                            }
                            .frame(width: 48)
                            .foregroundStyle(entry.days <= 3 ? Color.urgent : entry.days <= 30 ? Color.soon : Color.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.item.name).font(.headline).lineLimit(2)
                                Text(entry.isReturn ? "Return window closes" : "Warranty ends")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Text(DeadlineMath.countdown(entry.days)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
