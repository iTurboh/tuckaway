import Foundation
import SwiftData

var failures = 0
func check(_ name: String, _ passed: Bool) {
    print(passed ? "ok   \(name)" : "FAIL \(name)")
    if !passed { failures += 1 }
}

// Open what an earlier version saved.
let container = try ModelContainer(for: Receipt.self, ReceiptPage.self, OwnedItem.self, TrackedSubscription.self, Job.self, ServiceRecord.self, Trip.self, Vehicle.self, VehicleRecord.self,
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

// A vehicle and trips on both sides of the mid-2026 rate change.
let car = Vehicle()
context.insert(car)
(car.name, car.startOdometer, car.serviceMonths, car.serviceDistance, car.createdAt) = ("Van", 10_000, 12, 5_000, day(2026, 1, 1))
check("service counts from when it was added", car.nextService == day(2027, 1, 1) && car.nextServiceOdometer == 15_000 && !car.isServiceDueByDistance)
func log(_ kind: VehicleRecordKind, _ date: Date, _ odometer: Int?, _ cost: String?) {
    let record = VehicleRecord()
    context.insert(record)
    record.vehicle = car
    (record.kindRaw, record.date, record.odometer, record.cost) = (kind.rawValue, date, odometer, cost.flatMap { Decimal(string: $0) })
}
log(.service, day(2026, 4, 1), 12_000, "89.90")
log(.fuel, day(2026, 8, 1), 17_200, "40.10")
try context.save()
check("service moves with the last one", car.nextService == day(2027, 4, 1) && car.nextServiceOdometer == 17_000)
check("due by distance", car.isServiceDueByDistance && car.odometer == 17_200)
check("vehicle costs", car.cost() == 130 && car.cost(since: day(2026, 7, 1)) == Decimal(string: "40.10"))
func drive(_ date: Date, _ distance: String, round: Bool) {
    let trip = Trip()
    context.insert(trip)
    (trip.date, trip.start, trip.destination, trip.purpose) = (date, "Home", "Ms Lane", "Site visit")
    (trip.distance, trip.isRoundTrip, trip.job, trip.vehicle) = (Decimal(string: distance)!, round, job, car)
}
drive(day(2026, 6, 30), "10", round: true)
drive(day(2026, 7, 1), "12.5", round: false)
drive(day(2027, 1, 2), "5", round: false)
try context.save()
let driving = try ExpenseExport.make(context: context, from: day(2026, 1, 1), through: day(2027, 12, 31), job: job, photos: false)
let drivingFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let unpack = Process()
unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
unpack.arguments = ["-x", "-k", driving.path, drivingFolder.path]
try unpack.run()
unpack.waitUntilExit()
var mileage = ""
for case let file as URL in FileManager.default.enumerator(at: drivingFolder, includingPropertiesForKeys: nil)! where file.lastPathComponent == "Mileage.csv" {
    mileage = try String(contentsOf: file, encoding: .utf8)
}
print(mileage)
check("rate before the change, round trip doubled", mileage.contains("2026-06-30,Home,Ms Lane,Site visit,Yes,20,miles,0.725,14.5,"))
check("rate after the change", mileage.contains("2026-07-01,Home,Ms Lane,Site visit,,12.5,miles,0.76,9.5,"))
check("no made-up 2027 rate", mileage.contains("2027-01-02,Home,Ms Lane,Site visit,,5,miles,,,"))
check("mileage total says a rate is missing", mileage.contains("Some trips have no rate set,,37.5,miles,,24"))

// Back up, restore into an empty library, and compare.
let service = ServiceRecord(date: day(2026, 6, 1), note: "New brushes")
context.insert(service)
service.item = drill
try context.save()
func library() throws -> ModelContext {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
    return ModelContext(try ModelContainer(for: Receipt.self, ReceiptPage.self, OwnedItem.self, TrackedSubscription.self, Job.self, ServiceRecord.self, Trip.self, Vehicle.self, VehicleRecord.self,
                                           configurations: ModelConfiguration(url: file, cloudKitDatabase: .none)))
}
let backup = try Backup.make(context: context)
let fresh = try library()
let restored = try Backup.restore(from: backup, into: fresh)
check("backup counts", restored == Backup.Result(receipts: 6, subscriptions: 1, jobs: 1, trips: 3, vehicles: 1, skipped: 0))
let copies = try fresh.fetch(FetchDescriptor<Receipt>())
let copy = copies.first { $0.store == "Ace, Hardware" }
check("restored amounts and job", copy?.total == Decimal(string: "120.50") && copy?.job?.client == "Ms Lane" && copy?.isBillable == true)
check("restored photo", copy?.pages.first?.image == Data([1, 2, 3]))
check("restored big photo", copies.first { $0.store == "Corner Shop" }?.pages.first?.image == Data(repeating: 7, count: 400_000))
check("restored item and service", copy?.items.first?.serviceMonths == 6 && copy?.items.first?.services.first?.note == "New brushes")
check("restored business part", copies.first { $0.store == "Phone Co" }?.businessPart == 20)
let van = try fresh.fetch(FetchDescriptor<Vehicle>()).first
check("restored vehicle, history and trips", van?.nextServiceOdometer == 17_000 && van?.cost() == 130 && van?.trips.count == 3 && van?.trips.allSatisfy { $0.job?.client == "Ms Lane" } == true)
let again = try Backup.restore(from: backup, into: fresh)
check("restoring twice adds nothing", again == Backup.Result(receipts: 0, subscriptions: 0, jobs: 0, skipped: 12))
fresh.delete(copy!)
try fresh.save()
check("only the missing one returns", try Backup.restore(from: backup, into: fresh).receipts == 1)
check("its photo is the right one", try fresh.fetch(FetchDescriptor<Receipt>()).first { $0.store == "Ace, Hardware" }?.pages.first?.image == Data([1, 2, 3]))
let whole = try Data(contentsOf: backup)
let broken = FileManager.default.temporaryDirectory.appendingPathComponent("broken.tuckaway")
for (name, data) in [("cut short", whole.dropLast(10)), ("not a backup", Data("hello".utf8)), ("empty", Data())] {
    try Data(data).write(to: broken)
    let empty = try library()
    let refused = (try? Backup.restore(from: broken, into: empty)) == nil
    check("\(name): refused, nothing added", try refused && empty.fetchCount(FetchDescriptor<Receipt>()) == 0)
}

context.delete(job)
try context.save()
check("deleting a job keeps its receipts", tools.job == nil && tools.store == "Ace, Hardware")

print(failures == 0 ? "Upgrade check passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
