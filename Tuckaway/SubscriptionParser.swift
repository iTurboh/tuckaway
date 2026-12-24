import Foundation

struct ParsedSubscription: Equatable {
    var name: String
    var price: Decimal?
    var cycle: BillingCycle?
    var next: Date?
    var isTrial = false
    /// The page says it expires instead of renewing.
    var isEnding = false
    var category = SubscriptionCategory.other
    /// Found as a charge on a statement, so how often it bills is an assumption.
    var fromStatement = false
}

/// Finds subscriptions in the text of a screenshot, an email or a bank statement.
struct SubscriptionParser {
    var today = Date()
    var calendar = Calendar.current
    var monthFirst = ReceiptParser.localeIsMonthFirst

    private var dates: ReceiptParser { ReceiptParser(today: today, calendar: calendar, monthFirst: monthFirst) }

    private struct Block {
        var name: String?
        var known: KnownService?
        var price: Decimal?
        var cycle: BillingCycle?
        var isTrial = false
    }

    func parse(_ lines: [String]) -> [ParsedSubscription] {
        var found: [ParsedSubscription] = []
        var block = Block()

        func close(next: Date?, ending: Bool = false, statement: Bool = false) {
            guard let name = block.known?.name ?? block.name else { return }
            found.append(ParsedSubscription(
                name: name, price: block.price, cycle: block.cycle, next: next, isTrial: block.isTrial, isEnding: ending,
                category: block.known?.category ?? .other, fromStatement: statement
            ))
            block = Block()
        }

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            // Apple lists what has already ended under one of these headings.
            if ReceiptParser.has(#"^(inactive|expired)$"#, line) { break }
            if ReceiptParser.has(#"^\W*(active|subscriptions?|manage.*|settings|edit|done|cancel.*|see all.*|sort.*|share.*|upgrade.*|\d{1,2}:\d{2}.*)$"#, line) { continue }

            let price = ReceiptParser.amounts(in: line).last
            let cycle = Self.cycle(in: line)
            let known = KnownService.find(in: line)
            let isTrialLine = ReceiptParser.has(#"\bfree trial|\btrial\b"#, line)

            if ReceiptParser.has(#"\b(renews?|renewal|next (billing|payment|charge)|expires?|trial ends?|billing starts|ends on)\b"#, line),
               let date = futureDate(in: line) {
                let ending = ReceiptParser.has(#"\bexpires?\b|\bends on\b"#, line) && !isTrialLine
                if block.name == nil, block.known == nil, let last = found.indices.last, found[last].next == nil || found[last].fromStatement {
                    found[last].next = date
                    found[last].isEnding = ending
                    found[last].fromStatement = false
                    found[last].isTrial = found[last].isTrial || isTrialLine
                    if found[last].price == nil { found[last].price = price }
                    if found[last].cycle == nil { found[last].cycle = cycle }
                } else {
                    if block.known == nil { block.known = known }
                    block.price = price ?? block.price
                    block.cycle = cycle ?? block.cycle
                    block.isTrial = block.isTrial || isTrialLine
                    close(next: date, ending: ending)
                }
                continue
            }
            if let known, let price {
                // A charge on a statement, or a name and price on one line.
                block = Block(known: known, price: price, cycle: cycle, isTrial: isTrialLine)
                let charged = pastDate(in: line)
                let next = charged.map { (cycle ?? .monthly).next(from: $0, today: today, calendar: calendar) }
                close(next: next, statement: charged != nil)
                continue
            }
            if let known {
                // A new service starts a new entry. Repeats of the same one don't.
                if let current = block.known, current.name != known.name, block.price != nil { close(next: nil) }
                block.known = known
            } else if block.name == nil {
                if price == nil, cycle == nil, line.filter(\.isLetter).count >= 3, line.count <= 40 { block.name = line }
            }
            if let price {
                if block.name == nil, block.known == nil, let last = found.indices.last, found[last].price == nil {
                    found[last].price = price
                    if found[last].cycle == nil { found[last].cycle = cycle }
                    continue
                }
                block.price = price
            }
            if let cycle { block.cycle = cycle }
            if isTrialLine { block.isTrial = true }
        }
        if block.price != nil, block.known != nil || block.cycle != nil { close(next: nil) }
        return merged(found)
    }

    /// A statement can list the same service several times. The latest charge is the one that counts.
    private func merged(_ found: [ParsedSubscription]) -> [ParsedSubscription] {
        var result: [ParsedSubscription] = []
        for entry in found {
            if let index = result.firstIndex(where: { $0.name.lowercased() == entry.name.lowercased() }) {
                if (entry.next ?? .distantPast) >= (result[index].next ?? .distantPast) {
                    let earlier = result[index]
                    result[index] = entry
                    if entry.price == nil { result[index].price = earlier.price }
                    if entry.cycle == nil { result[index].cycle = earlier.cycle }
                }
            } else {
                result.append(entry)
            }
        }
        return result
    }

    static func cycle(in text: String) -> BillingCycle? {
        // "1 year warranty" is not a billing period.
        if ReceiptParser.has("warrant|guarant", text) { return nil }
        let checks: [(BillingCycle, String)] = [
            (.quarterly, #"\bquarterly\b|\b(?:every )?(?:3|three) months\b"#),
            (.halfYearly, #"\b(?:every )?(?:6|six) months\b|\bsemi-?annual"#),
            (.yearly, #"\b(?:yearly|annual|annually|per year|a year|1 year|every year)\b|/ ?(?:yr|year)\b"#),
            (.monthly, #"\b(?:monthly|per month|a month|1 month|every month)\b|/ ?(?:mo|month)\b"#),
            (.weekly, #"\b(?:weekly|per week|a week|1 week|every week)\b|/ ?(?:wk|week)\b"#),
        ]
        return checks.first { ReceiptParser.has($0.1, text) }?.0
    }

    // MARK: Dates that often leave out the year

    private func futureDate(in text: String) -> Date? {
        if let full = dates.dates(in: text).first?.date { return full }
        let start = calendar.startOfDay(for: today)
        return yearless(in: text).flatMap { parts in
            let year = calendar.component(.year, from: today)
            return [year, year + 1].compactMap { date($0, parts) }.first { $0 >= start }
        }
    }

    private func pastDate(in text: String) -> Date? {
        if let full = dates.dates(in: text).first?.date { return full <= today ? full : nil }
        return yearless(in: text).flatMap { parts in
            let year = calendar.component(.year, from: today)
            return [year, year - 1].compactMap { date($0, parts) }.first { $0 <= today }
        }
    }

    private static let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    private func yearless(in text: String) -> (month: Int, day: Int)? {
        let word = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?"
        if let m = ReceiptParser.matches("\\b\(word) *(\\d{1,2})\\b", text).first,
           let month = Self.names.firstIndex(of: String(m[1].lowercased())), let day = Int(m[2]) { return (month + 1, day) }
        if let m = ReceiptParser.matches("\\b(\\d{1,2}) *\(word)(?![a-z])", text).first,
           let month = Self.names.firstIndex(of: String(m[2].lowercased())), let day = Int(m[1]) { return (month + 1, day) }
        if let m = ReceiptParser.matches(#"(?<![\d/.-])(\d{1,2})/(\d{1,2})(?![\d/])"#, text).first, let a = Int(m[1]), let b = Int(m[2]) {
            let parts = monthFirst ? (a, b) : (b, a)
            return parts.0 <= 12 ? parts : (parts.1, parts.0)
        }
        return nil
    }

    private func date(_ year: Int, _ parts: (month: Int, day: Int)) -> Date? {
        guard (1...12).contains(parts.month), (1...31).contains(parts.day),
              let date = calendar.date(from: DateComponents(year: year, month: parts.month, day: parts.day)),
              calendar.component(.day, from: date) == parts.day else { return nil }
        return date
    }
}
