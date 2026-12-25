import Foundation
import SwiftData

// Saves data the way version 1.3 did. Models.swift beside this file is that version's, and must not change.
let container = try ModelContainer(for: Receipt.self, ReceiptPage.self, OwnedItem.self, TrackedSubscription.self, Job.self, ServiceRecord.self,
                                   configurations: ModelConfiguration(url: URL(fileURLWithPath: CommandLine.arguments[1]), cloudKitDatabase: .none))
let context = ModelContext(container)
let receipt = Receipt()
receipt.store = "Corner Shop"
receipt.total = 40
context.insert(receipt)
let page = ReceiptPage(image: Data(repeating: 7, count: 400_000), position: 0)
context.insert(page)
page.receipt = receipt
let item = OwnedItem()
item.name = "Kettle"
item.warrantyRaw = "m12"
context.insert(item)
item.receipt = receipt
let subscription = TrackedSubscription()
subscription.name = "Sketch Daily"
context.insert(subscription)
try context.save()
print("Saved with the old version")
