import SwiftData
import SwiftUI

struct HomeView: View {
    @Query private var allItems: [OwnedItem]
    @Query private var allSubscriptions: [TrackedSubscription]
    @Query private var receipts: [Receipt]
    @Query private var vehicles: [Vehicle]
    @AppStorage(RecallStore.onKey) private var recallsOn = false
    @AppStorage(Space.businessOnKey) private var businessOn = false
    @AppStorage(Space.currentKey) private var spaceRaw = ""
    @State private var addingReceipt = false
    @State private var addingSubscription = false

    private var space: Space { businessOn ? Space(rawValue: spaceRaw) ?? .everything : .everything }
    private var items: [OwnedItem] { allItems.filter { space.shows(isBusiness: $0.isBusiness) } }
    private var subscriptions: [TrackedSubscription] { allSubscriptions.filter { space.shows(isBusiness: $0.isBusiness) } }

    private var covered: [OwnedItem] {
        items.filter { item in item.retiredOn == nil && item.warrantyEnds.map { DeadlineMath.daysLeft(until: $0) >= 0 } ?? false }
    }

    /// What covered items cost, in the currency used most. Mixed currencies can't be added up.
    private var coveredValue: String? {
        let groups = Dictionary(grouping: covered.filter { $0.price != nil }, by: { $0.receipt?.currency ?? "USD" })
        guard let most = groups.max(by: { $0.value.count < $1.value.count }) else { return nil }
        return most.value.compactMap(\.price).reduce(0, +).formatted(.currency(code: most.key))
    }

    var body: some View {
        let upcoming = Upcoming.all(items: items, subscriptions: subscriptions, vehicles: space == .business ? [] : vehicles)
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
                let recalled = recallsOn ? RecallStore.shared.matches(for: items).count : 0
                if recalled > 0 {
                    NavigationLink { RecallsView() } label: {
                        Label("\(recalled) \(recalled == 1 ? "recall notice" : "recall notices") to check", systemImage: "exclamationmark.triangle.fill")
                            .font(.headline).foregroundStyle(Color.urgent)
                    }
                }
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
                Section {
                    NavigationLink { VehiclesView() } label: { Label("Vehicles", systemImage: "car") }
                    NavigationLink { RecallsView() } label: { Label("Recalls", systemImage: "exclamationmark.shield") }
                }
            }
            .listSectionSpacing(18)
            .checksRecalls(for: allItems)
            .navigationTitle("Home")
            .appPages()
            .toolbar { ToolbarItem(placement: .topBarLeading) { SpaceMenu() } }
            .sheet(isPresented: $addingReceipt) { AddReceiptView(existing: allItems.count) }
            .sheet(isPresented: $addingSubscription) { AddSubscriptionView(existing: allSubscriptions) }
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
            if businessOn, space != .personal {
                let month = ExpensePeriod(.month, containing: Date())
                let spent = receipts.filter { $0.isBusiness && month.contains($0.purchaseDate) }
                DashedLine()
                line("Business expenses", detail: "\(spent.count) \(spent.count == 1 ? "receipt" : "receipts")", value: Receipt.totalText(spent), unit: "this month")
            }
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
