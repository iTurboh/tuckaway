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
    var isEquipment = false
}

/// The business side of a receipt.
struct ExpenseDraft {
    var isBusiness = false
    var total: Decimal?
    var isPartial = false
    var part: Decimal?
    var tax: Decimal?
    var category: ExpenseCategory?
    var purpose = ""
    var paidWith = ""
    var job: Job?
    var isBillable = false

    init() {}

    init(_ receipt: Receipt) {
        isBusiness = receipt.isBusiness
        total = receipt.total
        isPartial = receipt.businessPart != nil
        part = receipt.businessPart
        tax = receipt.tax
        category = receipt.expenseCategory
        purpose = receipt.purpose
        paidWith = receipt.paidWith
        job = receipt.job
        isBillable = receipt.isBillable
    }

    var isComplete: Bool {
        guard isBusiness else { return true }
        guard let total else { return false }
        guard isPartial else { return true }
        return part.map { $0 <= total } ?? false
    }

    func apply(to receipt: Receipt) {
        receipt.isBusiness = isBusiness
        receipt.total = total
        receipt.tax = tax
        receipt.paidWith = paidWith.trimmingCharacters(in: .whitespaces)
        receipt.businessPart = isBusiness && isPartial ? part : nil
        receipt.expenseCategoryRaw = isBusiness ? category?.rawValue ?? "" : ""
        receipt.purpose = isBusiness ? purpose.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        receipt.job = isBusiness ? job : nil
        receipt.isBillable = isBusiness && job != nil && isBillable
    }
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
    var expense = ExpenseDraft()
    /// Off for receipts like lunch, where only the expense matters.
    var trackItems = true

    init() {}

    init(parsed: ParsedReceipt, text: String, pages: [Data]) {
        store = parsed.store
        date = parsed.date ?? Date()
        dateNeedsCheck = parsed.dateNeedsCheck
        termsNeedCheck = parsed.termsNeedCheck
        noReturns = parsed.noReturns
        currency = parsed.currency ?? currency
        total = parsed.total
        expense.total = parsed.total
        expense.tax = parsed.tax
        expense.paidWith = parsed.paidWith
        expense.category = ExpenseCategory.guess(store: parsed.store, items: parsed.items.map { ($0.category, $0.price) })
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

    var included: [ItemDraft] { trackItems ? items.filter(\.include) : [] }

    /// Whether a business receipt has something with a return window, a warranty or a serial number to track.
    var hasTrackableItems: Bool {
        returnTerm != .none || items.contains {
            $0.warranty != .none || [.electronics, .appliances, .furniture, .tools].contains($0.category)
        }
    }

    var canSave: Bool {
        expense.isComplete && (expense.isBusiness || !included.isEmpty) && included.allSatisfy { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    func insert(into context: ModelContext) {
        let receipt = Receipt()
        context.insert(receipt)
        apply(to: receipt)
        expense.apply(to: receipt)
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
            item.isEquipment = expense.isBusiness && draft.isEquipment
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
