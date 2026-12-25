import Foundation
import SwiftData

/// A zip for an accountant: spreadsheets, plus each receipt photo named to match its row.
enum ExpenseExport {
    /// Both dates are included.
    static func receipts(in context: ModelContext, from: Date, through: Date, job: Job?) throws -> [Receipt] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: from)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: through)) ?? through
        return try context.fetch(FetchDescriptor<Receipt>())
            .filter { $0.isBusiness && $0.purchaseDate >= start && $0.purchaseDate < end && (job == nil || $0.job?.id == job?.id) }
            .sorted { $0.purchaseDate < $1.purchaseDate }
    }

    static func trips(in context: ModelContext, from: Date, through: Date, job: Job?) throws -> [Trip] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: from)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: through)) ?? through
        return try context.fetch(FetchDescriptor<Trip>())
            .filter { $0.date >= start && $0.date < end && (job == nil || $0.job?.id == job?.id) }
            .sorted { $0.date < $1.date }
    }

    static func make(context: ModelContext, from: Date, through: Date, job: Job?, photos: Bool) throws -> URL {
        let manager = FileManager.default
        let chosen = try receipts(in: context, from: from, through: through, job: job)
        let title = clean("\(job.map { $0.name + " " } ?? "")Expenses \(CSV.day(from)) to \(CSV.day(through))")
        let work = manager.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)")
        let folder = work.appendingPathComponent(title)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }

        var rows: [[CSVCell]] = [[
            "Date", "Store", "Category", "Business amount", "Receipt total", "Currency", "Tax on receipt", "What it was for", "Job", "Client",
            "Charge to client", "Paid with", "Products", "Returned products", "Photo",
        ].map(CSVCell.text)]
        let photoFolder = folder.appendingPathComponent("Receipts")
        for (index, receipt) in chosen.enumerated() {
            var names: [String] = []
            if photos {
                let pages = receipt.orderedPages
                if !pages.isEmpty { try manager.createDirectory(at: photoFolder, withIntermediateDirectories: true) }
                for (number, page) in pages.enumerated() {
                    // One photo in memory at a time.
                    try autoreleasepool {
                        let part = pages.count > 1 ? "-\(number + 1)" : ""
                        let name = clean(String(format: "%03d", index + 1) + part + " \(CSV.day(receipt.purchaseDate)) \(receipt.store)") + ".jpg"
                        try page.image.write(to: photoFolder.appendingPathComponent(name))
                        names.append(name)
                    }
                }
            }
            rows.append([
                .date(receipt.purchaseDate), .text(receipt.store), .text(receipt.expenseCategory?.label ?? "Not set"),
                .number(receipt.businessAmount), .number(receipt.total), .text(receipt.currency), .number(receipt.tax), .text(receipt.purpose),
                .text(receipt.job?.name ?? ""), .text(receipt.job?.client ?? ""), .text(receipt.isBillable ? "Yes" : ""), .text(receipt.paidWith),
                .text(receipt.items.map(\.name).sorted().joined(separator: "; ")),
                .text(receipt.items.filter(\.isReturned).map(\.name).sorted().joined(separator: "; ")),
                .text(names.joined(separator: "; ")),
            ])
        }
        try write(rows, "Expenses", folder)

        var summary: [[CSVCell]] = [["Category", "Currency", "Business amount", "Receipts"].map(CSVCell.text)]
        let groups: [(String, [Receipt])] = ExpenseCategory.allCases.map { category in (category.label, chosen.filter { $0.expenseCategory == category }) }
            + [("Not set", chosen.filter { $0.expenseCategory == nil }), ("Total", chosen)]
        for (label, group) in groups {
            for total in Receipt.totals(group) {
                summary.append([.text(label), .text(total.currency), .number(total.amount), .number(Decimal(group.filter { $0.currency == total.currency && $0.businessAmount != nil }.count))])
            }
        }
        try write(summary, "Summary", folder)

        let drives = try trips(in: context, from: from, through: through, job: job)
        if !drives.isEmpty {
            // Kept out of Summary, because an accountant uses either a mileage rate or the car's real costs.
            var log: [[CSVCell]] = [["Date", "From", "To", "Purpose", "Round trip", "Distance", "Unit", "Rate", "Amount at rate", "Job", "Client", "Vehicle"].map(CSVCell.text)]
            log += drives.map {
                [.date($0.date), .text($0.start), .text($0.destination), .text($0.purpose), .text($0.isRoundTrip ? "Yes" : ""), .number($0.total), .text($0.unit.rawValue),
                 .number($0.rate), .number($0.amount), .text($0.job?.name ?? ""), .text($0.job?.client ?? ""), .text($0.vehicle?.name ?? "")]
            }
            for unit in DistanceUnit.allCases {
                let group = drives.filter { $0.unit == unit }
                if !group.isEmpty {
                    let known = group.compactMap(\.amount)
                    log.append([.text("Total"), .text(""), .text(""), .text(known.count < group.count ? "Some trips have no rate set" : ""), .text(""),
                                .number(group.map(\.total).reduce(0, +)), .text(unit.rawValue), .number(nil), .number(known.isEmpty ? nil : known.reduce(0, +))])
                }
            }
            try write(log, "Mileage", folder)
        }

        if job == nil {
            let subscriptions = try context.fetch(FetchDescriptor<TrackedSubscription>()).filter(\.isBusiness).sorted { $0.name < $1.name }
            if !subscriptions.isEmpty {
                // Listed apart, because these are expected charges and not proof of payment.
                try write([["Service", "Price", "Currency", "Charged", "Expected per year", "Next charge", "Cancelled, usable until", "Note"].map(CSVCell.text)] + subscriptions.map {
                    [.text($0.name), .number($0.price), .text($0.currency), .text($0.cycle.label), .number($0.isCancelled ? nil : $0.perYear),
                     .date($0.isCancelled ? nil : $0.nextCharge), .date($0.endsOn), .text("Not included in Expenses or Summary")]
                }, "Subscriptions", folder)
            }
            let equipment = try context.fetch(FetchDescriptor<OwnedItem>()).filter { $0.isEquipment && $0.isBusiness }.sorted { $0.purchaseDate < $1.purchaseDate }
            if !equipment.isEmpty {
                try write([["Equipment", "Brand", "Model number", "Serial number", "Bought", "Store", "Price", "Currency", "Kept at or used by", "Warranty ends",
                            "Next service", "Service history", "Retired"].map(CSVCell.text)] + equipment.map { item in
                    let history = item.services.sorted { $0.date < $1.date }.map { "\(CSV.day($0.date)) \($0.note)" }.joined(separator: "; ")
                    return [.text(item.name), .text(item.brand), .text(item.modelNumber), .text(item.serial), .date(item.purchaseDate), .text(item.store), .number(item.price),
                            .text(item.receipt?.currency ?? ""), .text(item.keptAt), .date(item.warrantyEnds), .date(item.nextService), .text(history), .date(item.retiredOn)]
                }, "Equipment", folder)
            }
        }
        return try zip(folder, to: work.appendingPathComponent(title + ".zip"))
    }

    private static func write(_ rows: [[CSVCell]], _ name: String, _ folder: URL) throws {
        try Data(CSV.make(rows).utf8).write(to: folder.appendingPathComponent(name + ".csv"))
    }

    /// Letters, numbers, spaces and hyphens only, so the names work on Windows too.
    private static func clean(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -"))
        return String(name.components(separatedBy: allowed.inverted).joined().prefix(80)).trimmingCharacters(in: .whitespaces)
    }

    private static func zip(_ folder: URL, to destination: URL) throws -> URL {
        var problem: NSError?
        var result: Result<URL, Error> = .failure(CocoaError(.fileWriteUnknown))
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &problem) { zipped in
            result = Result {
                try FileManager.default.copyItem(at: zipped, to: destination)
                return destination
            }
        }
        if let problem { throw problem }
        return try result.get()
    }
}
