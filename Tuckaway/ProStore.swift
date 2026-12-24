import Observation
import StoreKit

/// The Pro and Business upgrades, sold through the App Store.
@MainActor
@Observable
final class ProStore {
    static let shared = ProStore()

    /// These must match the product IDs created in App Store Connect.
    static let businessIDs = ["tuckaway.business.yearly", "tuckaway.business.monthly"]
    static let productIDs = ["tuckaway.pro.yearly", "tuckaway.pro.monthly", "tuckaway.pro.lifetime"] + businessIDs
    static let freeItemLimit = 10
    static let freeSubscriptionLimit = 5

    /// True for either plan, because Business includes everything in Pro.
    private(set) var isPro = false
    private(set) var isBusiness = false
    private(set) var products: [Product] = []
    private(set) var isLoading = false
    var message: String?

    private var updates: Task<Void, Never>?

    /// Copies installed straight from GitHub can't reach the App Store, so they unlock everything.
    /// The SIDELOAD flag is set only by the GitHub build. An App Store build never has it.
    static var isSideloadBuild: Bool {
        #if SIDELOAD
        return true
        #else
        return false
        #endif
    }

    private init() {}

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await update in StoreKit.Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    func canAdd(_ count: Int, to existing: Int) -> Bool {
        isPro || existing + count <= Self.freeItemLimit
    }

    func canAddSubscriptions(_ count: Int, to existing: Int) -> Bool {
        isPro || existing + count <= Self.freeSubscriptionLimit
    }

    func refresh() async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TUCKAWAY_FREE"] != nil { return }
        if ProcessInfo.processInfo.environment["TUCKAWAY_PRO"] != nil { isPro = true; isBusiness = true; return }
        #endif
        if Self.isSideloadBuild { isPro = true; isBusiness = true; return }
        var owned: Set<String> = []
        for await entitlement in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               Self.productIDs.contains(transaction.productID), transaction.revocationDate == nil { owned.insert(transaction.productID) }
        }
        isPro = !owned.isEmpty
        isBusiness = !owned.isDisjoint(with: Self.businessIDs)
    }

    func loadProducts() async {
        guard products.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let found = (try? await Product.products(for: Self.productIDs)) ?? []
        products = found.sorted {
            (Self.productIDs.firstIndex(of: $0.id) ?? 0) < (Self.productIDs.firstIndex(of: $1.id) ?? 0)
        }
    }

    func buy(_ product: Product) async {
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified): message = "The App Store could not verify this purchase."
            case .pending: message = "This purchase is waiting for approval."
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func restore() async {
        do {
            try await AppStore.sync()
            await refresh()
            if !isPro { message = "No earlier purchase was found for this Apple Account." }
        } catch StoreKitError.userCancelled {
        } catch {
            message = error.localizedDescription
        }
    }
}
