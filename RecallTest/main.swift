import Foundation

// Reads the live list, to notice if the service changes.
let recalls = try RecallFeed.decode(try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
print("LIVE \(recalls.count) recalls, \(recalls.filter { !$0.companies.isEmpty }.count) with a company, newest \(recalls.map(\.date).max() ?? "none")")
// Each notice should at least match its own product.
let found = recalls.filter { recall in
    guard let product = recall.products.first, let word = recall.title.split(separator: " ").first else { return false }
    return RecallMatcher.strength(name: product, brand: String(word), model: "", recall: recall) != nil
}
print("LIVE \(found.count) match their own product")
for recall in recalls.prefix(3) { print("LIVE", recall.date, recall.title.prefix(100)) }
exit(recalls.isEmpty ? 1 : 0)
