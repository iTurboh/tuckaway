#if DEBUG
import Foundation
import SwiftData

/// Made-up records for the App Store pictures. Dates are relative, so the pictures never look out of date.
@MainActor
enum DemoData {
    static func addIfAsked() {
        guard ProcessInfo.processInfo.environment["TUCKAWAY_DEMO"] != nil else { return }
        let context = AppData.container.mainContext
        guard (try? context.fetchCount(FetchDescriptor<Receipt>())) == 0 else { return }
        UserDefaults.standard.set(true, forKey: Space.businessOnKey)
        let today = Calendar.current.startOfDay(for: Date())
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today }
        let job = Job(name: "Studio refit", client: "Harbor Lane")
        context.insert(job)

        func receipt(_ store: String, _ bought: Int, _ total: String, business: ExpenseCategory? = nil, for purpose: String = "", on job: Job? = nil) -> Receipt {
            let receipt = Receipt()
            context.insert(receipt)
            receipt.store = store
            receipt.purchaseDate = day(bought)
            receipt.total = Decimal(string: total)
            receipt.isBusiness = business != nil
            receipt.expenseCategoryRaw = business?.rawValue ?? ""
            receipt.purpose = purpose
            receipt.job = job
            receipt.isBillable = job != nil
            return receipt
        }
        func item(_ name: String, _ category: ItemCategory, _ price: String, _ receipt: Receipt, returns: CoverTerm = .none, warranty: CoverTerm = .none, brand: String = "", serial: String = "") {
            let item = OwnedItem()
            context.insert(item)
            item.receipt = receipt
            item.name = name
            item.categoryRaw = category.rawValue
            item.price = Decimal(string: price)
            item.brand = brand
            item.serial = serial
            item.returnRaw = returns.stored
            item.returnSourceRaw = returns == .none ? "" : TermSource.receipt.rawValue
            item.warrantyRaw = warranty.stored
            item.warrantySourceRaw = warranty == .none ? "" : TermSource.receipt.rawValue
        }
        item("Wireless headphones", .electronics, "249.99", receipt("Northside Electronics", -6, "249.99"), returns: .days(30), warranty: .months(12), brand: "Lumen", serial: "LH90-204417")
        item("Espresso machine", .kitchen, "429.00", receipt("Copper Kettle Kitchen", -350, "429.00"), warranty: .months(24), brand: "Brava")
        item("Winter jacket", .clothing, "139.00", receipt("Fern and Field", -26, "139.00"), returns: .days(30))
        item("Office chair", .furniture, "315.00", receipt("Oak Street Furniture", -40, "315.00", business: .equipment, for: "Desk chair for the studio"), warranty: .months(60))
        item("Cordless drill", .tools, "129.00", receipt("Harbor Hardware", -3, "168.40", business: .supplies, for: "Shelving", on: job), returns: .days(90), warranty: .months(36))
        _ = receipt("Corner Cafe", -2, "38.50", business: .meals, for: "Lunch with Harbor Lane about the refit", on: job)
        _ = receipt("City Parking", -1, "18.00", business: .travel, for: "Site visit", on: job)
        _ = receipt("Print Works", -5, "64.00", business: .advertising, for: "Business cards")

        func subscription(_ name: String, _ price: String, _ cycle: BillingCycle, _ next: Int, _ category: SubscriptionCategory, trial: Bool = false, business: Bool = false) {
            let entry = TrackedSubscription()
            context.insert(entry)
            entry.name = name
            entry.price = Decimal(string: price) ?? 0
            entry.cycleRaw = cycle.rawValue
            entry.billingDate = day(next)
            entry.categoryRaw = category.rawValue
            entry.startedAsTrial = trial
            entry.isBusiness = business
        }
        subscription("Focus Timer", "4.99", .monthly, 3, .software, trial: true)
        subscription("Movie Box", "15.49", .monthly, 9, .streaming)
        subscription("Song Stream", "10.99", .monthly, 14, .music)
        subscription("Sketch Daily", "12.99", .monthly, 18, .software, business: true)
        subscription("Cloud Drawer", "29.99", .yearly, 61, .storage)

        let car = Vehicle()
        context.insert(car)
        (car.name, car.startOdometer, car.registrationDue) = ("Blue van", 41_200, day(24))
        for (offset, place, distance) in [(-1, "Harbor Lane", "14.2"), (-3, "Harbor Hardware", "6.5")] {
            let trip = Trip()
            context.insert(trip)
            (trip.date, trip.start, trip.destination, trip.purpose) = (day(offset), "Home", place, "Studio refit")
            (trip.distance, trip.isRoundTrip, trip.job, trip.vehicle) = (Decimal(string: distance) ?? 0, true, job, car)
        }
        try? context.save()
    }
}
#endif
