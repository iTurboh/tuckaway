import Foundation

struct ParsedItem: Equatable {
    var name: String
    var price: Decimal?
    var brand = ""
    var modelNumber = ""
    var category = ItemCategory.other
}

struct ParsedReceipt: Equatable {
    var store = ""
    var date: Date?
    /// True when 03/04 could be March 4 or April 3, or when no date was found.
    var dateNeedsCheck = true
    var total: Decimal?
    var tax: Decimal?
    /// The kind of card and its last four digits, or "Cash".
    var paidWith = ""
    var currency: String?
    var returnTerm = CoverTerm.none
    var warranty = CoverTerm.none
    /// The receipt states more than one length, so the shortest was used.
    var termsNeedCheck = false
    var noReturns = false
    var items: [ParsedItem] = []
}

enum ItemCategory: String, CaseIterable, Identifiable {
    case electronics, appliances, furniture, tools, clothing, kitchen, sports, toys, vehicle, other

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .electronics: return "laptopcomputer"
        case .appliances: return "washer"
        case .furniture: return "sofa"
        case .tools: return "hammer"
        case .clothing: return "tshirt"
        case .kitchen: return "fork.knife"
        case .sports: return "figure.run"
        case .toys: return "gamecontroller"
        case .vehicle: return "car"
        case .other: return "shippingbox"
        }
    }
}

extension ItemCategory {
    /// Checked in order, so "washing machine" is an appliance and "drill press" is a tool.
    private static let words: [(ItemCategory, String)] = [
        (.appliances, "washer|dryer|washing machine|dishwasher|refrigerator|fridge|freezer|oven|microwave|vacuum|air conditioner|dehumidifier|heater"),
        (.kitchen, "kettle|toaster|blender|mixer|coffee ?maker|espresso|air fryer|cookware|skillet|pan|pot|knife|knives|mug|plate"),
        (.electronics, "headphone|earbud|speaker|laptop|tablet|phone|iphone|ipad|tv|television|monitor|camera|charger|cable|usb|hdmi|ssd|router|printer|keyboard|mouse|smartwatch"),
        (.furniture, "sofa|couch|chair|table|desk|mattress|dresser|bookcase|shelf|shelves|wardrobe|bed"),
        (.tools, "drill|saw|hammer|wrench|screwdriver|sander|ladder|mower|trimmer|toolbox|socket set"),
        (.clothing, "shirt|t-shirt|jeans|pants|jacket|coat|dress|sock|shoe|sneaker|boot|hoodie|sweater|hat"),
        (.sports, "bike|bicycle|treadmill|dumbbell|yoga|tent|racket|helmet|kayak|ski|football|basketball"),
        (.toys, "lego|puzzle|doll|toy|board game|video game|console"),
        (.vehicle, "tire|tyre|car battery|motor oil|wiper|brake|dash ?cam"),
    ]

    /// A category from plain words in the name, for when the on-device model isn't used.
    static func guess(from name: String) -> ItemCategory {
        words.first { ReceiptParser.has("\\b(\($0.1))(s|es)?\\b", name) }?.0 ?? .other
    }
}

/// Finds dates, terms and items using fixed rules. It works on every iPhone, with or without Apple Intelligence.
struct ReceiptParser {
    var today = Date()
    var calendar = Calendar.current
    var monthFirst = ReceiptParser.localeIsMonthFirst

    static var localeIsMonthFirst: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current) ?? "M/d"
        guard let month = format.firstIndex(of: "M"), let day = format.firstIndex(of: "d") else { return true }
        return month < day
    }

    func parse(_ lines: [String]) -> ParsedReceipt {
        let lines = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let text = lines.joined(separator: " ")
        var result = ParsedReceipt()
        result.store = store(in: lines)
        if let found = purchaseDate(in: lines) {
            result.date = found.date
            result.dateNeedsCheck = found.ambiguous
        }
        result.total = total(in: lines)
        result.tax = tax(in: lines)
        result.paidWith = paidWith(in: lines)
        result.currency = currency(in: text)
        result.noReturns = Self.has(#"\b(all sales (are )?final|final sale|no returns|non[- ]?returnable|no refunds)\b"#, text)

        let returns = returnTerms(in: text)
        result.returnTerm = shortest(returns, from: result.date ?? today)
        let warranties = durations(near: #"(?:warrant(?:y|ies)|guarantee|protection plan)"#, in: text)
        result.warranty = shortest(warranties, from: result.date ?? today)
        result.termsNeedCheck = Set(returns).count > 1 || Set(warranties).count > 1
        result.items = items(in: lines)
        return result
    }

    // MARK: Dates

    struct FoundDate: Equatable {
        var date: Date
        var ambiguous: Bool
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let monthPattern = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?"

    func dates(in text: String) -> [FoundDate] {
        var found: [FoundDate] = []
        for m in Self.matches(#"(?<!\d)(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)"#, text) {
            if let date = make(Int(m[1]), Int(m[2]), Int(m[3])) { found.append(FoundDate(date: date, ambiguous: false)) }
        }
        for m in Self.matches(#"(?<![\d/.-])(\d{1,2})([/.-])(\d{1,2})\2(20\d{2}|\d{2})(?![\d/-])"#, text) {
            guard let a = Int(m[1]), let b = Int(m[3]), let short = Int(m[4]) else { continue }
            let year = short < 100 ? 2000 + short : short
            let american = make(year, a, b)
            let european = make(year, b, a)
            switch (american, european) {
            case let (us?, eu?):
                found.append(FoundDate(date: monthFirst ? us : eu, ambiguous: us != eu))
            case let (us?, nil): found.append(FoundDate(date: us, ambiguous: false))
            case let (nil, eu?): found.append(FoundDate(date: eu, ambiguous: false))
            default: break
            }
        }
        for m in Self.matches("\\b" + Self.monthPattern + "\\s*(\\d{1,2})(?:st|nd|rd|th)?,?\\s*(20\\d{2})\\b", text) {
            if let date = make(Int(m[3]), month(m[1]), Int(m[2])) { found.append(FoundDate(date: date, ambiguous: false)) }
        }
        for m in Self.matches("(?<!\\d)(\\d{1,2})(?:st|nd|rd|th)?[\\s-]*" + Self.monthPattern + "[\\s,-]*(20\\d{2})\\b", text) {
            if let date = make(Int(m[3]), month(m[2]), Int(m[1])) { found.append(FoundDate(date: date, ambiguous: false)) }
        }
        return found
    }

    private func month(_ name: String) -> Int? {
        Self.months.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
    }

    /// Rejects impossible dates such as February 30 instead of rolling them forward.
    private func make(_ year: Int?, _ month: Int?, _ day: Int?) -> Date? {
        guard let year, let month, let day, (1...12).contains(month), (1...31).contains(day),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let back = calendar.dateComponents([.month, .day], from: date)
        return back.month == month && back.day == day ? date : nil
    }

    private func purchaseDate(in lines: [String]) -> FoundDate? {
        let latest = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        var best: (score: Int, found: FoundDate)?
        for line in lines {
            if Self.has(#"\b(returns?|refund|exchange|warranty|guarantee|exp|expires?|expiry|valid|until|through|due|deliver|delivery|birth)\b"#, line) { continue }
            var score = 1
            if Self.has(#"\b(date|purchased?|sold|ordered|order placed|invoice)\b"#, line) { score += 2 }
            if Self.has(#"\b\d{1,2}:\d{2}\b"#, line) { score += 1 }
            for found in dates(in: line) {
                var found = found
                if found.date >= latest {
                    // A purchase can't be in the future: try the other day/month order.
                    let parts = calendar.dateComponents([.year, .month, .day], from: found.date)
                    guard found.ambiguous, let swapped = make(parts.year, parts.day, parts.month), swapped < latest else { continue }
                    found = FoundDate(date: swapped, ambiguous: false)
                }
                if best == nil || score > best!.score { best = (score, found) }
            }
        }
        return best?.found
    }

    // MARK: Return window and warranty

    private func returnTerms(in text: String) -> [CoverTerm] {
        let words = #"(?:returns?|returned|refunds?|refunded|exchanges?|exchanged)"#
        var terms: [CoverTerm] = []
        let datePart = #"([0-9A-Za-z ,/.-]{6,30})"#
        for m in Self.matches(#"\b"# + words + #"\b[^0-9;]{0,40}?\b(?:by|until|through|thru|before|on or before|ends?|valid)\b[: ]*"# + datePart, text) {
            if let date = dates(in: m[1]).first?.date { terms.append(.date(date)) }
        }
        return terms + durations(near: words, in: text)
    }

    private static let numberWords = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "ten": 10, "twelve": 12, "fourteen": 14,
        "thirty": 30, "sixty": 60, "ninety": 90,
    ]

    /// Lengths such as "30 days" that sit in the same sentence as the given words.
    private func durations(near words: String, in text: String) -> [CoverTerm] {
        let numbers = Self.numberWords.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        let length = #"(?<![\d.])(\d{1,3}|"# + numbers + #")\s*(?:\(\d{1,3}\)\s*)?-?\s*(day|month|mo|year|yr)s?\b"#
        let gap = #"[^0-9.;!]{0,40}?"#
        var terms: [CoverTerm] = []
        let after = Self.matches(length + gap + #"\b"# + words + #"\b"#, text)
        let before = Self.matches(#"\b"# + words + #"\b"# + gap + length, text)
        for m in after + before {
            guard let count = Int(m[1]) ?? Self.numberWords[m[1].lowercased()], count > 0 else { continue }
            switch m[2].lowercased() {
            case "day": terms.append(.days(count))
            case "month", "mo": terms.append(.months(count))
            default: if count <= 50 { terms.append(.months(count * 12)) }
            }
        }
        return terms
    }

    /// When a receipt gives several lengths, the earliest deadline is the safe one to warn about.
    private func shortest(_ terms: [CoverTerm], from start: Date) -> CoverTerm {
        terms.min {
            ($0.deadline(from: start, calendar: calendar) ?? .distantFuture) < ($1.deadline(from: start, calendar: calendar) ?? .distantFuture)
        } ?? .none
    }

    // MARK: Money, store and items

    private static let amount = #"(?<![\d.,])(\d{1,3}(?:[,.]\d{3})+|\d+)[.,](\d{2})(?!\d)"#

    static func amounts(in text: String) -> [Decimal] {
        matches(amount, text).compactMap { Decimal(string: $0[1].filter(\.isNumber) + "." + $0[2], locale: Locale(identifier: "en_US_POSIX")) }
    }

    private func total(in lines: [String]) -> Decimal? {
        var best: (score: Int, value: Decimal)?
        for (index, line) in lines.enumerated() {
            guard Self.has(#"\b(total|amount due|balance due|amount paid)\b"#, line),
                  !Self.has(#"sub[- ]?total|\b(tax|vat|saved|savings|discount|items|points)\b"#, line) else { continue }
            var value = Self.amounts(in: line).last
            if value == nil, index + 1 < lines.count, !Self.has("[a-z]{3}", lines[index + 1]) {
                value = Self.amounts(in: lines[index + 1]).last
            }
            guard let value else { continue }
            let score = Self.has(#"\b(grand total|amount due|balance due)\b"#, line) ? 2 : 1
            if best == nil || score > best!.score { best = (score, value) }
        }
        return best?.value
    }

    private func tax(in lines: [String]) -> Decimal? {
        var sum: Decimal?
        for line in lines {
            guard Self.has(#"\b(tax|vat|gst|hst|pst)\b"#, line),
                  !Self.has(#"\btax (id|no|number|invoice|reg)|\b(before|excl\w*|pre-?) ?tax|taxable"#, line) else { continue }
            let isTotal = Self.has(#"\btotal (sales )?(tax|vat)\b|\btax total\b"#, line)
            if !isTotal, Self.has(#"\btotal\b"#, line) { continue }
            // "TAX 8.25%  2.14": the rate is not an amount.
            let amounts = Self.amounts(in: Self.replacing(#"\d+(?:[.,]\d+)?\s*%"#, in: line, with: " "))
            guard let amount = amounts.last else { continue }
            if isTotal { return amount }
            sum = (sum ?? 0) + amount
        }
        return sum
    }

    private func paidWith(in lines: [String]) -> String {
        for line in lines {
            guard let m = Self.matches(#"\b(visa|master ?card|amex|american express|discover|debit)\b[^0-9]{0,25}(\d{4})(?![\d.,]|\s?\d{4}\b)"#, line).first else { continue }
            let kind = m[1].lowercased()
            let name = kind.hasPrefix("master") ? "Mastercard" : kind.hasPrefix("am") ? "Amex" : kind.capitalized
            return "\(name) \(m[2])"
        }
        return lines.contains { Self.has(#"^\W*cash\b(?! ?back)"#, $0) && !Self.amounts(in: $0).isEmpty } ? "Cash" : ""
    }

    private func currency(in text: String) -> String? {
        for code in ["USD", "EUR", "GBP", "CAD", "AUD", "NZD", "INR", "JPY"] where Self.has("\\b\(code)\\b", text) { return code }
        if text.contains("£") { return "GBP" }
        if text.contains("€") { return "EUR" }
        if text.contains("₹") { return "INR" }
        return nil
    }

    private func store(in lines: [String]) -> String {
        for line in lines.prefix(6) {
            guard line.filter(\.isLetter).count >= 3, line.filter(\.isNumber).count <= 3,
                  !Self.has(#"\b(receipt|welcome|invoice|thank|tel|phone|www|http|order|customer|copy|cashier|date)\b|\.com"#, line)
            else { continue }
            return line == line.uppercased() ? line.capitalized : line
        }
        return ""
    }

    private func items(in lines: [String]) -> [ParsedItem] {
        var found: [ParsedItem] = []
        for line in lines {
            if Self.has(#"^\W*(sub[- ]?total|total|amount due|balance)\b"#, line) { break }
            if Self.has(#"\b(tax|vat|discount|coupon|savings?|saved|cash|change|visa|mastercard|amex|debit|credit|tender|deposit|shipping|rounding)\b"#, line) { continue }
            guard let m = Self.matches(#"^(.*?)\s+[$£€₹]?\s*(\d[\d.,]*[.,]\d{2})\s*[A-Z*]{0,2}$"#, line).first,
                  let price = Self.amounts(in: m[2]).last else { continue }
            var name = Self.replacing(#"^(?:\d+\s*[xX@]\s+|\d{4,}\s+|\d{1,2}\s+(?=[A-Za-z]))+"#, in: m[1], with: "")
            name = Self.replacing(#"\s+(?:\d{6,}|\d+\s*[@xX].*)$"#, in: name, with: "").trimmingCharacters(in: .whitespaces)
            guard name.filter(\.isLetter).count >= 3 else { continue }
            found.append(ParsedItem(name: Self.readable(name), price: price, category: ItemCategory.guess(from: name)))
        }
        return found
    }

    /// Receipts shout. This calms the capitals but keeps the usual abbreviations.
    static func readable(_ name: String) -> String {
        guard name == name.uppercased() else { return name }
        var result = name.capitalized
        for word in ["USB", "HDMI", "TV", "LED", "OLED", "LCD", "SSD", "HDD", "PC", "AC", "DVD", "XL"] {
            result = result.replacingOccurrences(of: "\\b\(word)\\b", with: word, options: [.regularExpression, .caseInsensitive])
        }
        return result
    }

    // MARK: Matching

    static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func replacing(_ pattern: String, in text: String, with new: String) -> String {
        text.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
    }

    /// Every match, with its groups. A group that didn't take part is an empty string.
    static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            assertionFailure("Bad pattern: \(pattern)")
            return []
        }
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            (0..<match.numberOfRanges).map {
                let range = match.range(at: $0)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
        }
    }
}
