import SwiftData
import SwiftUI

/// Lists and tools that open inside a tab. Every link in a tab must use a value such as these.
/// Mixing in links that hold their page directly makes the next page open underneath.
enum Page: Hashable {
    case comingUp, vehicles, recalls, mileage, jobs, equipment
    case export(Job?)
    case expenses(ExpenseFilter)
}

enum ExpenseFilter: Hashable {
    case all, incomplete
    case category(ExpenseCategory?, ExpensePeriod)

    var title: String {
        switch self {
        case .all: return "Expenses"
        case .incomplete: return "Needs details"
        case .category(let category, _): return category?.label ?? "No category"
        }
    }

    func includes(_ receipt: Receipt) -> Bool {
        switch self {
        case .all: return true
        case .incomplete: return !receipt.missing.isEmpty
        case .category(let category, let period): return receipt.expenseCategory == category && period.contains(receipt.purchaseDate)
        }
    }
}

extension View {
    /// The pages any tab can open.
    func appPages() -> some View {
        navigationDestination(for: OwnedItem.self) { ItemDetailView(item: $0) }
            .navigationDestination(for: TrackedSubscription.self) { SubscriptionDetailView(subscription: $0) }
            .navigationDestination(for: Receipt.self) { ExpenseDetailView(receipt: $0) }
            .navigationDestination(for: Job.self) { JobDetailView(job: $0) }
            .navigationDestination(for: Vehicle.self) { VehicleDetailView(vehicle: $0) }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .comingUp: DeadlinesView()
                case .vehicles: VehiclesView()
                case .recalls: RecallsView()
                case .mileage: MileageView()
                case .jobs: JobsView()
                case .equipment: EquipmentView()
                case .export(let job): ExportView(job: job)
                case .expenses(let filter): ExpenseListView(filter: filter)
                }
            }
    }
}

/// Chooses which side to show. It appears only when the business side is on.
struct SpaceMenu: View {
    @AppStorage(Space.businessOnKey) private var businessOn = false
    @AppStorage(Space.currentKey) private var spaceRaw = Space.everything.rawValue

    var body: some View {
        if businessOn {
            Menu {
                Picker("Show", selection: $spaceRaw) {
                    ForEach(Space.allCases) { Text($0.label).tag($0.rawValue) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text((Space(rawValue: spaceRaw) ?? .everything).label)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .fixedSize()
            }
            .accessibilityLabel("Show, \((Space(rawValue: spaceRaw) ?? .everything).label)")
        }
    }
}

struct BusinessView: View {
    @Query(sort: \Receipt.purchaseDate, order: .reverse) private var all: [Receipt]
    @Query private var items: [OwnedItem]
    @Query private var subscriptions: [TrackedSubscription]
    @Query private var jobs: [Job]
    @Query private var trips: [Trip]
    @State private var period = ExpensePeriod(.month, containing: Date())
    @State private var adding = false
    @State private var showBusiness = false

    var body: some View {
        let business = all.filter(\.isBusiness)
        let shown = business.filter { period.contains($0.purchaseDate) }
        let incomplete = business.filter { !$0.missing.isEmpty }.count
        NavigationStack {
            List {
                Section { summary(shown) }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                if incomplete > 0 {
                    NavigationLink(value: Page.expenses(.incomplete)) {
                        Label("\(incomplete) \(incomplete == 1 ? "receipt needs" : "receipts need") details", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.soon)
                    }
                }
                if !shown.isEmpty { categories(shown) }
                Section {
                    NavigationLink(value: Page.mileage) {
                        HStack {
                            Label("Mileage", systemImage: "road.lanes")
                            Spacer()
                            let driven = trips.filter { period.contains($0.date) }
                            if !driven.isEmpty { Text(Trip.distanceText(driven)).foregroundStyle(.secondary) }
                        }
                    }
                    NavigationLink(value: Page.jobs) { link("Jobs and clients", "person.crop.rectangle", count: jobs.filter { !$0.isClosed }.count) }
                    NavigationLink(value: Page.equipment) { link("Equipment list", "wrench.adjustable", count: items.filter { $0.isEquipment && $0.isBusiness && $0.retiredOn == nil }.count) }
                    NavigationLink(value: Page.export(nil)) { Label("Export for an accountant", systemImage: "square.and.arrow.up") }
                } footer: {
                    let yearly = TrackedSubscription.yearlyTotals(subscriptions.filter(\.isBusiness))
                    if !yearly.isEmpty {
                        Text("Business subscriptions are about \(yearly.map { ($0.amount / 12).formatted(.currency(code: $0.currency)) }.joined(separator: " + ")) a month. They aren't in the total above until you add their receipts.")
                    }
                }
                Section {
                    if business.isEmpty {
                        Text("Scan a receipt and choose Business. You can also open any saved item and tap Use as a business expense.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(shown.prefix(5)) { receipt in NavigationLink(value: receipt) { ExpenseRow(receipt: receipt) } }
                        NavigationLink("See all \(business.count)", value: Page.expenses(.all))
                            .foregroundStyle(Color.brand)
                    }
                } header: {
                    Text("Receipts").font(.title3.weight(.bold)).foregroundStyle(Color.primary).textCase(nil)
                }
            }
            .listSectionSpacing(18)
            .navigationTitle("Business")
            .appPages()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add business receipt", systemImage: "plus") {
                        if ProStore.shared.isBusiness { adding = true } else { showBusiness = true }
                    }
                }
            }
            .sheet(isPresented: $adding) { AddReceiptView(existing: items.count, forBusiness: true) }
            .sheet(isPresented: $showBusiness) { ProView(plan: .business) }
        }
    }

    private func summary(_ shown: [Receipt]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Period", selection: Binding(get: { period.unit }, set: { period = ExpensePeriod($0, containing: Date()) })) {
                Text("Month").tag(ExpensePeriod.Unit.month)
                Text("Year").tag(ExpensePeriod.Unit.year)
            }
            .pickerStyle(.segmented)
            HStack {
                Text(period.start, format: period.unit == .month ? .dateTime.month(.wide).year() : .dateTime.year()).font(.headline)
                Spacer()
                Button("Earlier", systemImage: "chevron.left") { period = period.moved(by: -1) }
                    .frame(width: 44, height: 44)
                Button("Later", systemImage: "chevron.right") { period = period.moved(by: 1) }
                    .frame(width: 44, height: 44)
                    .disabled(period.end > Date())
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            VStack(alignment: .leading, spacing: 2) {
                Text(Receipt.totalText(shown)).font(.largeTitle.weight(.bold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(2)
                Text("\(shown.count) \(shown.count == 1 ? "receipt" : "receipts")").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 26)
        .background(Color(.secondarySystemGroupedBackground), in: ReceiptPaper())
        .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
    }

    private func categories(_ shown: [Receipt]) -> some View {
        // Bars compare one currency, the one with the largest total.
        let main = Receipt.totals(shown).first
        let groups = Dictionary(grouping: shown, by: \.expenseCategory).map { (category: $0.key, receipts: $0.value) }
        func share(_ receipts: [Receipt]) -> Double {
            guard let main, main.amount > 0 else { return 0 }
            let amount = Receipt.totals(receipts).first { $0.currency == main.currency }?.amount ?? 0
            return min(max(NSDecimalNumber(decimal: amount / main.amount).doubleValue, 0), 1)
        }
        let window = period
        return Section("By category") {
            ForEach(groups.sorted { share($0.receipts) > share($1.receipts) }, id: \.category) { group in
                NavigationLink(value: Page.expenses(.category(group.category, window))) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(group.category?.label ?? "No category").foregroundStyle(group.category == nil ? Color.soon : .primary)
                            Spacer()
                            Text(Receipt.totalText(group.receipts)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        ProgressView(value: share(group.receipts)).accessibilityHidden(true)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func link(_ title: String, _ icon: String, count: Int) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            if count > 0 { Text("\(count)").foregroundStyle(.secondary) }
        }
    }
}

struct ExpenseRow: View {
    let receipt: Receipt

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: receipt.expenseCategory?.icon ?? "questionmark")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.brand)
                .frame(width: 40, height: 40)
                .background(Color.brand.opacity(0.13), in: RoundedRectangle(cornerRadius: 10.4))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(receipt.store.isEmpty ? "Unnamed store" : receipt.store).font(.headline).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(receipt.amountText).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                Text([receipt.purchaseDate.formatted(date: .abbreviated, time: .omitted), receipt.job?.name].compactMap { $0 }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                if !receipt.missing.isEmpty {
                    Text("Add " + receipt.missing.joined(separator: ", ")).font(.footnote.weight(.semibold)).foregroundStyle(Color.soon)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct ExpenseListView: View {
    private let filter: ExpenseFilter
    @Query(sort: \Receipt.purchaseDate, order: .reverse) private var all: [Receipt]
    @State private var query = ""

    init(filter: ExpenseFilter) { self.filter = filter }

    private var shown: [Receipt] {
        all.filter { receipt in
            guard receipt.isBusiness, filter.includes(receipt) else { return false }
            let text = [receipt.store, receipt.purpose, receipt.expenseCategory?.label ?? "", receipt.job?.name ?? "", receipt.job?.client ?? "", receipt.text].joined(separator: " ")
            return query.split(separator: " ").allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
    }

    var body: some View {
        let shown = shown
        List {
            Section {
                ForEach(shown) { receipt in NavigationLink(value: receipt) { ExpenseRow(receipt: receipt) } }
            } footer: {
                if !shown.isEmpty { Text("Total \(Receipt.totalText(shown))") }
            }
        }
        .searchable(text: $query, prompt: "Store, job or purpose")
        .overlay {
            if shown.isEmpty {
                if query.isEmpty { ContentUnavailableView("All done", systemImage: "checkmark.circle") } else { ContentUnavailableView.search(text: query) }
            }
        }
        .navigationTitle(filter.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
