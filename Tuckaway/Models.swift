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
    // Business use. Every value has a default, so receipts saved by earlier versions still open.
    var isBusiness: Bool = false
    var expenseCategoryRaw: String = ""
    /// Set when only part of the receipt is for the business.
    var businessPart: Decimal?
    var tax: Decimal?
    var paidWith: String = ""
    var purpose: String = ""
    var isBillable: Bool = false
    var job: Job?
    @Relationship(deleteRule: .cascade, inverse: \ReceiptPage.receipt) var pages: [ReceiptPage] = []
    @Relationship(deleteRule: .cascade, inverse: \OwnedItem.receipt) var items: [OwnedItem] = []

    init() {}

    var orderedPages: [ReceiptPage] { pages.sorted { $0.position < $1.position } }
    var expenseCategory: ExpenseCategory? { ExpenseCategory(rawValue: expenseCategoryRaw) }
    var businessAmount: Decimal? { businessPart ?? total }
    var amountText: String { businessAmount?.formatted(.currency(code: currency)) ?? "No amount" }

    /// What an accountant would ask about.
    var missing: [String] {
        guard isBusiness else { return [] }
        var found: [String] = []
        if businessAmount == nil { found.append("amount") }
        if expenseCategory == nil { found.append("category") }
        if expenseCategory?.needsPurpose == true, purpose.trimmingCharacters(in: .whitespaces).isEmpty { found.append("what it was for") }
        return found
    }

    static func totals(_ receipts: [Receipt]) -> [(currency: String, amount: Decimal)] {
        Money.totals(receipts.compactMap { receipt in receipt.businessAmount.map { (currency: receipt.currency, amount: $0) } })
    }

    static func totalText(_ receipts: [Receipt]) -> String {
        let all = totals(receipts)
        return all.isEmpty ? Decimal(0).formatted(.currency(code: Locale.current.currency?.identifier ?? "USD"))
            : all.map { $0.amount.formatted(.currency(code: $0.currency)) }.joined(separator: " + ")
    }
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
    // Equipment, for the business side.
    var isEquipment: Bool = false
    var keptAt: String = ""
    var serviceMonths: Int = 0
    var lastService: Date?
    var retiredOn: Date?
    @Relationship(deleteRule: .cascade, inverse: \ServiceRecord.item) var services: [ServiceRecord] = []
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

    var isBusiness: Bool { receipt?.isBusiness ?? false }
    /// Counted from the last service, or from the purchase if there hasn't been one.
    var nextService: Date? {
        guard isEquipment, serviceMonths > 0, retiredOn == nil, !isReturned else { return nil }
        return CoverTerm.months(serviceMonths).deadline(from: lastService ?? purchaseDate)
    }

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
    var isBusiness: Bool = false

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

@Model
final class Job {
    var id: UUID = UUID()
    var name: String = ""
    var client: String = ""
    var notes: String = ""
    var isClosed: Bool = false
    var createdAt: Date = Date()
    /// Deleting a job keeps its receipts.
    @Relationship(deleteRule: .nullify, inverse: \Receipt.job) var receipts: [Receipt] = []
    @Relationship(deleteRule: .nullify, inverse: \Trip.job) var trips: [Trip] = []

    init(name: String = "", client: String = "") {
        self.name = name
        self.client = client
    }

    var expenses: [Receipt] { receipts.filter(\.isBusiness).sorted { $0.purchaseDate > $1.purchaseDate } }
    var billable: [Receipt] { expenses.filter(\.isBillable) }
}

@Model
final class ServiceRecord {
    var date: Date = Date()
    var note: String = ""
    var item: OwnedItem?

    init(date: Date, note: String) {
        self.date = date
        self.note = note
    }
}

/// A business drive.
@Model
final class Trip {
    var id: UUID = UUID()
    var date: Date = Date()
    var start: String = ""
    var destination: String = ""
    var purpose: String = ""
    /// One way. A round trip counts twice.
    var distance: Decimal = Decimal(0)
    var isRoundTrip: Bool = false
    var unitRaw: String = DistanceUnit.miles.rawValue
    var createdAt: Date = Date()
    var job: Job?
    var vehicle: Vehicle?

    init() {}

    var unit: DistanceUnit { DistanceUnit(rawValue: unitRaw) ?? .miles }
    var total: Decimal { isRoundTrip ? distance * 2 : distance }
    var rate: Decimal? { MileageRate.rate(on: date, unit: unit) }
    var amount: Decimal? { rate.map { MileageRate.amount(total, at: $0) } }

    static func distanceText(_ trips: [Trip]) -> String {
        let groups = DistanceUnit.allCases.compactMap { unit -> String? in
            let sum = trips.filter { $0.unit == unit }.map(\.total).reduce(0, +)
            return sum > 0 ? unit.text(sum) : nil
        }
        return groups.isEmpty ? DistanceUnit.local.text(0) : groups.joined(separator: " + ")
    }
}

@Model
final class Vehicle {
    var id: UUID = UUID()
    var name: String = ""
    var plate: String = ""
    var vin: String = ""
    var unitRaw: String = DistanceUnit.miles.rawValue
    var currency: String = "USD"
    var startOdometer: Int?
    var serviceMonths: Int = 0
    var serviceDistance: Int = 0
    var registrationDue: Date?
    var inspectionDue: Date?
    var insuranceDue: Date?
    var isSold: Bool = false
    var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \VehicleRecord.vehicle) var records: [VehicleRecord] = []
    @Relationship(deleteRule: .nullify, inverse: \Trip.vehicle) var trips: [Trip] = []

    init() {}

    var unit: DistanceUnit { DistanceUnit(rawValue: unitRaw) ?? .miles }
    var history: [VehicleRecord] { records.sorted { $0.date > $1.date } }
    var odometer: Int? { (records.compactMap(\.odometer) + [startOdometer].compactMap { $0 }).max() }
    private var lastService: VehicleRecord? { history.first { $0.kind == .service } }

    var nextService: Date? {
        serviceMonths > 0 && !isSold ? CoverTerm.months(serviceMonths).deadline(from: lastService?.date ?? createdAt) : nil
    }

    /// The reading at which the next service is due.
    var nextServiceOdometer: Int? {
        guard serviceDistance > 0, !isSold else { return nil }
        let last = records.filter { $0.kind == .service }.compactMap(\.odometer).max() ?? startOdometer
        return last.map { $0 + serviceDistance }
    }

    var isServiceDueByDistance: Bool {
        guard let due = nextServiceOdometer, let odometer else { return false }
        return odometer >= due
    }

    var dates: [(label: String, date: Date)] {
        guard !isSold else { return [] }
        return [("Service due", nextService), ("Registration due", registrationDue), ("Inspection due", inspectionDue), ("Insurance renews", insuranceDue)]
            .compactMap { label, date in date.map { (label: label, date: $0) } }
    }

    func cost(since start: Date? = nil) -> Decimal {
        records.filter { start == nil || $0.date >= start! }.compactMap(\.cost).reduce(0, +)
    }
}

@Model
final class VehicleRecord {
    var date: Date = Date()
    var kindRaw: String = VehicleRecordKind.service.rawValue
    var odometer: Int?
    var cost: Decimal?
    var note: String = ""
    var vehicle: Vehicle?

    init() {}

    var kind: VehicleRecordKind { VehicleRecordKind(rawValue: kindRaw) ?? .other }
}

enum AppData {
    static let container: ModelContainer = {
        let memoryOnly = ProcessInfo.processInfo.environment["TUCKAWAY_IN_MEMORY"] != nil
        do {
            return try ModelContainer(
                for: Receipt.self, ReceiptPage.self, OwnedItem.self, TrackedSubscription.self, Job.self, ServiceRecord.self, Trip.self, Vehicle.self, VehicleRecord.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: memoryOnly, cloudKitDatabase: .none)
            )
        } catch {
            fatalError("Could not open the saved receipts: \(error)")
        }
    }()
}
