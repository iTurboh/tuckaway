import StoreKit
import SwiftUI

struct ProView: View {
    enum Plan: String, CaseIterable { case pro = "Pro", business = "Business" }

    @State var plan = Plan.pro
    @Environment(\.dismiss) private var dismiss
    @State private var buying = false
    private let store = ProStore.shared

    private var owned: Bool { plan == .pro ? store.isPro : store.isBusiness }
    private var products: [Product] {
        store.products.filter { ProStore.businessIDs.contains($0.id) == (plan == .business) }
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    Picker("Plan", selection: $plan) {
                        ForEach(Plan.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tuckaway \(plan.rawValue)").font(.largeTitle.weight(.bold))
                        Text(plan == .pro
                            ? "The free version scans receipts, sends reminders and holds \(ProStore.freeItemLimit) items and \(ProStore.freeSubscriptionLimit) subscriptions. Pro adds:"
                            : "For freelancers and solo owners. Everything in Pro, plus:").foregroundStyle(.secondary)
                    }
                    if plan == .pro {
                        Label("More than one vehicle", systemImage: "car.2")
                        Label("Unlimited items and subscriptions", systemImage: "infinity")
                        Label("Proof of purchase PDFs for claims and returns", systemImage: "doc.richtext")
                    } else {
                        Label("Business expenses by category, month and year", systemImage: "chart.bar")
                        Label("Spreadsheets and receipt photos for your accountant", systemImage: "square.and.arrow.up")
                        Label("Mileage log with trip purpose and rate", systemImage: "road.lanes")
                        Label("Jobs and clients, with costs to charge back", systemImage: "person.crop.rectangle")
                        Label("Equipment records and service reminders", systemImage: "wrench.adjustable")
                    }
                }
                Section {
                    if owned {
                        Label("\(plan.rawValue) is active", systemImage: "checkmark.circle.fill").foregroundStyle(Color.brand)
                    } else if store.isLoading {
                        ProgressView()
                    } else if products.isEmpty {
                        Text("Prices couldn't be loaded. Check your connection.")
                        Button("Try again") { Task { await store.loadProducts() } }
                    } else {
                        ForEach(products) { product in
                            Button {
                                buying = true
                                Task {
                                    await store.buy(product)
                                    buying = false
                                }
                            } label: {
                                HStack {
                                    Text(product.displayName).font(.headline)
                                    Spacer()
                                    Text(price(product))
                                }
                            }
                            .disabled(buying)
                        }
                    }
                } footer: {
                    Text("Subscriptions renew automatically until cancelled. Cancel at least a day before renewal in Settings > Apple Account > Subscriptions.")
                }
                Section {
                    Button("Restore purchases") { Task { await store.restore() } }
                    Link("Terms of use", destination: AppLinks.terms)
                    NavigationLink("Privacy") { PrivacyView() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await store.loadProducts() }
            .alert("App Store", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.message ?? "")
            }
        }
    }

    private func price(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return "\(product.displayPrice) once" }
        switch period.unit {
        case .year: return "\(product.displayPrice) a year"
        case .month: return "\(product.displayPrice) a month"
        case .week: return "\(product.displayPrice) a week"
        default: return product.displayPrice
        }
    }
}

enum AppLinks {
    /// Apple's standard licence agreement.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Set this to the public privacy page before the App Store. Apple requires the link inside the app too.
    static let privacy: URL? = nil
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Your receipts, photos, product details, subscriptions, expenses, trips, vehicles, jobs and clients are stored on this iPhone. Tuckaway has no account and no server, and doesn't collect or share your data.")
                Text("If you turn on recall checks, Tuckaway downloads a public list from saferproducts.gov and compares it here. Nothing about your items is sent. Like any website, it sees your internet address.")
                Text("Receipt photos, screenshots and statements are read on the device, using Apple's text recognition and, where available, Apple Intelligence.")
                Text("When you import subscriptions, only the ones you keep are saved. The screenshot or statement is not.")
                Text("An accountant export leaves this iPhone only when you share it.")
                Text("A backup file holds everything you've saved, and goes only where you send it.")
                Text("Your iPhone's own backup may include Tuckaway's data, depending on your settings.")
                Text("Purchases are handled by Apple. Tuckaway only learns which plan is active.")
                Text("Deleting an item deletes its details. A receipt's photos are deleted with its last item.")
                if let link = AppLinks.privacy { Link("Read the full privacy policy", destination: link) }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Privacy")
    }
}
