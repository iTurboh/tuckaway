import Foundation
import SwiftData

struct ItemDraft: Identifiable {
    var id = UUID()
    var include = true
    var name = ""
    var brand = ""
    var modelNumber = ""
    var serial = ""
    var category = ItemCategory.other
    var price: Decimal?
    var notes = ""
    var warranty = CoverTerm.none
    var warrantySource = TermSource.none
}

/// Everything on the review screen. Nothing is stored until the person taps Save.
struct ReceiptDraft: Identifiable {
    var id = UUID()
    var store = ""
    var date = Date()
    var dateNeedsCheck = false
    var termsNeedCheck = false
    /// One printed warranty was applied to several products, though it may cover only one.
    var warrantyIsShared = false
    var noReturns = false
    var currency = Locale.current.currency?.identifier ?? "USD"
    var total: Decimal?
    var text = ""
    var returnTerm = CoverTerm.none
    var returnSource = TermSource.none
    var items: [ItemDraft] = [ItemDraft()]
    var pages: [Data] = []
    /// True when the values came from a scan and need a look.
    var scanned = false

    init() {}

    init(parsed: ParsedReceipt, text: String, pages: [Data]) {
        store = parsed.store
        date = parsed.date ?? Date()
        dateNeedsCheck = parsed.dateNeedsCheck
        termsNeedCheck = parsed.termsNeedCheck
        noReturns = parsed.noReturns
        currency = parsed.currency ?? currency
        total = parsed.total
        self.text = text
        returnTerm = parsed.returnTerm
        returnSource = parsed.returnTerm == .none ? .none : .receipt
        self.pages = pages
        scanned = true
        let found = parsed.items.map { item in
            ItemDraft(
                name: item.name, brand: item.brand, modelNumber: item.modelNumber, category: item.category,
                price: item.price, warranty: parsed.warranty,
                warrantySource: parsed.warranty == .none ? .none : .receipt
            )
        }
        warrantyIsShared = found.count > 1 && parsed.warranty != .none
        items = found.isEmpty
            ? [ItemDraft(price: parsed.total, warranty: parsed.warranty, warrantySource: parsed.warranty == .none ? .none : .receipt)]
            : found
    }

    init(editing item: OwnedItem) {
        store = item.store
        date = item.purchaseDate
        currency = item.receipt?.currency ?? currency
        returnTerm = item.returnTerm
        returnSource = item.returnSource
        items = [ItemDraft(
            name: item.name, brand: item.brand, modelNumber: item.modelNumber, serial: item.serial, category: item.category,
            price: item.price, notes: item.notes, warranty: item.warrantyTerm, warrantySource: item.warrantySource
        )]
    }

    var included: [ItemDraft] { items.filter(\.include) }

    var canSave: Bool {
        !included.isEmpty && included.allSatisfy { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    func insert(into context: ModelContext) {
        let receipt = Receipt()
        context.insert(receipt)
        apply(to: receipt)
        receipt.total = total
        receipt.text = text
        for (index, page) in pages.enumerated() {
            let page = ReceiptPage(image: page, position: index)
            context.insert(page)
            page.receipt = receipt
        }
        for draft in included {
            let item = OwnedItem()
            context.insert(item)
            item.receipt = receipt
            apply(draft, to: item)
        }
    }

    func update(_ item: OwnedItem) {
        if let receipt = item.receipt { apply(to: receipt) }
        if let draft = items.first { apply(draft, to: item) }
    }

    private func apply(to receipt: Receipt) {
        receipt.store = store.trimmingCharacters(in: .whitespaces)
        receipt.purchaseDate = Calendar.current.startOfDay(for: date)
        receipt.currency = currency
    }

    private func apply(_ draft: ItemDraft, to item: OwnedItem) {
        item.name = draft.name.trimmingCharacters(in: .whitespaces)
        item.brand = draft.brand
        item.modelNumber = draft.modelNumber
        item.serial = draft.serial
        item.categoryRaw = draft.category.rawValue
        item.price = draft.price
        item.notes = draft.notes
        item.returnRaw = returnTerm.stored
        item.returnSourceRaw = returnSource.rawValue
        item.warrantyRaw = draft.warranty.stored
        item.warrantySourceRaw = draft.warrantySource.rawValue
    }
}
