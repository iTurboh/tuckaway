import Foundation
import SwiftData

/// One receipt. It can hold several products, which share its photos, store and purchase date.
@Model
final class Receipt {
    var store: String = ""
    var purchaseDate: Date = Date()
    var total: Decimal?
    var currency: String = "USD"
    var text: String = ""
    var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \ReceiptPage.receipt) var pages: [ReceiptPage] = []
    @Relationship(deleteRule: .cascade, inverse: \OwnedItem.receipt) var items: [OwnedItem] = []

    init() {}

    var orderedPages: [ReceiptPage] { pages.sorted { $0.position < $1.position } }
}

@Model
final class ReceiptPage {
    @Attribute(.externalStorage) var image: Data = Data()
    var position: Int = 0
    var receipt: Receipt?

    init(image: Data, position: Int) {
        self.image = image
        self.position = position
    }
}

@Model
final class OwnedItem {
    var id: UUID = UUID()
    var name: String = ""
    var brand: String = ""
    var modelNumber: String = ""
    var serial: String = ""
    var categoryRaw: String = ItemCategory.other.rawValue
    var price: Decimal?
    var notes: String = ""
    var returnRaw: String = ""
    var returnSourceRaw: String = ""
    var warrantyRaw: String = ""
    var warrantySourceRaw: String = ""
    var isReturned: Bool = false
    var createdAt: Date = Date()
    var receipt: Receipt?

    init() {}

    var category: ItemCategory { ItemCategory(rawValue: categoryRaw) ?? .other }
    var store: String { receipt?.store ?? "" }
    var purchaseDate: Date { receipt?.purchaseDate ?? createdAt }
    var returnTerm: CoverTerm { CoverTerm(stored: returnRaw) }
    var warrantyTerm: CoverTerm { CoverTerm(stored: warrantyRaw) }
    var returnSource: TermSource { TermSource(rawValue: returnSourceRaw) ?? .none }
    var warrantySource: TermSource { TermSource(rawValue: warrantySourceRaw) ?? .none }
    var returnBy: Date? { isReturned ? nil : returnTerm.deadline(from: purchaseDate) }
    var warrantyEnds: Date? { isReturned ? nil : warrantyTerm.deadline(from: purchaseDate) }

    var priceText: String? { price.map { $0.formatted(.currency(code: receipt?.currency ?? "USD")) } }

    func matches(_ query: String) -> Bool {
        let words = query.split(separator: " ")
        let text = [name, brand, modelNumber, serial, notes, store, category.label, receipt?.text ?? ""].joined(separator: " ")
        return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
    }
}

@Model
final class TrackedSubscription {
    var id: UUID = UUID()
    var name: String = ""
    var price: Decimal = Decimal(0)
    var currency: String = "USD"
    var cycleRaw: String = BillingCycle.monthly.rawValue
    /// Any real charge date. Later ones are worked out from it.
    var billingDate: Date = Date()
    /// While this is on and billingDate is ahead, billingDate is the end of a free trial.
    var startedAsTrial: Bool = false
    /// Set when cancelled: the last day it can be used.
    var endsOn: Date?
    var categoryRaw: String = SubscriptionCategory.other.rawValue
    var website: String = ""
    var paidWith: String = ""
    var notes: String = ""
    var createdAt: Date = Date()

    init() {}

    var cycle: BillingCycle { BillingCycle(rawValue: cycleRaw) ?? .monthly }
    var category: SubscriptionCategory { SubscriptionCategory(rawValue: categoryRaw) ?? .other }
    var isCancelled: Bool { endsOn != nil }
    var nextCharge: Date { cycle.next(from: billingDate) }
    var isInTrial: Bool { startedAsTrial && !isCancelled && DeadlineMath.daysLeft(until: billingDate) >= 0 }
    var perYear: Decimal { price * cycle.perYear }
    var priceText: String { price.formatted(.currency(code: currency)) }
    var link: URL? {
        let text = website.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let url = URL(string: text.contains("://") ? text : "https://\(text)"),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }

    /// Yearly cost by currency, largest first. Cancelled ones don't count.
    static func yearlyTotals(_ all: [TrackedSubscription]) -> [(currency: String, amount: Decimal)] {
        Dictionary(grouping: all.filter { !$0.isCancelled }, by: \.currency)
            .map { ($0.key, $0.value.map(\.perYear).reduce(0, +)) }
            .sorted { $0.1 > $1.1 }
    }
}

enum AppData {
    static let container: ModelContainer = {
        let memoryOnly = ProcessInfo.processInfo.environment["TUCKAWAY_IN_MEMORY"] != nil
        do {
            return try ModelContainer(
                for: Receipt.self, ReceiptPage.self, OwnedItem.self, TrackedSubscription.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: memoryOnly, cloudKitDatabase: .none)
            )
        } catch {
            fatalError("Could not open the saved receipts: \(error)")
        }
    }()
}
