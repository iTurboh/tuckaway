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

enum AppData {
    static let container: ModelContainer = {
        let memoryOnly = ProcessInfo.processInfo.environment["TUCKAWAY_IN_MEMORY"] != nil
        do {
            return try ModelContainer(
                for: Receipt.self, ReceiptPage.self, OwnedItem.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: memoryOnly, cloudKitDatabase: .none)
            )
        } catch {
            fatalError("Could not open the saved receipts: \(error)")
        }
    }()
}
