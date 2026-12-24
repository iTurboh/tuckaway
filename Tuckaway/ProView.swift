import StoreKit
import SwiftUI

struct ProView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var buying = false
    private let store = ProStore.shared

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tuckaway Pro").font(.largeTitle.weight(.bold))
                        Text("The free version scans receipts, sends reminders and holds \(ProStore.freeItemLimit) items and \(ProStore.freeSubscriptionLimit) subscriptions. Pro adds:").foregroundStyle(.secondary)
                    }
                    Label("Unlimited items and subscriptions", systemImage: "infinity")
                    Label("Proof of purchase PDFs for claims and returns", systemImage: "doc.richtext")
                }
                Section {
                    if store.isPro {
                        Label("Pro is active", systemImage: "checkmark.circle.fill").foregroundStyle(Color.brand)
                    } else if store.products.isEmpty {
                        if store.isLoading {
                            ProgressView()
                        } else {
                            Text("Prices couldn't be loaded. Check your connection.")
                            Button("Try again") { Task { await store.loadProducts() } }
                        }
                    }
                    if !store.isPro {
                        ForEach(store.products) { product in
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
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Your receipts, photos, product details and subscriptions are stored on this iPhone. Tuckaway has no account and no server, and doesn't collect or share your data.")
                Text("Receipt photos, screenshots and statements are read on the device, using Apple's text recognition and, where available, Apple Intelligence.")
                Text("When you import subscriptions, only the ones you keep are saved. The screenshot or statement is not.")
                Text("Your iPhone's own backup may include Tuckaway's data, depending on your settings.")
                Text("Purchases are handled by Apple. Tuckaway only learns whether Pro is active.")
                Text("Deleting an item deletes its details. A receipt's photos are deleted with its last item.")
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Privacy")
    }
}
