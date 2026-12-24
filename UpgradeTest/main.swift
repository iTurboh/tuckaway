import Foundation
import SwiftData

// Saves a receipt with version 1's storage, then opens the same file with today's.
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let file = folder.appendingPathComponent("store.sqlite")

func saveOld() throws {
    let container = try ModelContainer(for: Receipt.self, ReceiptPage.self, OwnedItem.self,
                                       configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
    let context = ModelContext(container)
    let receipt = Receipt()
    receipt.store = "Corner Shop"
    context.insert(receipt)
    let page = ReceiptPage(image: Data(repeating: 7, count: 400_000), position: 0)
    context.insert(page)
    page.receipt = receipt
    let item = OwnedItem()
    item.name = "Kettle"
    context.insert(item)
    item.receipt = receipt
    try context.save()
}

func openNew() throws -> Bool {
    let container = try ModelContainer(for: Receipt.self, ReceiptPage.self, OwnedItem.self, TrackedSubscription.self,
                                       configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
    let context = ModelContext(container)
    context.insert(TrackedSubscription())
    try context.save()
    let items = try context.fetch(FetchDescriptor<OwnedItem>())
    return items.count == 1 && items[0].store == "Corner Shop" && items[0].receipt?.pages.first?.image.count == 400_000
}

try saveOld()
let kept = try openNew()
print(kept ? "Upgrade check passed" : "FAIL saved receipts were lost")
exit(kept ? 0 : 1)
