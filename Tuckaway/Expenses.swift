import Foundation

/// Which side of life is being shown.
enum Space: String, CaseIterable, Identifiable {
    case everything, personal, business

    static let businessOnKey = "businessOn"
    static let currentKey = "space"

    var id: String { rawValue }
    var label: String { self == .everything ? "Everything" : rawValue.capitalized }

    func shows(isBusiness: Bool) -> Bool {
        switch self {
        case .everything: return true
        case .personal: return !isBusiness
        case .business: return isBusiness
        }
    }

    /// The chosen space, or everything when the business side is off.
    static var current: Space {
        guard UserDefaults.standard.bool(forKey: businessOnKey) else { return .everything }
        return Space(rawValue: UserDefaults.standard.string(forKey: currentKey) ?? "") ?? .everything
    }
}

/// Named to sit close to the expense lines on the US Schedule C, so an accountant can place them.
/// What can actually be deducted is left to the accountant.
enum ExpenseCategory: String, CaseIterable, Identifiable {
    case advertising, car, fees, contractors, education, equipment, insurance, interest, legal, meals, office
    case rent, repairs, software, supplies, taxes, travel, utilities, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .advertising: return "Advertising"
        case .car: return "Car and truck"
        case .fees: return "Commissions and fees"
        case .contractors: return "Contract labor"
        case .education: return "Education and training"
        case .equipment: return "Equipment"
        case .insurance: return "Insurance"
        case .interest: return "Interest"
        case .legal: return "Legal and professional"
        case .meals: return "Meals"
        case .office: return "Office expenses"
        case .rent: return "Rent or lease"
        case .repairs: return "Repairs and maintenance"
        case .software: return "Software and subscriptions"
        case .supplies: return "Supplies"
        case .taxes: return "Taxes and licenses"
        case .travel: return "Travel"
        case .utilities: return "Utilities"
        case .other: return "Other"
        }
    }

    var icon: String {
        switch self {
        case .advertising: return "megaphone"
        case .car: return "car"
        case .fees: return "percent"
        case .contractors: return "person.2"
        case .education: return "book"
        case .equipment: return "laptopcomputer"
        case .insurance: return "umbrella"
        case .interest: return "building.columns"
        case .legal: return "briefcase"
        case .meals: return "fork.knife"
        case .office: return "paperclip"
        case .rent: return "key"
        case .repairs: return "wrench.adjustable"
        case .software: return "app"
        case .supplies: return "shippingbox"
        case .taxes: return "doc.text"
        case .travel: return "airplane"
        case .utilities: return "bolt"
        case .other: return "ellipsis.circle"
        }
    }

    /// Records for these are weak without a note of why the money was spent.
    var needsPurpose: Bool { self == .meals || self == .travel || self == .other }

    private static let storeWords: [(ExpenseCategory, String)] = [
        (.meals, "restaurant|cafe|café|coffee|starbucks|dunkin|grill|pizza|pizzeria|diner|bakery|bistro|sushi|taqueria|mcdonald'?s?|chipotle|deli|kitchen|steakhouse|bar"),
        (.travel, "hotel|inn|motel|marriott|hilton|hyatt|airbnb|airlines?|airways|amtrak|uber|lyft|taxi|car rental|hertz|avis"),
        (.car, "shell|exxon|chevron|mobil|sunoco|gas station|fuel|petrol|parking|car wash|auto ?zone|jiffy lube|toll"),
        (.office, "staples|office ?(?:depot|max)|usps|ups store|fedex|post office|stationery"),
        (.supplies, "home depot|lowe'?s|ace hardware|hardware|lumber|grainger|uline"),
        (.advertising, "vistaprint|print shop|printing|signs"),
        (.utilities, "verizon|at&t|t-mobile|comcast|xfinity|electric|water dept"),
        (.insurance, "insurance"),
    ]

    /// A suggestion only. Nil means the person should choose.
    static func guess(store: String, items: [(category: ItemCategory, price: Decimal?)]) -> ExpenseCategory? {
        if let match = storeWords.first(where: { ReceiptParser.has("\\b(?:\($0.1))\\b", store) }) { return match.0 }
        if KnownService.find(in: store) != nil { return .software }
        // Otherwise go by the most expensive product.
        let main = items.max { ($0.price ?? 0) < ($1.price ?? 0) }
        switch main?.category {
        case .electronics, .appliances, .furniture, .tools: return .equipment
        case .vehicle: return .car
        default: return nil
        }
    }
}

/// A calendar month or year of expenses.
struct ExpensePeriod: Equatable {
    enum Unit: String, CaseIterable { case month, year }

    var unit: Unit
    var start: Date
    var end: Date

    init(_ unit: Unit, containing date: Date, calendar: Calendar = .current) {
        let interval = calendar.dateInterval(of: unit == .month ? .month : .year, for: date)
        self.unit = unit
        start = interval?.start ?? date
        end = interval?.end ?? date
    }

    /// The end belongs to the next period.
    func contains(_ date: Date) -> Bool { date >= start && date < end }

    func moved(by count: Int, calendar: Calendar = .current) -> ExpensePeriod {
        let date = calendar.date(byAdding: unit == .month ? .month : .year, value: count, to: start) ?? start
        return ExpensePeriod(unit, containing: date, calendar: calendar)
    }
}

/// Amounts in different currencies are kept apart, never added together.
enum Money {
    static func totals(_ amounts: [(currency: String, amount: Decimal)]) -> [(currency: String, amount: Decimal)] {
        Dictionary(grouping: amounts, by: { $0.currency })
            .map { (currency: $0.key, amount: $0.value.map { $0.amount }.reduce(0, +)) }
            .sorted { $0.amount == $1.amount ? $0.currency < $1.currency : $0.amount > $1.amount }
    }
}

enum CSVCell {
    case text(String)
    case number(Decimal?)
    case date(Date?)
}

enum CSV {
    /// Opens cleanly in Excel, Numbers and Google Sheets.
    static func make(_ rows: [[CSVCell]], calendar: Calendar = .current) -> String {
        "\u{FEFF}" + rows.map { $0.map { cell($0, calendar) }.joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    private static func cell(_ value: CSVCell, _ calendar: Calendar) -> String {
        switch value {
        case .number(let amount): return amount.map { "\($0)" } ?? ""
        case .date(let date):
            guard let date else { return "" }
            return day(date, calendar)
        case .text(var text):
            // Text read from a receipt must never run as a spreadsheet formula.
            if let first = text.first, "=+-@\t\r".contains(first) { text = "'" + text }
            guard text.contains(where: { ",\"\n\r\r\n".contains($0) }) else { return text }
            return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
    }

    static func day(_ date: Date, _ calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
