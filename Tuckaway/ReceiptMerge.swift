import Foundation

/// What the on-device model suggests. Dates and lengths are checked against the receipt before use.
struct SmartSuggestion {
    var store = ""
    var purchaseDate = ""
    var returnDays = 0
    var warrantyMonths = 0
    var items: [ParsedItem] = []
}

enum ReceiptMerge {
    /// The rules decide dates and deadlines. The model names things, and fills a gap only when the
    /// number it gives is really printed on the receipt.
    static func merge(_ parsed: ParsedReceipt, with smart: SmartSuggestion, lines: [String], parser: ReceiptParser = ReceiptParser()) -> ParsedReceipt {
        let text = lines.joined(separator: " ")
        var result = parsed
        let store = smart.store.trimmingCharacters(in: .whitespacesAndNewlines)
        if !store.isEmpty { result.store = store }

        if parsed.date == nil || parsed.dateNeedsCheck, let date = parser.dates(in: smart.purchaseDate).first?.date, date <= parser.today {
            let printed = parser.dates(in: text)
            // The model may settle which way round a date reads, but it can't invent one.
            if parsed.date == nil, printed.contains(where: { $0.date == date }) {
                result.date = date
            }
        }
        if parsed.returnTerm == .none, !parsed.noReturns, (1...365).contains(smart.returnDays),
           ReceiptParser.has(#"\b(return|refund|exchange)"#, text), prints(smart.returnDays, in: text) {
            result.returnTerm = .days(smart.returnDays)
            result.termsNeedCheck = true
        }
        if parsed.warranty == .none, (1...600).contains(smart.warrantyMonths),
           ReceiptParser.has(#"\b(warrant|guarant|protection|coverage)"#, text),
           prints(smart.warrantyMonths, in: text) || (smart.warrantyMonths % 12 == 0 && prints(smart.warrantyMonths / 12, in: text)) {
            result.warranty = .months(smart.warrantyMonths)
            result.termsNeedCheck = true
        }
        let named = smart.items.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        if !named.isEmpty {
            let printed = Set(ReceiptParser.amounts(in: text))
            result.items = named.map { item in
                var item = item
                if let price = item.price, !printed.contains(price) { item.price = nil }
                if !item.modelNumber.isEmpty, !text.localizedCaseInsensitiveContains(item.modelNumber) { item.modelNumber = "" }
                if item.category == .other { item.category = .guess(from: item.name) }
                return item
            }
            result.items += missed(parsed.items, by: result.items)
        }
        return result
    }

    /// The model sometimes leaves a product out. A printed line it didn't account for is kept for the person to judge.
    private static func missed(_ printed: [ParsedItem], by named: [ParsedItem]) -> [ParsedItem] {
        var prices = named.compactMap(\.price)
        var unpriced = named.filter { $0.price == nil }.count
        return printed.filter { item in
            if let price = item.price, let index = prices.firstIndex(of: price) {
                prices.remove(at: index)
                return false
            }
            if unpriced > 0 {
                unpriced -= 1
                return false
            }
            return true
        }
    }

    private static func prints(_ number: Int, in text: String) -> Bool {
        ReceiptParser.has("(?<![\\d.,/])\(number)(?![\\d.,/]\\d|\\d)", text)
    }
}

/// A piece of recognized text and where it sits, with y measured from the top.
struct TextPiece {
    var text: String
    var x: Double
    var midY: Double
    var height: Double
}

enum RowBuilder {
    /// Receipts print the name on the left and the price on the right. Text recognition returns them
    /// separately, so pieces at the same height are joined back into one line.
    static func rows(from pieces: [TextPiece]) -> [String] {
        var rows: [[TextPiece]] = []
        for piece in pieces.sorted(by: { $0.midY < $1.midY }) {
            if let last = rows.last {
                let middle = last.map(\.midY).reduce(0, +) / Double(last.count)
                let height = min(piece.height, last.map(\.height).min() ?? piece.height)
                if abs(piece.midY - middle) < height * 0.5 {
                    rows[rows.count - 1].append(piece)
                    continue
                }
            }
            rows.append([piece])
        }
        return rows.map { $0.sorted { $0.x < $1.x }.map(\.text).joined(separator: "  ") }
    }
}
