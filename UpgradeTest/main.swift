import Foundation
import SwiftData

var failures = 0
func check(_ name: String, _ passed: Bool) {
    print(passed ? "ok   \(name)" : "FAIL \(name)")
    if !passed { failures += 1 }
}

// Open what version 1.1 saved.
let container = try ModelContainer(for: Receipt.self, ReceiptPage.self, OwnedItem.self, TrackedSubscription.self, Job.self, ServiceRecord.self,
                                   configurations: ModelConfiguration(url: URL(fileURLWithPath: CommandLine.arguments[1]), cloudKitDatabase: .none))
let context = ModelContext(container)
let old = try context.fetch(FetchDescriptor<OwnedItem>())
check("old item kept", old.count == 1 && old[0].name == "Kettle" && old[0].store == "Corner Shop" && old[0].warrantyTerm == .months(12))
check("old photo kept", old.first?.receipt?.pages.first?.image.count == 400_000)
check("old subscription kept", try context.fetch(FetchDescriptor<TrackedSubscription>()).first?.name == "Sketch Daily")
check("old receipt is personal", old.first?.receipt?.isBusiness == false && old.first?.isEquipment == false)

// Export a small business year.
let calendar = Calendar.current
func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d))! }
let job = Job(name: "Kitchen refit", client: "Ms Lane")
context.insert(job)
func expense(_ store: String, _ date: Date, _ total: String, _ category: ExpenseCategory?, part: String? = nil, business: Bool = true) -> Receipt {
    let receipt = Receipt()
    context.insert(receipt)
    receipt.store = store
    receipt.purchaseDate = date
    receipt.total = Decimal(string: total)
    receipt.businessPart = part.flatMap { Decimal(string: $0) }
    receipt.expenseCategoryRaw = category?.rawValue ?? ""
    receipt.isBusiness = business
    return receipt
}
let tools = expense("Ace, Hardware", day(2026, 3, 1), "120.50", .supplies)
tools.job = job
tools.isBillable = true
let photo = ReceiptPage(image: Data([1, 2, 3]), position: 0)
context.insert(photo)
photo.receipt = tools
let drill = OwnedItem()
context.insert(drill)
drill.name = "Drill"
drill.receipt = tools
drill.isEquipment = true
drill.serviceMonths = 6
_ = expense("Phone Co", day(2026, 12, 31), "80.00", .utilities, part: "20.00")
_ = expense("Next Year", day(2027, 1, 1), "999.00", .office)
_ = expense("Holiday", day(2026, 7, 1), "500.00", .travel, business: false)
let mystery = expense("Mystery", day(2026, 5, 5), "9.50", nil)
try context.save()
check("missing details noticed", mystery.missing == ["category"] && tools.missing.isEmpty)
check("next service", drill.nextService == day(2026, 9, 1))

let zip = try ExpenseExport.make(context: context, from: day(2026, 1, 1), through: day(2026, 12, 31), job: nil, photos: true)
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let unzip = Process()
unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
unzip.arguments = ["-x", "-k", zip.path, folder.path]
try unzip.run()
unzip.waitUntilExit()
var files: [String: String] = [:]
for case let file as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)! where !file.hasDirectoryPath {
    files[file.lastPathComponent] = (try? String(contentsOf: file, encoding: .utf8)) ?? "binary"
}
print("Exported:", files.keys.sorted())
let list = files["Expenses.csv"] ?? ""
print(list)
let lines = list.components(separatedBy: "\r\n").filter { !$0.isEmpty }
check("only this year's business expenses", lines.count == 4 && !list.contains("Next Year") && !list.contains("Holiday"))
check("last day included, business part used", list.contains("2026-12-31,Phone Co,Utilities,20,80"))
check("comma in a store name", list.contains("\"Ace, Hardware\""))
check("job and client", list.contains("Kitchen refit,Ms Lane,Yes"))
check("photo named and included", files.keys.contains { $0.hasPrefix("001 2026-03-01") && $0.hasSuffix(".jpg") })
let summary = files["Summary.csv"] ?? ""
print(summary)
check("total", summary.contains("Total,USD,150,3"))
check("equipment", (files["Equipment.csv"] ?? "").contains("Drill"))
let one = try ExpenseExport.make(context: context, from: day(2026, 1, 1), through: day(2026, 12, 31), job: job, photos: false)
check("job export made", FileManager.default.fileExists(atPath: one.path))
context.delete(job)
try context.save()
check("deleting a job keeps its receipts", tools.job == nil && tools.store == "Ace, Hardware")

print(failures == 0 ? "Upgrade check passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
