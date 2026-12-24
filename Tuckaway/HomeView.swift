import SwiftData
import SwiftUI

struct HomeView: View {
    @Query private var items: [OwnedItem]
    @Query private var subscriptions: [TrackedSubscription]
    @State private var addingReceipt = false
    @State private var addingSubscription = false

    private var covered: [OwnedItem] {
        items.filter { item in item.warrantyEnds.map { DeadlineMath.daysLeft(until: $0) >= 0 } ?? false }
    }

    /// What covered items cost, in the currency used most. Mixed currencies can't be added up.
    private var coveredValue: String? {
        let groups = Dictionary(grouping: covered.filter { $0.price != nil }, by: { $0.receipt?.currency ?? "USD" })
        guard let most = groups.max(by: { $0.value.count < $1.value.count }) else { return nil }
        return most.value.compactMap(\.price).reduce(0, +).formatted(.currency(code: most.key))
    }

    var body: some View {
        let upcoming = Upcoming.all(items: items, subscriptions: subscriptions)
        NavigationStack {
            List {
                Section {
                    summary
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                Section {
                    HStack(spacing: 12) {
                        Button { addingReceipt = true } label: {
                            Label("Add receipt", systemImage: "doc.viewfinder").frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(Color.onBrand)
                        Button { addingSubscription = true } label: {
                            Label("Subscription", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Add subscription")
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                Section {
                    if upcoming.isEmpty {
                        Text("Add a receipt or a subscription, and its next date shows up here.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(upcoming.prefix(6)) { UpcomingLink(entry: $0) }
                        if upcoming.count > 6 {
                            NavigationLink("See all \(upcoming.count)") { DeadlinesView() }
                                .foregroundStyle(Color.brand)
                        }
                    }
                } header: {
                    Text("Coming up").font(.title3.weight(.bold)).foregroundStyle(Color.primary).textCase(nil)
                }
            }
            .listSectionSpacing(18)
            .navigationTitle("Home")
            .navigationDestination(for: OwnedItem.self) { ItemDetailView(item: $0) }
            .navigationDestination(for: TrackedSubscription.self) { SubscriptionDetailView(subscription: $0) }
            .sheet(isPresented: $addingReceipt) { AddReceiptView(existing: items.count) }
            .sheet(isPresented: $addingSubscription) { AddSubscriptionView(existing: subscriptions) }
        }
    }

    private var summary: some View {
        let totals = TrackedSubscription.yearlyTotals(subscriptions)
        let active = subscriptions.filter { !$0.isCancelled }.count
        return VStack(alignment: .leading, spacing: 16) {
            line("Subscriptions", detail: active == 0 ? "None yet" : "\(active) active",
                 value: totals.first.map { ($0.amount / 12).formatted(.currency(code: $0.currency)) } ?? "–", unit: totals.isEmpty ? "" : "a month")
            DashedLine()
            line("Under warranty", detail: covered.isEmpty ? "None yet" : "\(covered.count) \(covered.count == 1 ? "item" : "items")",
                 value: coveredValue ?? "–", unit: coveredValue == nil ? "" : "paid")
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 28)
        .background(Color(.secondarySystemGroupedBackground), in: ReceiptPaper())
        .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
    }

    private func line(_ title: String, detail: String, value: String, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).font(.title2.weight(.bold)).monospacedDigit()
                Text(unit).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
