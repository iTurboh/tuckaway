import Foundation
import SwiftData

/// One file holding everything saved: a description of the records, then the photos one after another.
/// Photos are copied one at a time, so a large library doesn't fill the phone's memory.
enum Backup {
    enum Problem: LocalizedError {
        case notABackup, damaged, newer
        var errorDescription: String? {
            switch self {
            case .notABackup: return "That file isn't a Tuckaway backup."
            case .damaged: return "That backup is incomplete or damaged. Nothing was changed."
            case .newer: return "That backup was made by a newer version of Tuckaway. Update the app, then try again."
            }
        }
    }

    struct Result: Equatable {
        var receipts = 0
        var subscriptions = 0
        var jobs = 0
        var trips = 0
        var vehicles = 0
        var skipped = 0
    }

    static let lastKey = "lastBackup"
    private static let marker = Data("TUCKAWAY".utf8)
    /// Raised when a file holds something an older app would drop.
    private static let version = 2

    // MARK: What the file holds. Add new values as optionals, so older backups still open.

    private struct Contents: Codable {
        var version: Int
        var jobs: [JobEntry]
        var receipts: [ReceiptEntry]
        var subscriptions: [SubscriptionEntry]
        // Since version 2.
        var vehicles: [VehicleEntry]?
        var trips: [TripEntry]?
    }

    private struct VehicleEntry: Codable {
        var id: UUID, name: String, plate: String, vin: String, unit: String, currency: String, startOdometer: Int?
        var serviceMonths: Int, serviceDistance: Int, registrationDue: Date?, inspectionDue: Date?, insuranceDue: Date?, isSold: Bool, createdAt: Date
        var records: [VehicleRecordEntry]
    }

    private struct VehicleRecordEntry: Codable {
        var date: Date, kind: String, odometer: Int?, cost: String?, note: String
    }

    private struct TripEntry: Codable {
        var id: UUID, date: Date, start: String, destination: String, purpose: String, distance: String, isRoundTrip: Bool, unit: String
        var createdAt: Date, job: UUID?, vehicle: UUID?
    }

    private struct JobEntry: Codable {
        var id: UUID, name: String, client: String, notes: String, isClosed: Bool, createdAt: Date
    }

    private struct ReceiptEntry: Codable {
        var store: String, purchaseDate: Date, total: String?, currency: String, text: String, createdAt: Date
        var isBusiness: Bool, category: String, part: String?, tax: String?, paidWith: String, purpose: String, isBillable: Bool, job: UUID?
        var photoSizes: [Int]
        var items: [ItemEntry]
    }

    private struct ItemEntry: Codable {
        var id: UUID, name: String, brand: String, model: String, serial: String, category: String, price: String?, notes: String
        var returnTerm: String, returnSource: String, warranty: String, warrantySource: String, isReturned: Bool, createdAt: Date
        var isEquipment: Bool, keptAt: String, serviceMonths: Int, lastService: Date?, retiredOn: Date?
        var services: [ServiceEntry]
    }

    private struct ServiceEntry: Codable {
        var date: Date, note: String
    }

    private struct SubscriptionEntry: Codable {
        var id: UUID, name: String, price: String, currency: String, cycle: String, billingDate: Date, startedAsTrial: Bool, endsOn: Date?
        var category: String, website: String, paidWith: String, notes: String, createdAt: Date, isBusiness: Bool
    }

    // MARK: Saving

    static func make(context: ModelContext) throws -> URL {
        let receipts = try context.fetch(FetchDescriptor<Receipt>(sortBy: [SortDescriptor(\.createdAt)]))
        func text(_ amount: Decimal?) -> String? { amount.map { "\($0)" } }
        let contents = Contents(
            version: version,
            jobs: try context.fetch(FetchDescriptor<Job>()).map {
                JobEntry(id: $0.id, name: $0.name, client: $0.client, notes: $0.notes, isClosed: $0.isClosed, createdAt: $0.createdAt)
            },
            receipts: receipts.map { receipt in
                ReceiptEntry(
                    store: receipt.store, purchaseDate: receipt.purchaseDate, total: text(receipt.total), currency: receipt.currency,
                    text: receipt.text, createdAt: receipt.createdAt, isBusiness: receipt.isBusiness, category: receipt.expenseCategoryRaw,
                    part: text(receipt.businessPart), tax: text(receipt.tax), paidWith: receipt.paidWith, purpose: receipt.purpose,
                    isBillable: receipt.isBillable, job: receipt.job?.id,
                    photoSizes: receipt.orderedPages.map { page in autoreleasepool { page.image.count } },
                    items: receipt.items.map { item in
                        ItemEntry(
                            id: item.id, name: item.name, brand: item.brand, model: item.modelNumber, serial: item.serial, category: item.categoryRaw,
                            price: text(item.price), notes: item.notes, returnTerm: item.returnRaw, returnSource: item.returnSourceRaw,
                            warranty: item.warrantyRaw, warrantySource: item.warrantySourceRaw, isReturned: item.isReturned, createdAt: item.createdAt,
                            isEquipment: item.isEquipment, keptAt: item.keptAt, serviceMonths: item.serviceMonths, lastService: item.lastService,
                            retiredOn: item.retiredOn, services: item.services.map { ServiceEntry(date: $0.date, note: $0.note) }
                        )
                    }
                )
            },
            subscriptions: try context.fetch(FetchDescriptor<TrackedSubscription>()).map {
                SubscriptionEntry(
                    id: $0.id, name: $0.name, price: "\($0.price)", currency: $0.currency, cycle: $0.cycleRaw, billingDate: $0.billingDate,
                    startedAsTrial: $0.startedAsTrial, endsOn: $0.endsOn, category: $0.categoryRaw, website: $0.website, paidWith: $0.paidWith,
                    notes: $0.notes, createdAt: $0.createdAt, isBusiness: $0.isBusiness
                )
            },
            vehicles: try context.fetch(FetchDescriptor<Vehicle>()).map { vehicle in
                VehicleEntry(
                    id: vehicle.id, name: vehicle.name, plate: vehicle.plate, vin: vehicle.vin, unit: vehicle.unitRaw, currency: vehicle.currency,
                    startOdometer: vehicle.startOdometer, serviceMonths: vehicle.serviceMonths, serviceDistance: vehicle.serviceDistance,
                    registrationDue: vehicle.registrationDue, inspectionDue: vehicle.inspectionDue, insuranceDue: vehicle.insuranceDue,
                    isSold: vehicle.isSold, createdAt: vehicle.createdAt,
                    records: vehicle.records.map { VehicleRecordEntry(date: $0.date, kind: $0.kindRaw, odometer: $0.odometer, cost: text($0.cost), note: $0.note) }
                )
            },
            trips: try context.fetch(FetchDescriptor<Trip>()).map {
                TripEntry(
                    id: $0.id, date: $0.date, start: $0.start, destination: $0.destination, purpose: $0.purpose, distance: "\($0.distance)",
                    isRoundTrip: $0.isRoundTrip, unit: $0.unitRaw, createdAt: $0.createdAt, job: $0.job?.id, vehicle: $0.vehicle?.id
                )
            }
        )
        let description = try JSONEncoder().encode(contents)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Tuckaway backup \(CSV.day(Date())).tuckaway")
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.write(contentsOf: marker)
        try file.write(contentsOf: Data(String(format: "%016d", description.count).utf8))
        try file.write(contentsOf: description)
        for receipt in receipts {
            for page in receipt.orderedPages { try autoreleasepool { try file.write(contentsOf: page.image) } }
        }
        return url
    }

    // MARK: Restoring

    /// Adds what is missing and leaves everything already here alone, so restoring twice is harmless.
    static func restore(from url: URL, into context: ModelContext) throws -> Result {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        func read(_ count: Int) throws -> Data {
            guard count > 0 else { return Data() }
            guard let data = try file.read(upToCount: count), data.count == count else { throw Problem.damaged }
            return data
        }
        guard (try? read(marker.count)) == marker else { throw Problem.notABackup }
        let size = try file.seekToEnd()
        try file.seek(toOffset: UInt64(marker.count))
        guard let length = Int(String(decoding: try read(16), as: UTF8.self)), length > 0, UInt64(length) <= size else { throw Problem.damaged }
        let description = try read(length)
        struct VersionOnly: Decodable { var version: Int }
        guard let made = try? JSONDecoder().decode(VersionOnly.self, from: description) else { throw Problem.damaged }
        guard made.version <= version else { throw Problem.newer }
        guard let contents = try? JSONDecoder().decode(Contents.self, from: description) else { throw Problem.damaged }

        // Check the whole file before changing anything.
        let photoSizes = contents.receipts.flatMap(\.photoSizes)
        guard photoSizes.allSatisfy({ $0 >= 0 && UInt64($0) <= size }),
              UInt64(marker.count + 16 + length) + photoSizes.reduce(UInt64(0), { $0 + UInt64($1) }) == size else { throw Problem.damaged }

        var result = Result()
        do {
            var jobs = Dictionary(try context.fetch(FetchDescriptor<Job>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for entry in contents.jobs {
                guard jobs[entry.id] == nil else { result.skipped += 1; continue }
                let job = Job(name: entry.name, client: entry.client)
                context.insert(job)
                (job.id, job.notes, job.isClosed, job.createdAt) = (entry.id, entry.notes, entry.isClosed, entry.createdAt)
                jobs[entry.id] = job
                result.jobs += 1
            }
            // The moment a receipt was saved identifies it.
            let known = Set(try context.fetch(FetchDescriptor<Receipt>()).map { $0.createdAt.timeIntervalSinceReferenceDate })
            for entry in contents.receipts {
                guard !known.contains(entry.createdAt.timeIntervalSinceReferenceDate) else {
                    result.skipped += 1
                    try file.seek(toOffset: try file.offset() + UInt64(entry.photoSizes.reduce(0, +)))
                    continue
                }
                let receipt = Receipt()
                context.insert(receipt)
                receipt.store = entry.store
                receipt.purchaseDate = entry.purchaseDate
                receipt.total = amount(entry.total)
                receipt.currency = entry.currency
                receipt.text = entry.text
                receipt.createdAt = entry.createdAt
                receipt.isBusiness = entry.isBusiness
                receipt.expenseCategoryRaw = entry.category
                receipt.businessPart = amount(entry.part)
                receipt.tax = amount(entry.tax)
                receipt.paidWith = entry.paidWith
                receipt.purpose = entry.purpose
                receipt.isBillable = entry.isBillable
                receipt.job = entry.job.flatMap { jobs[$0] }
                for (position, count) in entry.photoSizes.enumerated() {
                    let page = ReceiptPage(image: try read(count), position: position)
                    context.insert(page)
                    page.receipt = receipt
                }
                for entry in entry.items { add(entry, to: receipt, in: context) }
                result.receipts += 1
            }
            let tracked = Set(try context.fetch(FetchDescriptor<TrackedSubscription>()).map(\.id))
            for entry in contents.subscriptions {
                guard !tracked.contains(entry.id) else { result.skipped += 1; continue }
                let item = TrackedSubscription()
                context.insert(item)
                item.id = entry.id
                item.name = entry.name
                item.price = amount(entry.price) ?? 0
                item.currency = entry.currency
                item.cycleRaw = entry.cycle
                item.billingDate = entry.billingDate
                item.startedAsTrial = entry.startedAsTrial
                item.endsOn = entry.endsOn
                item.categoryRaw = entry.category
                item.website = entry.website
                item.paidWith = entry.paidWith
                item.notes = entry.notes
                item.createdAt = entry.createdAt
                item.isBusiness = entry.isBusiness
                result.subscriptions += 1
            }
            var vehicles = Dictionary(try context.fetch(FetchDescriptor<Vehicle>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for entry in contents.vehicles ?? [] {
                guard vehicles[entry.id] == nil else { result.skipped += 1; continue }
                let vehicle = Vehicle()
                context.insert(vehicle)
                vehicle.id = entry.id
                vehicle.name = entry.name
                vehicle.plate = entry.plate
                vehicle.vin = entry.vin
                vehicle.unitRaw = entry.unit
                vehicle.currency = entry.currency
                vehicle.startOdometer = entry.startOdometer
                vehicle.serviceMonths = entry.serviceMonths
                vehicle.serviceDistance = entry.serviceDistance
                vehicle.registrationDue = entry.registrationDue
                vehicle.inspectionDue = entry.inspectionDue
                vehicle.insuranceDue = entry.insuranceDue
                vehicle.isSold = entry.isSold
                vehicle.createdAt = entry.createdAt
                for saved in entry.records {
                    let record = VehicleRecord()
                    context.insert(record)
                    record.vehicle = vehicle
                    record.date = saved.date
                    record.kindRaw = saved.kind
                    record.odometer = saved.odometer
                    record.cost = amount(saved.cost)
                    record.note = saved.note
                }
                vehicles[entry.id] = vehicle
                result.vehicles += 1
            }
            let driven = Set(try context.fetch(FetchDescriptor<Trip>()).map(\.id))
            for entry in contents.trips ?? [] {
                guard !driven.contains(entry.id) else { result.skipped += 1; continue }
                let trip = Trip()
                context.insert(trip)
                trip.id = entry.id
                trip.date = entry.date
                trip.start = entry.start
                trip.destination = entry.destination
                trip.purpose = entry.purpose
                trip.distance = amount(entry.distance) ?? 0
                trip.isRoundTrip = entry.isRoundTrip
                trip.unitRaw = entry.unit
                trip.createdAt = entry.createdAt
                trip.job = entry.job.flatMap { jobs[$0] }
                trip.vehicle = entry.vehicle.flatMap { vehicles[$0] }
                result.trips += 1
            }
            try context.save()
            return result
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func amount(_ text: String?) -> Decimal? {
        text.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
    }

    private static func add(_ entry: ItemEntry, to receipt: Receipt, in context: ModelContext) {
        let item = OwnedItem()
        context.insert(item)
        item.receipt = receipt
        item.id = entry.id
        item.name = entry.name
        item.brand = entry.brand
        item.modelNumber = entry.model
        item.serial = entry.serial
        item.categoryRaw = entry.category
        item.price = amount(entry.price)
        item.notes = entry.notes
        item.returnRaw = entry.returnTerm
        item.returnSourceRaw = entry.returnSource
        item.warrantyRaw = entry.warranty
        item.warrantySourceRaw = entry.warrantySource
        item.isReturned = entry.isReturned
        item.createdAt = entry.createdAt
        item.isEquipment = entry.isEquipment
        item.keptAt = entry.keptAt
        item.serviceMonths = entry.serviceMonths
        item.lastService = entry.lastService
        item.retiredOn = entry.retiredOn
        for service in entry.services {
            let record = ServiceRecord(date: service.date, note: service.note)
            context.insert(record)
            record.item = item
        }
    }
}
