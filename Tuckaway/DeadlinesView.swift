import SwiftData
import SwiftUI

/// Every coming date, opened from Home.
struct DeadlinesView: View {
    @Query private var items: [OwnedItem]
    @Query private var subscriptions: [TrackedSubscription]
    @Query private var vehicles: [Vehicle]

    var body: some View {
        let all = Upcoming.all(items: items, subscriptions: subscriptions, vehicles: vehicles)
        List {
            section("Next 7 days", all.filter { $0.days <= 7 })
            section("Next 30 days", all.filter { (8...30).contains($0.days) })
            section("Later", all.filter { $0.days > 30 })
        }
        .overlay {
            if all.isEmpty {
                ContentUnavailableView("Nothing coming up", systemImage: "calendar", description: Text("Return windows, warranties and renewals show up here, soonest first."))
            }
        }
        .navigationTitle("Coming up")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [Upcoming]) -> some View {
        if !entries.isEmpty {
            Section(title) {
                ForEach(entries) { UpcomingLink(entry: $0) }
            }
        }
    }
}
